import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/domain/entities/user_settings.dart';
import 'package:biyuya/src/features/settings/domain/repositories/settings_repository_base.dart';
import 'package:biyuya/src/features/settings/presentation/controllers/settings_controller.dart';
import 'package:biyuya/src/features/settings/provider/settings_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_helpers.dart';

class _UserOneAuthSession extends AuthSessionController {
  @override
  FutureOr<UserProfile?> build() => const UserProfile(
    id: 'user-1',
    name: 'Test',
    lastName: 'User',
    householdId: '1',
  );
}

class _NullAuthSession extends AuthSessionController {
  @override
  FutureOr<UserProfile?> build() => null;
}

/// In-memory fake: configurable success/failure, captures saved values.
/// ponytail: plain fake over mocktail — no stubbing needed for 2 methods.
class FakeSettingsRepository implements SettingsRepositoryBase {
  // Fixture stays ON so the debt-settlement setters still exercise a real
  // transition (defaults are off since the flags refactor).
  UserSettings getResult = const UserSettings(debtSettlementEnabled: true);
  bool failGet = false;
  bool failSave = false;
  int getCalls = 0;
  Completer<void>? getGate;
  final List<UserSettings> savedSettings = [];

  @override
  Future<Result<UserSettings, SettingsFailure>> getSettings() async {
    getCalls++;
    await getGate?.future;
    if (failGet) {
      return const Error(SettingsFailure('get failed'));
    }
    return Success(getResult);
  }

