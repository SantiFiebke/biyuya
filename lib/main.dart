import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:app_links/app_links.dart';
import 'package:biyuya/src/core/core.dart';
import 'package:biyuya/src/core/provider/theme_provider.dart';
import 'package:biyuya/src/navigation/provider/router_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:biyuya/theme/theme_builder.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations, GlobalMaterialLocalizations;
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Límite global de reintentos de Riverpod: 3 (el default es 10). Mantiene el
/// backoff exponencial y el skip de ProviderException/Error del default.
Duration? _boundedRetry(int retryCount, Object error) =>
    ProviderContainer.defaultRetry(retryCount, error, maxRetries: 3);

/// Bootstrap — composition root. Constructs platform-specific infrastructure
/// so feature code sees only throwing placeholder providers.
Future<SupabaseClient> bootstrapSupabase() => Supabase.initialize(
  url: const String.fromEnvironment('SUPABASE_URL'),
  publishableKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
).then((_) => Supabase.instance.client);

Future<void> main() async {
  // ---- 1. Error handlers BEFORE anything that can throw (skill rule 1-2) ----
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  FlutterError.onError = (details) {
    try {
      FlutterError.presentError(details);
    } on Object catch (_) {
      // Never let the error handler throw — do not "fix" this into recursion.
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    try {
      if (kDebugMode) {
        debugPrint('$error\n$stack');
      }
    } on Object catch (_) {
      // Never let the error handler throw — anti-recursion guard (skill rule).
    }
    return true;
  };

  EnvironmentConfig.validate();

  // ---- 2+3. Parallel bootstrap: prefs platform channel + Supabase, then theme ----
  final prefsFuture = SharedPreferences.getInstance();
  final supabaseClientFuture = bootstrapSupabase();
  final (prefs, supabaseClient) = await (
    prefsFuture,
    supabaseClientFuture,
  ).wait;

  final themeIndex = prefs.getInt('theme_mode');
  var savedTheme = ThemeMode.light;
  if (themeIndex != null && themeIndex < ThemeMode.values.length) {
    savedTheme = ThemeMode.values[themeIndex];
  }

  runApp(
    ProviderScope(
      retry: _boundedRetry,
      overrides: [
        supabaseClientProvider.overrideWithValue(supabaseClient),
        themeProvider.overrideWithValue(savedTheme),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  late final AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;
  Uri? _lastUri;
  DateTime? _lastUriAt;

  late final TextTheme _textTheme;

  @override
  void initState() {
    super.initState();
    // textTheme is a stable asset-backed computation; build once in initState.
    _textTheme = createTextTheme(context, 'Inter', 'Roboto');
    unawaited(
      _initDeepLinks().catchError((Object e) {
        Logger().e('_initDeepLinks failed', error: e);
      }),
    );
  }

  @override
  void dispose() {
    unawaited(
      _linkSubscription?.cancel().catchError((Object e) {
        Logger().d('Error cancelling link subscription', error: e);
      }),
    );
    super.dispose();
  }

  Future<void> _initDeepLinks() async {
    _appLinks = AppLinks();

    // Handle cold start deep link
    try {
      final initialLink = await _appLinks.getInitialLink();
      if (initialLink != null) {
        _handleDeepLink(initialLink);
      }
    } on PlatformException catch (_) {
      // No initial link available or platform channel error.
    }

    // Handle subsequent deep links (warm start)
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleDeepLink,
      onError: (_) {},
    );
  }

  void _handleDeepLink(Uri uri) {
    if (uri.scheme != 'biyuya') {
      return;
    }
    if (uri.host != 'expense' || (uri.path != '/new' && uri.path != '/new/')) {
      return;
    }

    // Cold start can dispatch the same URI twice (getInitialLink + uriLinkStream).
    final now = DateTime.now();
    if (uri == _lastUri &&
        _lastUriAt != null &&
        now.difference(_lastUriAt!) < const Duration(milliseconds: 800)) {
      return;
    }
    _lastUri = uri;
    _lastUriAt = now;

    final categoryId = int.tryParse(uri.queryParameters['categoryId'] ?? '');
    final target = categoryId == null
        ? AppRoute.expenseNew.path
        : '${AppRoute.expenseNew.path}?categoryId=$categoryId';

    debugPrint('[DeepLink] handling $uri -> $target');

    // Delay navigation slightly to let auth redirect resolve first
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Persist target so the redirect can re-issue it once auth resolves
      // (cold start: authSessionControllerProvider is still `loading`).
      ref.read(pendingDeepLinkProvider.notifier).target = target;
      ref.read(routerProvider).go(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeProvider);

    // Cached in initState for performance (flutter-performance rule).
    final theme = MaterialTheme(_textTheme);

    return MaterialApp.router(
      title: 'Biyuya - Cuentas claras',
      debugShowCheckedModeBanner: false,
      theme: theme.light(),
      darkTheme: theme.dark(),
      themeMode: themeMode.isDark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: ref.watch(routerProvider),
      localizationsDelegates: const [
        ...GlobalCupertinoLocalizations.delegates,
        ...GlobalMaterialLocalizations.delegates,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('es', 'ES')],
      locale: const Locale('es', 'ES'),
    );
  }
}
