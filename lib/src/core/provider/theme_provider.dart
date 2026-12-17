import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'theme_provider.g.dart';

/// Clave única de persistencia del tema (la usa también el bootstrap).
const String themeModePrefsKey = 'theme_mode';

/// Lee el [ThemeMode] persistido; cae a [ThemeMode.system] si falta o es
/// inválido.
ThemeMode themeModeFromPrefs(SharedPreferences prefs) {
  final index = prefs.getInt(themeModePrefsKey);
  if (index == null || index < 0 || index >= ThemeMode.values.length) {
    return ThemeMode.system;
  }
  return ThemeMode.values[index];
}

@Riverpod(keepAlive: true)
class ThemeNotifier extends _$ThemeNotifier {
  @override
  ThemeMode build() {
    // Default to system — follow device theme until the user picks one.
    return ThemeMode.system;
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(themeModePrefsKey, mode.index);
  }

  /// Flips the effective brightness: system follows the platform, then
  /// light <-> dark explicitly.
  Future<void> toggle() async {
    final systemIsDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
    final isDark =
        state == ThemeMode.dark || (state == ThemeMode.system && systemIsDark);
    await setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> reset() async {
    state = ThemeMode.system;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(themeModePrefsKey);
  }
}
