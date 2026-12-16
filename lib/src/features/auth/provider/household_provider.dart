import 'dart:async';
import 'dart:io' show SocketException;

import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/core/network/supabase_client_provider.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:logger/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'household_provider.g.dart';

final _log = Logger(printer: PrettyPrinter(methodCount: 0));

/// Household name + invite code, cache-first (SWR): a valid cached entry is
/// returned immediately and refreshed in the background; without cache (or on
/// a cache miss for another household) it fetches as before and populates it.
@Riverpod()
class HouseholdName extends _$HouseholdName {
  @override
  Future<HouseholdData?> build() async {
    final householdId = ref
        .watch(authSessionControllerProvider)
        .value
        ?.householdIdValue;

    if (householdId == null) {
      return null;
    }

    final cached = await const HouseholdCache().loadHousehold(householdId);
    if (!ref.mounted) {
      return cached;
    }
    if (cached == null) {
      return await _fetch(householdId);
    }

    unawaited(_refresh(householdId));
    return cached;
  }

  Future<void> updateName(String newName) async {
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;

    if (householdId == null) {
      return;
    }

    final client = ref.read(supabaseClientProvider);
    await client
        .from('households')
        .update({'name': newName})
        .eq('id', householdId)
        .timeout(kNetworkTimeout);

    if (_isStale(householdId)) {
      return;
    }

    // Keep the cache truthful after a rename so the next cache hit is fresh.
    await const HouseholdCache().saveHousehold(
      householdId,
      HouseholdData(name: newName, inviteCode: state.value?.inviteCode),
    );
    ref.invalidateSelf();
  }

  /// A result that outlived its household must not be cached or published: the
  /// reset already cleared it and the session no longer owns it.
  bool _isStale(int householdId) {
    if (!ref.mounted) {
      return true;
    }
    final session = ref.read(authSessionControllerProvider);
    if (session.value?.householdIdValue != householdId) {
      return true;
    }
    return ref
        .read(authSessionControllerProvider.notifier)
        .isHouseholdDiscarded(householdId);
  }

  /// Never throws: connectivity failures resolve to `null` (as before).
  Future<HouseholdData?> _fetch(int householdId) async {
    try {
      final client = ref.read(supabaseClientProvider);
      final data = await client
          .from('households')
          .select('name, invite_code')
          .eq('id', householdId)
          .single()
          .timeout(kNetworkTimeout);

      final household = HouseholdData(
        name: data['name'] as String,
        inviteCode: data['invite_code'] as String?,
      );
      if (!_isStale(householdId)) {
        await const HouseholdCache().saveHousehold(householdId, household);
      }
      return household;
    } on SocketException catch (e, s) {
      _log.w('Household load failed: no connection', error: e, stackTrace: s);
      return null;
    } on TimeoutException catch (e, s) {
      _log.w('Household load timed out', error: e, stackTrace: s);
      return null;
    }
  }

  /// Background refresh after a cache hit: keeps the cached value on failure.
  Future<void> _refresh(int householdId) async {
    try {
      final fresh = await _fetch(householdId);
      if (_isStale(householdId) || fresh == null) {
        return;
      }
      state = AsyncData(fresh);
    } on Object catch (error, stackTrace) {
      _log.w(
        'Household background refresh failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
