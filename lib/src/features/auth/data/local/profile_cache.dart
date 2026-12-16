import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/core/data/models/user_profile_model.dart';
import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:logger/logger.dart';

/// Local cache for the current user profile backed by SharedPreferences.
///
/// Plain class (no Riverpod annotation) so it can be injected.
class ProfileCache {
  const ProfileCache();

  static const _key = 'cached_profile';

  Future<void> save(UserProfile profile) async {
    try {
      final model = UserProfileModel(
        id: profile.id,
        name: profile.name,
        lastName: profile.lastName,
        householdId: profile.householdId,
        role: profile.role,
      );
      await writeJson(_key, model.toJson());
    } on Exception catch (e, st) {
      // Cache is best-effort: a storage failure must not break the caller.
      Logger().w('ProfileCache.save failed', error: e, stackTrace: st);
    }
  }

  Future<UserProfile?> load() {
    return readJson(_key, (decoded) {
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return UserProfileModel.fromJson(decoded);
    });
  }

  Future<void> clear() => removeJson(_key);
}