  @override
  Future<Result<void, SettingsFailure>> saveSettings({
    required UserSettings settings,
  }) async {
    savedSettings.add(settings);
    if (failSave) {
      return const Error(SettingsFailure('save failed'));
    }
    return const Success(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSettingsRepository repo;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    repo = FakeSettingsRepository();
    container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(repo),
        authSessionControllerProvider.overrideWith(_UserOneAuthSession.new),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  group('SettingsController build', () {
    test('loads settings from repo into AsyncData', () async {
      repo.getResult = const UserSettings(
        debtSettlementEnabled: true,
        monthProjectionEnabled: true,
      );

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final state = container.read(settingsControllerProvider);
      expect(repo.getCalls, 1);
      expect(state, isA<AsyncData<UserSettings>>());
      expect(state.value!.debtSettlementEnabled, isTrue);
      expect(state.value!.monthProjectionEnabled, isTrue);
    });

    test('getSettings failure keeps defaults, no error state', () async {
      repo.failGet = true;

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final state = container.read(settingsControllerProvider);
      expect(repo.getCalls, 1);
      expect(state, isA<AsyncData<UserSettings>>());
      expect(state.hasError, isFalse);
      expect(state.value!.debtSettlementEnabled, isFalse);
      expect(state.value!.monthProjectionEnabled, isFalse);
      expect(state.value!.debtSettlementExplainerSeen, isFalse);
      expect(state.value!.monthProjectionExplainerSeen, isFalse);
    });
  });

  group('SettingsController cache-first', () {
    test('shows cached settings before network, then revalidates', () async {
      await const SettingsCache().save(
        'user-1',
        const UserSettings(debtSettlementEnabled: true),
      );
      repo
        ..getGate = Completer<void>()
        ..getResult = const UserSettings(monthProjectionEnabled: true);

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      var state = container.read(settingsControllerProvider);
      expect(state.value!.debtSettlementEnabled, isTrue);
      expect(state.value!.monthProjectionEnabled, isFalse);
      expect(repo.getCalls, 1);

      repo.getGate!.complete();
      await waitForLoad();

      state = container.read(settingsControllerProvider);
      expect(state.value!.debtSettlementEnabled, isFalse);
      expect(state.value!.monthProjectionEnabled, isTrue);
    });

    test('network failure keeps cached settings', () async {
      await const SettingsCache().save(
        'user-1',
        const UserSettings(debtSettlementEnabled: true),
      );
      repo.failGet = true;

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final state = container.read(settingsControllerProvider);
      expect(state, isA<AsyncData<UserSettings>>());
      expect(state.hasError, isFalse);
      expect(state.value!.debtSettlementEnabled, isTrue);
    });

    test('cache for another user_id is ignored', () async {
      await const SettingsCache().save(
        'other-user',
        const UserSettings(debtSettlementEnabled: true),
      );
      repo.getResult = const UserSettings(monthProjectionEnabled: true);

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final state = container.read(settingsControllerProvider);
      expect(state.value!.debtSettlementEnabled, isFalse);
      expect(state.value!.monthProjectionEnabled, isTrue);
    });

    test('missing uid skips cache and uses network', () async {
      await const SettingsCache().save(
        'user-1',
        const UserSettings(debtSettlementEnabled: true),
      );
      repo.getResult = const UserSettings(monthProjectionEnabled: true);
      final c = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          authSessionControllerProvider.overrideWith(_NullAuthSession.new),
        ],
      );
      addTearDown(c.dispose);

      c.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final state = c.read(settingsControllerProvider);
      expect(state.value!.debtSettlementEnabled, isFalse);
      expect(state.value!.monthProjectionEnabled, isTrue);
    });

    test('disposal during cache load does not crash', () async {
      await const SettingsCache().save(
        'user-1',
        const UserSettings(debtSettlementEnabled: true),
      );
      final c = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          authSessionControllerProvider.overrideWith(_UserOneAuthSession.new),
        ],
      );
      final dispose = c.dispose;
      c.read(settingsControllerProvider);
      scheduleMicrotask(dispose);
      await waitForLoad();
    });
  });

  group('SettingsController.setDebtSettlementEnabled', () {
    test('success saves false and state disabled', () async {
      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.setDebtSettlementEnabled(enabled: false);

      expect(
        container.read(settingsControllerProvider).value!.debtSettlementEnabled,
        isFalse,
      );
      expect(repo.savedSettings.single.debtSettlementEnabled, isFalse);
    });

    test('save failure reverts state to previous value', () async {
      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      repo.failSave = true;
      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.setDebtSettlementEnabled(enabled: false);

      expect(
        container.read(settingsControllerProvider).value!.debtSettlementEnabled,
        isTrue,
      );
      expect(repo.savedSettings.single.debtSettlementEnabled, isFalse);
    });

    test('success saves true when re-enabling from disabled', () async {
      repo.getResult = const UserSettings();

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.setDebtSettlementEnabled(enabled: true);

      expect(
        container.read(settingsControllerProvider).value!.debtSettlementEnabled,
        isTrue,
      );
      expect(repo.savedSettings.single.debtSettlementEnabled, isTrue);
    });
  });

  group('SettingsController month projection flag', () {
    test('setMonthProjectionEnabled(true) updates state and saves', () async {
      repo.getResult = const UserSettings();

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.setMonthProjectionEnabled(enabled: true);

      expect(
        container
            .read(settingsControllerProvider)
            .value!
            .monthProjectionEnabled,
        isTrue,
      );
      expect(repo.savedSettings.single.monthProjectionEnabled, isTrue);
      // Other flags ride along untouched.
      expect(repo.savedSettings.single.debtSettlementEnabled, isFalse);
    });

    test('save failure rolls state back to previous value', () async {
      repo.getResult = const UserSettings();

      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      repo.failSave = true;
      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.setMonthProjectionEnabled(enabled: true);

      expect(
        container
            .read(settingsControllerProvider)
            .value!
            .monthProjectionEnabled,
        isFalse,
      );
      expect(repo.savedSettings.single.monthProjectionEnabled, isTrue);
    });

    test('markMonthProjectionExplainerSeen sets the seen flag', () async {
      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.markMonthProjectionExplainerSeen();

      expect(
        container
            .read(settingsControllerProvider)
            .value!
            .monthProjectionExplainerSeen,
        isTrue,
      );
      expect(repo.savedSettings.single.monthProjectionExplainerSeen, isTrue);
      // Seen-flag write must not flip the feature flag itself.
      expect(
        container
            .read(settingsControllerProvider)
            .value!
            .monthProjectionEnabled,
        isFalse,
      );
    });

    test('markDebtSettlementExplainerSeen sets the seen flag', () async {
      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.markDebtSettlementExplainerSeen();

      expect(
        container
            .read(settingsControllerProvider)
            .value!
            .debtSettlementExplainerSeen,
        isTrue,
      );
      expect(repo.savedSettings.single.debtSettlementExplainerSeen, isTrue);
    });

    test('save failure keeps explainer seen flag off', () async {
      container.listen(settingsControllerProvider, (_, _) {});
      await waitForLoad();

      repo.failSave = true;
      final notifier = container.read(settingsControllerProvider.notifier);
      await notifier.markMonthProjectionExplainerSeen();

      expect(
        container
            .read(settingsControllerProvider)
            .value!
            .monthProjectionExplainerSeen,
        isFalse,
      );
      expect(repo.savedSettings.single.monthProjectionExplainerSeen, isTrue);
    });
  });
}
