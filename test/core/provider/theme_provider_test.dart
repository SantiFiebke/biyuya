import 'package:biyuya/src/core/provider/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('themeModePrefsKey', () {
    test('is the key used by the notifier', () {
      expect(themeModePrefsKey, 'theme_mode');
    });
  });

  group('themeModeFromPrefs', () {
    test('defaults to system when the key is absent', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(themeModeFromPrefs(prefs), ThemeMode.system);
    });

    test('returns each persisted mode by index', () async {
      for (final mode in ThemeMode.values) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          themeModePrefsKey: mode.index,
        });
        final prefs = await SharedPreferences.getInstance();
        expect(themeModeFromPrefs(prefs), mode);
      }
    });

    test(
      'falls back to system for out-of-range and negative indexes',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          themeModePrefsKey: 99,
        });
        var prefs = await SharedPreferences.getInstance();
        expect(themeModeFromPrefs(prefs), ThemeMode.system);

        SharedPreferences.setMockInitialValues(<String, Object>{
          themeModePrefsKey: -1,
        });
        prefs = await SharedPreferences.getInstance();
        expect(themeModeFromPrefs(prefs), ThemeMode.system);
      },
    );
  });

  group('ThemeNotifier', () {
    test('defaults to ThemeMode.system', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(themeProvider), ThemeMode.system);
    });

    test('setMode updates the state and persists the index', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(themeProvider.notifier).setMode(ThemeMode.dark);

      expect(container.read(themeProvider), ThemeMode.dark);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(themeModePrefsKey), ThemeMode.dark.index);
      expect(themeModeFromPrefs(prefs), ThemeMode.dark);
    });

    test('reset returns to system and clears the stored value', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(themeProvider.notifier).setMode(ThemeMode.dark);

      await container.read(themeProvider.notifier).reset();

      expect(container.read(themeProvider), ThemeMode.system);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(themeModePrefsKey), isNull);
      expect(themeModeFromPrefs(prefs), ThemeMode.system);
    });
  });
}
