import 'dart:convert';

import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads the JSON value stored at [key] and maps it with [parse]. Returns null
/// when the key is missing, the stored string is corrupt JSON, or [parse]
/// rejects the decoded value.
Future<T?> readJson<T>(String key, T? Function(Object? decoded) parse) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) {
      return null;
    }
    return parse(jsonDecode(raw));
  } on Object catch (e, st) {
    Logger().w('readJson failed for key "$key"', error: e, stackTrace: st);
    return null;
  }
}

Future<void> writeJson(String key, Object? value) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(key, jsonEncode(value));
}

Future<void> removeJson(String key) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(key);
}
