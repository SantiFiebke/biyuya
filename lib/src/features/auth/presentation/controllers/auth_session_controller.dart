import 'dart:async';

import 'package:biyuya/src/core/data/widget_daily_total_sync.dart';
import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/provider/theme_provider.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/data/local/profile_cache.dart';
import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/auth/provider/auth_repository_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_members_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:biyuya/src/features/categories/data/local/category_cache.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_list_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_sync_providers.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/weekly_report_controller.dart';
import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/presentation/controllers/settings_controller.dart';
import 'package:biyuya/src/navigation/provider/router_provider.dart';
import 'package:logger/logger.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_session_controller.g.dart';

final _log = Logger(printer: PrettyPrinter(methodCount: 0));

@Riverpod(keepAlive: true)
class AuthSessionController extends _$AuthSessionController {
  StreamSubscription<UserProfile?>? _profileSubscription;
  String? _lastUserId;
  bool _resetScheduled = false;

  /// Household the last reset cleared locally while the session still reports
  /// it (the profile event is in flight). Household providers rebuilding in
  /// that window must not re-persist it to the cache.
  int? _discardedHouseholdId;

  /// `true` while [householdId] is the household a reset already discarded.
  bool isHouseholdDiscarded(int householdId) =>
      _discardedHouseholdId == householdId;

  /// The session moved on (gone, another user, another household): what the
  /// last reset discarded no longer needs the write gate.
  void _clearDiscardGate(UserProfile? profile) {
    if (profile?.householdIdValue != _discardedHouseholdId) {
      _discardedHouseholdId = null;
    }
  }

