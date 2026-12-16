import 'dart:async';

import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/domain/entities/user_settings.dart';
import 'package:biyuya/src/features/settings/provider/settings_repository_provider.dart';
import 'package:logger/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'settings_controller.g.dart';

final _log = Logger(printer: PrettyPrinter(methodCount: 0));

@Riverpod()
class SettingsController extends _$SettingsController {
  static const _cache = SettingsCache();
  bool _touched = false;

  @override
  AsyncValue<UserSettings> build() {
    // ponytail: reset dirty flag — notifier instance survives invalidate, so
    // the flag is scoped per load cycle, not per app run.
    _touched = false;
    unawaited(
      Future.microtask(() async {
        try {
          await _load();
        } on Object catch (error, stackTrace) {
          _log.w('Settings load failed', error: error, stackTrace: stackTrace);
        }
      }),
    );
    return const AsyncData(UserSettings());
  }

  Future<void> _load() async {
    if (!ref.mounted || _touched) {
      return;
    }
    final uid = _currentUserId();
    if (uid != null) {
      final cached = await _cache.load(uid);
      if (!ref.mounted || _touched) {
        return;
      }
      if (cached != null) {
        state = AsyncData(cached);
      }
    }
    final result = await ref.read(settingsRepositoryProvider).getSettings();
    if (!ref.mounted || _touched) {
      return;
    }
    result.when(
      (settings) => state = AsyncData(settings),
      // ponytail: failure keeps cached settings (or defaults when there was
      // no cache) so the UI never blocks on settings.
      (_) => state = AsyncData(state.value ?? const UserSettings()),
    );
  }

  String? _currentUserId() {
    try {
      return ref.read(authSessionControllerProvider).value?.id;
    } on Object catch (error, stackTrace) {
      // Auth session unavailable (e.g. tests): skip cache, network decides.
      _log.w(
        'Settings cache skipped: auth session unavailable',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Optimistic update + rollback on error, single write path for all flags.
  Future<void> _save(UserSettings next) async {
    _touched = true;
    final previous = state.value ?? const UserSettings();
    state = AsyncData(next);

    final result = await ref
        .read(settingsRepositoryProvider)
        .saveSettings(settings: next);

    if (!ref.mounted) {
      return;
    }
    result.when((_) {}, (_) => state = AsyncData(previous));
  }

  UserSettings get _current => state.value ?? const UserSettings();

  Future<void> setDebtSettlementEnabled({required bool enabled}) =>
      _save(_current.copyWith(debtSettlementEnabled: enabled));

  Future<void> setMonthProjectionEnabled({required bool enabled}) =>
      _save(_current.copyWith(monthProjectionEnabled: enabled));

  Future<void> markDebtSettlementExplainerSeen() =>
      _save(_current.copyWith(debtSettlementExplainerSeen: true));

  Future<void> markMonthProjectionExplainerSeen() =>
      _save(_current.copyWith(monthProjectionExplainerSeen: true));

  Future<void> markFirstStepsDismissed() =>
      _save(_current.copyWith(firstStepsDismissed: true));
}
