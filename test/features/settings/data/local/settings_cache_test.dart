import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/data/models/user_settings_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cache = SettingsCache();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SettingsCache', () {
    const settings = UserSettingsModel(
      debtSettlementEnabled: true,
      monthProjectionEnabled: true,
      debtSettlementExplainerSeen: true,
      monthProjectionExplainerSeen: true,
      firstStepsDismissed: true,
    );

    test('save/load round-trips all flags', () async {
      await cache.save('user-1', settings);

      expect(await cache.load('user-1'), settings);
    });

    test('load returns null for a different user_id', () async {
      await cache.save('user-1', settings);

      expect(await cache.load('user-2'), isNull);
    });

    test('load returns null for invalid JSON', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_settings': '{not valid json',
      });

      expect(await cache.load('user-1'), isNull);
    });

    test('load returns null when a flag has a non-bool value', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_settings':
            '{"user_id":"user-1","settings":'
            '{"debt_settlement_enabled":"yes"}}',
      });

      expect(await cache.load('user-1'), isNull);
    });

    test('load returns null when envelope has no user_id', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_settings': '{"settings":{"debt_settlement_enabled":true}}',
      });

      expect(await cache.load('user-1'), isNull);
    });

    test('clear removes the cached settings', () async {
      await cache.save('user-1', settings);

      await cache.clear();

      expect(await cache.load('user-1'), isNull);
    });
  });
}
