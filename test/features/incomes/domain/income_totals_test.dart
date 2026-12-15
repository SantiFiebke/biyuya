import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/income_totals.dart';
import 'package:flutter_test/flutter_test.dart';

final _createdAt = DateTime(2025);

Category _category(int id, String name, CategoryKind? kind) {
  return Category(
    id: id,
    name: name,
    householdId: 42,
    createdAt: _createdAt,
    kind: kind,
  );
}

Income _income({
  required int id,
  required double amount,
  required int categoryId,
  DateTime? date,
}) {
  final d = date ?? DateTime(2026, 9, 10);
  return Income(
    id: id,
    amount: amount,
    date: d,
    householdId: 42,
    categoryId: categoryId,
    createdAt: d,
  );
}

void main() {
  group('includedCategoryIds', () {
    test('collects only categories with kind == income', () {
      final ids = includedCategoryIds([
        _category(1, 'Alimentos', CategoryKind.expense),
        _category(3, 'Sueldo', CategoryKind.income),
        _category(4, 'Freelance', CategoryKind.income),
      ]);

      expect(ids, {3, 4});
    });

    test('legacy kind=null is NOT an income category', () {
      // Null kind is treated as expense everywhere: never included here.
      expect(includedCategoryIds([_category(1, 'Legacy', null)]), isEmpty);
    });

    test('expense categories are never included', () {
      expect(
        includedCategoryIds([
          _category(1, 'Comida', CategoryKind.expense),
          _category(2, 'Transporte', CategoryKind.expense),
        ]),
        isEmpty,
      );
    });
  });

  group('sumCountableIncomes', () {
    test('sums only incomes whose category is in the included set', () {
      final incomes = [
        _income(id: 1, amount: 1000, categoryId: 3),
        _income(id: 2, amount: 500, categoryId: 4),
        // Expense categories never count as income.
        _income(id: 3, amount: 999, categoryId: 1),
      ];

      expect(sumCountableIncomes(incomes, {3, 4}), 1500);
    });

    test('empty included set sums to zero', () {
      final incomes = [_income(id: 1, amount: 1000, categoryId: 3)];

      expect(sumCountableIncomes(incomes, const {}), 0);
    });

    test('empty incomes list sums to zero', () {
      expect(sumCountableIncomes(const [], {3}), 0);
    });
  });

  group('sumCountableBy', () {
    test('includes income categories and excludes the rest', () {
      final incomes = [
        _income(id: 1, amount: 1000, categoryId: 3),
        _income(id: 2, amount: 250, categoryId: 4),
        _income(id: 3, amount: 500, categoryId: 1),
      ];
      final categories = [
        _category(1, 'Comida', CategoryKind.expense),
        _category(3, 'Sueldo', CategoryKind.income),
        _category(4, 'Freelance', CategoryKind.income),
      ];

      expect(sumCountableBy(incomes, categories), 1250);
    });

    test('null kind categories do not contribute to income totals', () {
      final incomes = [_income(id: 1, amount: 900, categoryId: 7)];

      expect(sumCountableBy(incomes, [_category(7, 'Legacy', null)]), 0);
    });
  });
}
