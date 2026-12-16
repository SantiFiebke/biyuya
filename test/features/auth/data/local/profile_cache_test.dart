import 'package:biyuya/src/core/data/models/user_profile_model.dart';
import 'package:biyuya/src/features/auth/data/local/profile_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingProfile extends UserProfileModel {
  const _ThrowingProfile() : super(id: 'x', name: 'x', lastName: 'x');

  @override
  String get id => throw Exception('storage failure');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cache = ProfileCache();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ProfileCache', () {
    const profile = UserProfileModel(
      id: 'user-1',
      name: 'Ada',
      lastName: 'Lovelace',
      householdId: '42',
      role: 'owner',
    );

    test('save/load round-trips the profile', () async {
      await cache.save(profile);

      expect(await cache.load(), profile);
    });

    test('load returns null for invalid JSON', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_profile': '{not valid json',
      });

      expect(await cache.load(), isNull);
    });

    test('load returns null when JSON is not an object', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_profile': '["not", "a", "profile"]',
      });

      expect(await cache.load(), isNull);
    });

    test('load returns null for JSON object with missing fields', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_profile': '{}',
      });

      expect(await cache.load(), isNull);
    });

    test('load returns null for JSON object with wrong field types', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_profile': '{"id": 123, "name": "Ada", "last_name": null}',
      });

      expect(await cache.load(), isNull);
    });

    test('clear removes the cached profile', () async {
      await cache.save(profile);

      await cache.clear();

      expect(await cache.load(), isNull);
    });

    test('save is best-effort when serialization fails', () async {
      await cache.save(profile);

      await expectLater(cache.save(const _ThrowingProfile()), completes);

      expect(await cache.load(), profile);
    });
  });
}
