import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/expenses/domain/debt_settlement.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_totals.dart';
import 'package:flutter_test/flutter_test.dart';

final _createdAt = DateTime(2025);

final _groceries = Category(
  id: 1,
  name: 'Groceries',
  householdId: 42,
  createdAt: _createdAt,
  kind: CategoryKind.expense,
);

final _transport = Category(
  id: 2,
  name: 'Transport',
  householdId: 42,
  createdAt: _createdAt,
  kind: CategoryKind.expense,
);

final _sueldo = Category(
  id: 3,
  name: 'Sueldo',
  householdId: 42,
  createdAt: _createdAt,
  kind: CategoryKind.income,
);

final _legacy = Category(
  id: 4,
  name: 'Legacy',
  householdId: 42,
  createdAt: _createdAt,
);

Expense _expense({
  required int id,
  required double amount,
  required int categoryId,
  String? userUuid,
  DateTime? date,
}) {
  final d = date ?? DateTime(2026, 9, 10);
  return Expense(
    id: id,
    amount: amount,
    date: d,
    householdId: 42,
    categoryId: categoryId,
    createdAt: d,
    userUuid: userUuid,
  );
}

const _ana = UserProfile(id: 'a', name: 'Ana', lastName: 'Perez');
const _beto = UserProfile(id: 'b', name: 'Beto', lastName: 'Gomez');

void main() {
  group('excludedCategoryIds', () {
    test('excludes income categories by kind', () {
      final ids = excludedCategoryIds([_groceries, _transport, _sueldo]);

      expect(ids, {3});
    });

    test('kind == expense is never excluded', () {
      expect(excludedCategoryIds([_groceries, _transport]), isEmpty);
    });

    test('kind == null is never excluded (treated as expense)', () {
      // Legacy rows/cache without `kind` must stay countable.
      expect(excludedCategoryIds([_legacy]), isEmpty);
    });

    test('mixed kinds: excluded set is exactly the income ids', () {
      final ids = excludedCategoryIds([
        _legacy,
        _groceries,
        _sueldo,
        Category(
          id: 7,
          name: 'Otro ingreso',
          householdId: 42,
          createdAt: _createdAt,
          kind: CategoryKind.income,
        ),
      ]);

      expect(ids, {3, 7});
    });
  });

  group('sumCountableExpenses', () {
    test('sums only expenses outside the excluded set', () {
      final expenses = [
        _expense(id: 1, amount: 100, categoryId: 1),
        _expense(id: 2, amount: 50, categoryId: 2),
        _expense(id: 3, amount: 999, categoryId: 3),
        _expense(id: 4, amount: 25.5, categoryId: 1),
      ];

      expect(sumCountableExpenses(expenses, {3}), 175.5);
      // Without exclusion everything counts.
      expect(sumCountableExpenses(expenses, const {}), 1174.5);
    });

    test('income-kind categories are excluded from expense totals', () {
      final expenses = [
        _expense(id: 1, amount: 100, categoryId: 1),
        // Should not happen in practice, but an expense row in an income
        // category must never inflate the expense total.
        _expense(id: 2, amount: 5000, categoryId: 3),
      ];

      expect(sumCountableExpenses(expenses, {3}), 100);
    });

    test('kind == null categories count like plain expenses', () {
      final expenses = [
        _expense(id: 1, amount: 100, categoryId: 1),
        _expense(id: 2, amount: 40, categoryId: 4),
      ];

      expect(
        sumCountableExpenses(
          expenses,
          excludedCategoryIds([_groceries, _legacy]),
        ),
        140,
      );
    });
  });

  group('sumCountableBy', () {
    test('excludes income amounts when categories passed directly', () {
      final expenses = [
        _expense(id: 1, amount: 100, categoryId: 1),
        _expense(id: 2, amount: 500, categoryId: 3),
        _expense(id: 3, amount: 40, categoryId: 2),
      ];

      expect(sumCountableBy(expenses, [_groceries, _transport, _sueldo]), 140);
    });

    test(
      'regression: all-expense categories give the same total as before kind',
      () {
        // Expense-only households must keep the pre-migration totals
        // (no kind field existed, everything counted).
        final expenses = [
          _expense(id: 1, amount: 100, categoryId: 1),
          _expense(id: 2, amount: 50, categoryId: 2),
          _expense(id: 3, amount: 25.5, categoryId: 1),
        ];

        final withKinds = sumCountableBy(expenses, [_groceries, _transport]);
        final withoutCategories = sumCountableExpenses(expenses, const {});

        expect(withKinds, 175.5);
        expect(withKinds, withoutCategories);
      },
    );
  });

  group('settleDebts excludedCategoryIds', () {
    test('income category expenses are not counted in balances/total', () {
      final expenses = [
        _expense(id: 1, amount: 100, categoryId: 1, userUuid: 'a'),
        _expense(id: 2, amount: 500, categoryId: 3, userUuid: 'a'),
      ];
      const members = [_ana, _beto];

      final withExclusion = settleDebts(
        expenses: expenses,
        members: members,
        year: 2026,
        month: 9,
        excludedCategoryIds: {3},
      );
      final withoutExclusion = settleDebts(
        expenses: expenses,
        members: members,
        year: 2026,
        month: 9,
      );

      // Excluded: pot 100, share 50, Beto owes Ana 50.
      expect(withExclusion, [
        const DebtTransfer(
          fromUuid: 'b',
          fromName: 'Beto Gomez',
          toUuid: 'a',
          toName: 'Ana Perez',
          amount: 50,
        ),
      ]);

      // Not excluded: pot 600, share 300, Beto owes Ana 300.
      expect(withoutExclusion, [
        const DebtTransfer(
          fromUuid: 'b',
          fromName: 'Beto Gomez',
          toUuid: 'a',
          toName: 'Ana Perez',
          amount: 300,
        ),
      ]);
    });
  });
}
