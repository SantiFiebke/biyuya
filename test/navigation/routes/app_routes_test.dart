import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppRoute definitions', () {
    test('route names are unique', () {
      final names = AppRoute.values.map((r) => r.name).toList();

      expect(names.toSet(), hasLength(names.length));
    });

    test('route paths are unique', () {
      final paths = AppRoute.values.map((r) => r.path).toList();

      expect(paths.toSet(), hasLength(paths.length));
    });

    test('every path is absolute', () {
      for (final route in AppRoute.values) {
        expect(route.path, startsWith('/'), reason: route.name);
      }
    });
  });

  group('AppRoute parameterized helpers', () {
    test('expenseDetail builds the /expenses/:id detail location', () {
      final location = AppRoute.expenseDetail('42');

      expect(location, '/expenses/42');
      // Detail is a sub-route of the expenses branch, an id segment (not the
      // literal "new") distinguishing it from the create route.
      expect(location, startsWith('${AppRoute.expenses.path}/'));
      expect(location, isNot(AppRoute.expenseNew.path));
    });

    test('expenseEdit builds the /expenses/:id/edit location', () {
      expect(AppRoute.expenseEdit('42'), '/expenses/42/edit');
    });

    test('categoryEdit builds the /categories/:id/edit location', () {
      expect(AppRoute.categoryEdit('7'), '/categories/7/edit');
    });
  });
}
