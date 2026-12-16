import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/domain/models/category_model.dart';
import 'package:logger/logger.dart';

/// Local cache for categories backed by SharedPreferences.
///
/// Plain class (no Riverpod annotation) so it can be injected.
class CategoryCache {
  const CategoryCache();

  static const _key = 'cached_categories';

  Future<void> save(List<Category> categories) async {
    try {
      await writeJson(_key, categories.map(_toCacheJson).toList());
    } on Exception catch (e, st) {
      // Cache is best-effort: a storage failure must not break the caller.
      Logger().w('CategoryCache.save failed', error: e, stackTrace: st);
    }
  }

  Future<List<Category>?> load() {
    return readJson(_key, (decoded) {
      if (decoded is! List<dynamic>) {
        return null;
      }
      return decoded
          .map((e) => CategoryModel.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  Future<void> clear() => removeJson(_key);

  // Full map including id/created_at, unlike CategoryModel.toJson (insert payload).
  Map<String, dynamic> _toCacheJson(Category category) {
    return {
      'id': category.id,
      'name': category.name,
      'color': category.color,
      'icon': category.icon,
      'household_id': category.householdId,
      'budget_amount': category.budgetAmount,
      'kind': category.kind?.toJson(),
      'created_at': category.createdAt.toIso8601String(),
    };
  }
}