  @override
  FutureOr<UserProfile?> build() {
    final authRepository = ref.watch(authRepositoryProvider);
    final completer = Completer<UserProfile?>();

    // Stream 1: auth events (login/logout/token refresh)
    final authSubscription = authRepository.onAuthStateChanged.listen(
      (userProfile) {
        final previousUserId = _lastUserId;
        _lastUserId = userProfile?.id;
        state = AsyncData(userProfile);

        _clearDiscardGate(userProfile);

        if (!completer.isCompleted) {
          completer.complete(userProfile);
        }

        // When auth changes, also subscribe to profile changes for this user
        if (userProfile != null) {
          _subscribeToProfileChanges(authRepository, userProfile.id);
        } else {
          unawaited(_profileSubscription?.cancel());
          _profileSubscription = null;
        }

        // Session dropped (token expiry / remote sign-out) or user switched:
        // reset stale household data so the next account never sees it.
        // Any null emission counts — on cold start after expiry the first
        // emission is null with _lastUserId == null, and previous account's
        // pending expenses/widget/theme must still be cleared. Reset is
        // idempotent, so a no-session cold start is harmless.
        // Microtask: ref.container.invalidate during build would assert.
        final userChanged =
            userProfile != null &&
            previousUserId != null &&
            previousUserId != userProfile.id;
        if (userProfile == null || userChanged) {
          _scheduleResetSessionState();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        state = AsyncError(error, stackTrace);
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );

    ref.onDispose(authSubscription.cancel);
    ref.onDispose(() => _profileSubscription?.cancel());

    return completer.future;
  }

  Future<void> signOut() async {
    final repository = ref.read(authRepositoryProvider);
    final result = await repository.signOut();
    await result.when(
      (success) async {
        unawaited(_profileSubscription?.cancel());
        _profileSubscription = null;
        await _resetSessionState();
      },
      // ignore: only_throw_errors — se tira el Failure tipado a propósito (regla de la skill)
      (failure) async => throw failure,
    );
  }

  Future<Result<void, AuthFailure>> leaveHousehold() =>
      _clearHouseholdAfter(ref.read(authRepositoryProvider).leaveHousehold());

  Future<Result<void, AuthFailure>> deleteHousehold() =>
      _clearHouseholdAfter(ref.read(authRepositoryProvider).deleteHousehold());

  Future<Result<void, AuthFailure>> _clearHouseholdAfter(
    Future<Result<void, AuthFailure>> request,
  ) async {
    // Capturado ANTES del request: si la sesión cambia mientras corre, el gate
    // debe proteger el hogar que realmente se invalidó, no el actual.
    final householdId = state.value?.householdIdValue;
    final result = await request;
    result.when((_) {
      // Gate before invalidating: a rebuild triggered below must not re-save
      // the household just left/deleted while the profile event is in flight.
      _discardedHouseholdId = householdId;
      _invalidateHouseholdData();
      _fireAndForget('clear local household data', _clearLocalHouseholdData());
      _fireAndForget('clear widget total', WidgetDailyTotalSync.clearTotal());
    }, (_) {});
    return result;
  }

  void _fireAndForget(String label, Future<void> future) {
    unawaited(() async {
      try {
        await future;
      } on Object catch (error, stackTrace) {
        _log.w('Failed to $label', error: error, stackTrace: stackTrace);
      }
    }());
  }

  Future<Result<void, AuthFailure>> deleteAccount() async {
    final repository = ref.read(authRepositoryProvider);
    final result = await repository.deleteAccount();
    await result.when((_) async {
      unawaited(_profileSubscription?.cancel());
      _profileSubscription = null;
      await _resetSessionState();
    }, (_) async {});
    return result;
  }

  Future<void> _resetSessionState() async {
    // Gate before invalidating: with a live listener the invalidated household
    // providers rebuild while the session may still report the old household,
    // and their refresh would re-save what the clear below wipes.
    _discardedHouseholdId = state.value?.householdIdValue;
    _invalidateHouseholdData();
    ref.container.invalidate(pendingDeepLinkProvider);
    await ref.read(themeProvider.notifier).reset();
    unawaited(WidgetDailyTotalSync.clearTotal());
    // Local data LAST: invalidating first lets the rebuilt controllers' refresh
    // land before this clear, so the clear wins. Reordering breaks that.
    await _clearLocalHouseholdData();
  }

  /// Re-entry guarded: repeated null emissions (or null + explicit signOut)
  /// must not stack concurrent resets.
  void _scheduleResetSessionState() {
    if (_resetScheduled) {
      return;
    }
    _resetScheduled = true;
    unawaited(
      Future.microtask(() async {
        try {
          await _resetSessionState();
        } on Object catch (error, stackTrace) {
          _log.e('Session reset failed', error: error, stackTrace: stackTrace);
        } finally {
          _resetScheduled = false;
        }
      }),
    );
  }

  /// Drops offline pending expenses/incomes/contributions + cached
  /// categories/profile/settings/expenses so old-household data never merges
  /// into the next household/account.
  Future<void> _clearLocalHouseholdData() async {
    Future<void> clear(String label, Future<void> Function() action) async {
      try {
        await action();
      } on Object catch (error, stackTrace) {
        _log.w('Failed to clear $label', error: error, stackTrace: stackTrace);
      }
    }

    await clear(
      'pending expenses',
      () => ref.read(pendingExpenseStoreProvider).clear(),
    );
    await clear(
      'pending incomes',
      () => ref.read(pendingIncomeStoreProvider).clear(),
    );
    await clear(
      'pending contributions',
      () => ref.read(pendingContributionStoreProvider).clear(),
    );
    await clear('category cache', () => const CategoryCache().clear());
    await clear('household cache', () => const HouseholdCache().clear());
    await clear('profile cache', () => const ProfileCache().clear());
    await clear('settings cache', () => const SettingsCache().clear());
    await clear('expense month cache', () => const ExpenseMonthCache().clear());
  }

  void _invalidateHouseholdData() {
    ref.container
      ..invalidate(categoryControllerProvider)
      ..invalidate(expenseControllerProvider)
      ..invalidate(expenseListControllerProvider)
      ..invalidate(reportControllerProvider)
      ..invalidate(weeklyReportControllerProvider)
      ..invalidate(householdNameProvider)
      ..invalidate(householdMembersProvider)
      // Household-scoped project data: same leak risk as expenses/reports.
      // Families: invalidating the family drops every id/month instance.
      ..invalidate(projectsOverviewProvider)
      ..invalidate(projectByIdProvider)
      ..invalidate(projectContributionsProvider)
      ..invalidate(goalsMonthlyReportProvider)
      ..invalidate(settingsControllerProvider);
  }

  void _subscribeToProfileChanges(
    AuthRepositoryBase repository,
    String userId,
  ) {
    // Cancel previous subscription if exists
    final previous = _profileSubscription;
    if (previous != null) {
      unawaited(previous.cancel());
    }

    _profileSubscription = repository
        .onProfileChanged(userId: userId)
        .listen(
          (userProfile) {
            if (userProfile != null) {
              state = AsyncData(userProfile);
              _clearDiscardGate(userProfile);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            // Transient realtime hiccup (e.g. socket drop): keep last known state
            // instead of tearing down the auth session.
            _log.w(
              'Profile realtime subscription error',
              error: error,
              stackTrace: stackTrace,
            );
          },
          cancelOnError: false,
        );
  }
}
