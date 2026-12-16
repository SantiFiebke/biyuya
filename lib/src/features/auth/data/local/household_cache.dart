import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/core/data/models/user_profile_model.dart';
import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:logger/logger.dart';

/// Cache-first local cache for the household name + members.
///
/// Both envelopes carry the `household_id` they belong to: a cached entry for
/// another household is treated as a miss, so leaving/joining a household never
/// shows the previous one's data. Plain class (no Riverpod annotation) so it
/// can be injected.
class HouseholdCache {
  const new();

  static const _householdKey = 'cached_household';
  static const _membersKey = 'cached_household_members';

  /// Serializa escrituras y [clear]: un write lanzado antes del reset no puede
  /// completar después del clear y repoblar el cache.
  static Future<void> _tail = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() op) {
    final next = _tail.then((_) => op());
    // Un fallo no rompe la cola de las operaciones siguientes.
    _tail = next.then<void>((_) {}, onError: (_, _) {});
    return next;
  }

  Future<void> saveHousehold(int householdId, HouseholdData household) =>
      _serialized(() => _writeHousehold(householdId, household));

  Future<void> _writeHousehold(int householdId, HouseholdData household) async {
    try {
      await writeJson(_householdKey, {
        'household_id': householdId,
        'name': household.name,
        'invite_code': household.inviteCode,
      });
    } on Object catch (e, st) {
      // Cache is best-effort: a storage failure must not break the caller.
      Logger().w(
        'HouseholdCache.saveHousehold failed',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<HouseholdData?> loadHousehold(int householdId) {
    return readJson(_householdKey, (decoded) {
      if (decoded
          case {'household_id': final int cachedId, 'name': final String name}
          when cachedId == householdId) {
        return HouseholdData(
          name: name,
          inviteCode: decoded['invite_code'] as String?,
        );
      }
      return null;
    });
  }

  /// Best-effort: returns whether the write landed, so a caller that would
  /// rebuild on change cannot loop against a cache it failed to update.
  Future<bool> saveMembers(int householdId, List<UserProfile> members) =>
      _serialized(() => _writeMembers(householdId, members));

  Future<bool> _writeMembers(int householdId, List<UserProfile> members) async {
    try {
      await writeJson(_membersKey, {
        'household_id': householdId,
        'members': [
          for (final member in members)
            UserProfileModel(
              id: member.id,
              name: member.name,
              lastName: member.lastName,
              householdId: member.householdId,
              role: member.role,
            ).toJson(),
        ],
      });
      return true;
    } on Object catch (e, st) {
      Logger().w('HouseholdCache.saveMembers failed', error: e, stackTrace: st);
      return false;
    }
  }

  Future<List<UserProfile>?> loadMembers(int householdId) {
    return readJson(_membersKey, (decoded) {
      if (decoded
          case {
            'household_id': final int cachedId,
            'members': final List<dynamic> raw,
          }
          when cachedId == householdId) {
        // All-or-nothing: a malformed member deserialization rejects the whole
        // entry (readJson turns the throw into a null cache miss).
        return [
          for (final entry in raw)
            UserProfileModel.fromJson(entry as Map<String, dynamic>),
        ];
      }
      return null;
    });
  }

  /// Cada key se borra por separado: si falla una, la otra igual se limpia.
  Future<void> clear() => _serialized(() async {
    await _remove(_householdKey);
    await _remove(_membersKey);
  });

  Future<void> _remove(String key) async {
    try {
      await removeJson(key);
    } on Object catch (e, st) {
      Logger().w(
        'HouseholdCache.clear failed for "$key"',
        error: e,
        stackTrace: st,
      );
    }
  }
}
