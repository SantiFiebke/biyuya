import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingMember extends UserProfile {
  const new() : super(id: 'x', name: 'x', lastName: 'x');

  @override
  String get id => throw Exception('storage failure');
}

/// UserProfileModel and UserProfile are not `==` (Equatable compares
/// runtimeType); the cache round-trips through the model, so compare props.
List<List<Object?>> _props(List<UserProfile> members) => [
  for (final member in members) member.props,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cache = HouseholdCache();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  const household = HouseholdData(name: 'Mi Hogar', inviteCode: 'ABC123');

  const members = <UserProfile>[
    UserProfile(
      id: 'a',
      name: 'Ana',
      lastName: 'Pérez',
      householdId: '1',
      role: 'owner',
    ),
    UserProfile(id: 'b', name: 'Beto', lastName: 'Gómez'),
  ];

  group('HouseholdCache household', () {
    test('round-trips name and invite code', () async {
      await cache.saveHousehold(1, household);

      expect(await cache.loadHousehold(1), household);
    });

    test('round-trips a null invite code', () async {
      await cache.saveHousehold(2, const HouseholdData(name: 'Sin código'));

      expect(
        await cache.loadHousehold(2),
        const HouseholdData(name: 'Sin código'),
      );
    });

    test('load returns null for another household id', () async {
      await cache.saveHousehold(1, household);

      expect(await cache.loadHousehold(2), isNull);
    });

    test('load returns null for corrupt JSON', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_household': '{not valid json',
      });

      expect(await cache.loadHousehold(1), isNull);
    });

    test('load returns null for an invalid schema', () async {
      for (final raw in const [
        '[]',
        '{}',
        '{"household_id": 1}',
        '{"household_id": "1", "name": "Casa"}',
        '{"household_id": 1, "name": 42}',
      ]) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'cached_household': raw,
        });

        expect(await cache.loadHousehold(1), isNull, reason: 'raw: $raw');
      }
    });
  });

  group('HouseholdCache members', () {
    test('round-trips id, name, last name, household and role', () async {
      await cache.saveMembers(1, members);

      expect(_props((await cache.loadMembers(1))!), _props(members));
    });

    test('load returns null for another household id', () async {
      await cache.saveMembers(1, members);

      expect(await cache.loadMembers(2), isNull);
    });

    test('saveMembers returns true when the write landed', () async {
      expect(await cache.saveMembers(1, members), isTrue);
      expect(_props((await cache.loadMembers(1))!), _props(members));
    });

    test('saveMembers returns false when serialization fails', () async {
      await cache.saveMembers(1, members);

      expect(await cache.saveMembers(1, [const _ThrowingMember()]), isFalse);

      // Best-effort: the previous entry survives a failed write.
      expect(_props((await cache.loadMembers(1))!), _props(members));
    });

    test('load returns null when one member is malformed', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_household_members':
            '{"household_id": 1, "members": [ '
            '{"id": "a", "name": "Ana", "last_name": "Pérez"}, '
            '"not-a-member"'
            ']}',
      });

      expect(await cache.loadMembers(1), isNull);
    });

    test('load returns null for an invalid schema', () async {
      for (final raw in const [
        '{not valid json',
        '[]',
        '{"household_id": 1}',
        '{"household_id": 1, "members": "nope"}',
        '{"household_id": "1", "members": []}',
      ]) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'cached_household_members': raw,
        });

        expect(await cache.loadMembers(1), isNull, reason: 'raw: $raw');
      }
    });
  });

  group('HouseholdCache clear', () {
    test('removes both the household and the members entries', () async {
      await cache.saveHousehold(1, household);
      await cache.saveMembers(1, members);

      await cache.clear();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_household'), isNull);
      expect(prefs.getString('cached_household_members'), isNull);
      expect(await cache.loadHousehold(1), isNull);
      expect(await cache.loadMembers(1), isNull);
    });

    // Serialization: `save*` and `clear` share one static queue (`_tail`), so a
    // write whose Future was started BEFORE the clear cannot land after it.
    // Interleaving is forced without timers or gates: both Futures are created
    // back-to-back (the clear is enqueued while the write is still pending) and
    // then awaited — the queue, not the test, decides the order. Note the clear
    // is chained on the save's completion, so it runs before the `await save`
    // continuation resumes: only the end state is observable.
    test('a pending saveHousehold cannot land after clear', () async {
      final save = cache.saveHousehold(1, household);
      final clear = cache.clear();

      await save;
      await clear;

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_household'), isNull);
      expect(await cache.loadHousehold(1), isNull);
    });

    test('a pending saveMembers cannot land after clear', () async {
      final save = cache.saveMembers(1, members);
      final clear = cache.clear();

      // `true` proves the queued write really executed, then made way for the
      // clear that was already waiting behind it.
      expect(await save, isTrue);

      await clear;

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_household_members'), isNull);
      expect(await cache.loadMembers(1), isNull);
    });
  });
}
