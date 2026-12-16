import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/features/settings/data/models/user_settings_model.dart';
import 'package:biyuya/src/features/settings/domain/entities/user_settings.dart';
import 'package:logger/logger.dart';

/// Local cache for user settings backed by SharedPreferences.
///
/// Plain class (no Riverpod annotation) so it can be injected.
class SettingsCache {
  const SettingsCache();

  static const _key = 'cached_settings';

  Future<void> save(String userId, UserSettings settings) async {
    try {
      final model = UserSettingsModel(
        debtSettlementEnabled: settings.debtSettlementEnabled,
        monthProjectionEnabled: settings.monthProjectionEnabled,
        debtSettlementExplainerSeen: settings.debtSettlementExplainerSeen,
        monthProjectionExplainerSeen: settings.monthProjectionExplainerSeen,
        firstStepsDismissed: settings.firstStepsDismissed,
      );
      await writeJson(_key, {'user_id': userId, 'settings': model.toJson()});
    } on Exception catch (e, st) {
      // Cache is best-effort: a storage failure must not break the caller.
      Logger().w('SettingsCache.save failed', error: e, stackTrace: st);
    }
  }

  Future<UserSettings?> load(String userId) {
    return readJson(_key, (decoded) {
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      if (decoded['user_id'] != userId) {
        return null;
      }
      final settings = decoded['settings'];
      if (settings is! Map<String, dynamic>) {
        return null;
      }
      final malformed = settings.values.any((v) => v != null && v is! bool);
      if (malformed) {
        return null;
      }
      return UserSettingsModel.fromJson(settings);
    });
  }

  Future<void> clear() => removeJson(_key);
}
