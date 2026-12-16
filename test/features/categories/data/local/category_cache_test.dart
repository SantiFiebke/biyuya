import 'package:biyuya/src/features/categories/data/local/category_cache.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/test_helpers.dart';

class _ThrowingCategory extends Category {
  _ThrowingCategory()
    : super(id: 99, name: 'x', householdId: 1, createdAt: DateTime(2025));

  @override
  String get name => throw Exception('storage failure');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cache = CategoryCache();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('CategoryCache', () {
    test('save/load round-trips category fields', () async {
      final categories = [
        makeCategory(
          id: 5,
          name: 'Sueldo',
          budgetAmount: 1500,
          kind: CategoryKind.income,
        ),
      ];

      await cache.save(categories);
      final loaded = await cache.load();

      expect(loaded, isNotNull);
      expect(loaded!.single.id, 5);
      expect(loaded.single.name, 'Sueldo');
      expect(loaded.single.householdId, 1);
      expect(loaded.single.budgetAmount, 1500);
      expect(loaded.single.kind, CategoryKind.income);
    });

    test('load returns null for invalid JSON', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_categories': '{not valid json',
      });

      expect(await cache.load(), isNull);
    });

    test('load returns null when JSON is not a list', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_categories': '{"name":"Food"}',
      });

      expect(await cache.load(), isNull);
    });

    test('clear removes cached categories', () async {
      await cache.save([makeCategory()]);

      await cache.clear();

      expect(await cache.load(), isNull);
    });

    test('save is best-effort when serialization fails', () async {
      await cache.save([makeCategory()]);

      await expectLater(cache.save([_ThrowingCategory()]), completes);

      final loaded = await cache.load();
      expect(loaded, isNotNull);
      expect(loaded!.single.id, 1);
    });
  });
}
