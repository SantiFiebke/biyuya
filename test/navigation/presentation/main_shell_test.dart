import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/presentation/widgets/offline_banner.dart';
import 'package:biyuya/src/navigation/presentation/main_shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

GoRouter _buildRouter() => GoRouter(
  initialLocation: '/home',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          MainShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/home',
              builder: (_, _) => const Scaffold(body: Text('HOME')),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/expenses',
              builder: (_, _) => const Scaffold(body: Text('EXPENSES')),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/projects',
              builder: (_, _) => const Scaffold(body: Text('PROJECTS')),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/reports',
              builder: (_, _) => const Scaffold(body: Text('REPORTS')),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (_, _) => const Scaffold(body: Text('PROFILE')),
            ),
          ],
        ),
      ],
    ),
  ],
);

// Breakpoints from MainShell: compact <600, medium 600–840, expanded ≥840.
const _compact = Size(400, 800);
const _medium = Size(800, 600);
const _expanded = Size(1000, 800);

const _labels = ['Inicio', 'Movimientos', 'Metas', 'Reportes', 'Perfil'];

void main() {
  group('MainShell', () {
    /// Sets the logical surface size for the adaptive layout under test.
    void setSurface(WidgetTester tester, Size size) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    Future<void> pumpShell(
      WidgetTester tester, {
      Size size = _medium,
      bool isOnline = true,
    }) async {
      setSurface(tester, size);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isOnlineProvider.overrideWith((ref) => Stream.value(isOnline)),
          ],
          child: MaterialApp.router(routerConfig: _buildRouter()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('compact width uses the bottom NavigationBar', (tester) async {
      await pumpShell(tester, size: _compact);

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      for (final label in _labels) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('medium width uses the NavigationRail', (tester) async {
      await pumpShell(tester);

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationDrawer), findsNothing);
      for (final label in _labels) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('expanded width uses the NavigationDrawer', (tester) async {
      await pumpShell(tester, size: _expanded);

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(NavigationDrawer), findsOneWidget);
      for (final label in _labels) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('switches branch when a destination is tapped', (tester) async {
      await pumpShell(tester);

      await tester.tap(find.text('Movimientos'));
      await tester.pumpAndSettle();

      expect(find.text('EXPENSES'), findsOneWidget);
    });

    testWidgets('"Metas" tab navigates to the projects branch', (tester) async {
      await pumpShell(tester);

      await tester.tap(find.text('Metas'));
      await tester.pumpAndSettle();

      expect(find.text('PROJECTS'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);
    });

    testWidgets('switches back and forth across every branch', (tester) async {
      await pumpShell(tester);

      await tester.tap(find.text('Reportes'));
      await tester.pumpAndSettle();
      expect(find.text('REPORTS'), findsOneWidget);

      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();
      expect(find.text('PROFILE'), findsOneWidget);

      await tester.tap(find.text('Metas'));
      await tester.pumpAndSettle();
      expect(find.text('PROJECTS'), findsOneWidget);

      await tester.tap(find.text('Inicio'));
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('shows OfflineBanner when offline', (tester) async {
      await pumpShell(tester, isOnline: false);

      expect(find.byType(OfflineBanner), findsOneWidget);
      expect(find.textContaining('Sin conexión'), findsOneWidget);
    });

    testWidgets('hides OfflineBanner when online', (tester) async {
      await pumpShell(tester);

      // The banner widget is always mounted; online it renders nothing.
      expect(find.textContaining('Sin conexión'), findsNothing);
    });
  });
}
