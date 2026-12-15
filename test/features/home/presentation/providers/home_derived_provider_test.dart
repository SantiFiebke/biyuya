import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/home/presentation/providers/home_derived_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/test_helpers.dart';

void main() {
  /// Overrides the source controllers with fixed state; the derived provider
  /// reads them via `watch`, so no Supabase is ever touched.
  ProviderContainer makeContainer({
    List<Expense> expenses = const [],
    List<Category> categories = const [],
  }) {
    final container = ProviderContainer(
      overrides: [
        expenseControllerProvider.overrideWithValue(
          AsyncData<List<Expense>>(expenses),
        ),
        categoryControllerProvider.overrideWithValue(
          AsyncData<List<Category>>(categories),
        ),
      ],
    );
    addTearDown(container.dispose);
    // homeDerivedProvider is autoDispose: keep it alive across the read.
    container.listen(homeDerivedProvider, (_, _) {});
    return container;
  }

  group('homeDerivedProvider.monthlyTotal', () {
    test('sums only current-month countable expenses', () {
      final now = DateTime.now();
      // Month arithmetic rolls year-1 correctly when now.month == 1.
      final prevMonth = DateTime(now.year, now.month - 1, 15);
      final container = makeContainer(
        categories: [
          makeCategory(),
          makeCategory(id: 2, kind: CategoryKind.income),
        ],
        expenses: [
          makeExpense(amount: 100, date: now),
          // Category 2 is non-countable → excluded from the total.
          makeExpense(id: 2, amount: 50, categoryId: 2, date: now),
          // Previous month → excluded from "this month".
          makeExpense(id: 3, amount: 999, date: prevMonth),
        ],
      );

      expect(container.read(homeDerivedProvider).monthlyTotal, 100);
    });

    test('counts the whole current month when no category excludes', () {
      final now = DateTime.now();
      final container = makeContainer(
        expenses: [
          makeExpense(amount: 100, date: now),
          makeExpense(id: 2, amount: 50, categoryId: 2, date: now),
        ],
      );

      expect(container.read(homeDerivedProvider).monthlyTotal, 150);
    });
  });

  group('homeDerivedProvider.recentSorted', () {
    test('keeps the five newest expenses, date descending', () {
      final now = DateTime.now();
      final container = makeContainer(
        expenses: [
          for (var day = 1; day <= 7; day++)
            makeExpense(
              id: day,
              amount: day.toDouble(),
              date: DateTime(now.year, now.month, day),
            ),
        ],
      );

      final recent = container.read(homeDerivedProvider).recentSorted;
      expect(recent, hasLength(5));
      expect(recent.map((e) => e.id).toList(), [7, 6, 5, 4, 3]);
    });
  });

  group('homeDerivedProvider.duplicateIds', () {
    test('flags only expenses sharing identical content', () {
      final now = DateTime.now();
      final container = makeContainer(
        categories: [makeCategory()],
        expenses: [
          makeExpense(id: 10, amount: 200, description: 'Groceries', date: now),
          makeExpense(id: 11, amount: 200, description: 'Groceries', date: now),
          makeExpense(id: 12, amount: 200, description: 'Otro', date: now),
        ],
      );

      final duplicates = container.read(homeDerivedProvider).duplicateIds;
      expect(duplicates, {10, 11});
      expect(duplicates, isNot(contains(12)));
    });
  });

  group('homeDerivedProvider projection', () {
    test('daysLeft reflects the remaining days of the month', () {
      final now = DateTime.now();
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;

      final container = makeContainer();

      expect(
        container.read(homeDerivedProvider).daysLeft,
        daysInMonth - now.day,
      );
    });

    test('projectedMonthEnd extrapolates the current spend run-rate', () {
      final now = DateTime.now();
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final container = makeContainer(
        categories: [makeCategory()],
        expenses: [makeExpense(amount: 120, date: now)],
      );

      final derived = container.read(homeDerivedProvider);
      expect(derived.monthlyTotal, 120);
      // Proyección de GASTO: gastado / día actual * días del mes (sempre ≥ 0).
      expect(
        derived.projectedMonthEnd,
        closeTo(120 / now.day * daysInMonth, 0.001),
      );
      expect(derived.projectedMonthEnd, greaterThan(0));
    });

    test('projectedMonthEnd stays positive with only expenses', () {
      final now = DateTime.now();
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final container = makeContainer(
        categories: [makeCategory()],
        expenses: [makeExpense(amount: 900, date: now)],
      );

      final derived = container.read(homeDerivedProvider);
      expect(derived.projectedMonthEnd, greaterThan(0));
      expect(
        derived.projectedMonthEnd,
        closeTo(900 / now.day * daysInMonth, 0.001),
      );
    });

    test('projectedMonthEnd is zero when nothing is counted', () {
      final container = makeContainer();

      expect(container.read(homeDerivedProvider).projectedMonthEnd, 0);
    });
  });
}
