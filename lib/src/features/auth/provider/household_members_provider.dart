import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/auth_repository_provider.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:logger/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'household_members_provider.g.dart';

final _log = Logger(printer: PrettyPrinter(methodCount: 0));

/// Members of the current household, cache-first (SWR): a valid cached list is
/// returned immediately and refreshed in the background; without cache (or on a
/// cache miss for another household) it loads from the repository as before and
/// populates it. A repository failure without cache stays an `AsyncError`.
@riverpod
Future<List<UserProfile>> householdMembers(Ref ref) async {
  final householdId = ref
      .watch(authSessionControllerProvider)
      .value
      ?.householdIdValue;

  if (householdId == null) {
    return const <UserProfile>[];
  }

  const cache = HouseholdCache();
  final cached = await cache.loadMembers(householdId);

  if (cached == null) {
    final members = await _fetchMembers(ref, householdId);
    if (!_isStale(ref, householdId)) {
      await cache.saveMembers(householdId, members);
    }
    return members;
  }

  unawaited(_refresh(ref, householdId, cached));
  return cached;
}

/// A result that outlived its household must not be cached: the reset already
/// cleared it and the session no longer owns it.
bool _isStale(Ref ref, int householdId) {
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

/// Repository load. A failure re-throws as [StateError] so an uncached build
/// ends in `AsyncError` (as before).
Future<List<UserProfile>> _fetchMembers(Ref ref, int householdId) async {
  final repository = ref.read(authRepositoryProvider);
  final result = await repository.getHouseholdMembers(householdId: householdId);

  return result.when<List<UserProfile>>(
    (members) => members,
    (failure) => throw StateError(failure.toString()),
  );
}

/// Background refresh after a cache hit: keeps the cached list on failure. It
/// only rebuilds when the fresh list differs AND got persisted — a failed write
/// against a stale cache would otherwise re-trigger this forever.
Future<void> _refresh(
  Ref ref,
  int householdId,
  List<UserProfile> cached,
) async {
  try {
    final fresh = await _fetchMembers(ref, householdId);
    if (_isStale(ref, householdId)) {
      return;
    }
    final persisted = await const HouseholdCache().saveMembers(
      householdId,
      fresh,
    );
    if (!persisted || listEquals(cached, fresh)) {
      return;
    }
    // Rebuild serves the freshly cached list: watchers keep the cached value
    // while refreshing and swap to the new one without an error surface.
    ref.invalidateSelf();
  } on Object catch (error, stackTrace) {
    _log.w(
      'Household members background refresh failed',
      error: error,
      stackTrace: stackTrace,
    );
  }
}
