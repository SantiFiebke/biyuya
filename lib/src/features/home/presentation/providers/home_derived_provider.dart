import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_totals.dart';
import 'package:biyuya/src/features/expenses/domain/utils/duplicate_detection.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'home_derived_provider.g.dart';

/// Derived shape consumed by widgets — pure data, no I/O.
class HomeDerived {
  const new({
    required this.monthlyTotal,
    required this.recentSorted,
    required this.duplicateIds,
    required this.projectedMonthEnd,
    required this.daysLeft,
  });

  final double monthlyTotal;
  final List<Expense> recentSorted;
  final Set<int> duplicateIds;

  /// Proyección run-rate del gasto ([monthlyTotal]) al fin del mes.
  final double projectedMonthEnd;

  final int daysLeft;
}

/// Reactive derived provider: watches expenses + categories and computes
/// [HomeDerived]. All domain math lives here — never in build().
@riverpod
HomeDerived homeDerived(Ref ref) {
  // React to changes via watch(); values extracted from cached state.
  // select: a loading/error flip that keeps the same list must not recompute.
  final expenses = ref.watch(
    expenseControllerProvider.select((s) => s.value ?? const <Expense>[]),
  );
  final categories = ref.watch(
    categoryControllerProvider.select((s) => s.value ?? const <Category>[]),
  );
  final referenceDate = DateTime.now();

  final monthlyTotal = sumCountableBy(
    expenses.where(
      (e) =>
          e.date.year == referenceDate.year &&
          e.date.month == referenceDate.month,
    ),
    categories,
  );

  final sorted = List<Expense>.from(expenses)
    ..sort((a, b) => b.date.compareTo(a.date));
  final top5 = sorted.take(5).toList();
  final dupIds = findDuplicateExpenseIds(sorted);

  final daysInMonth = DateTime(
    referenceDate.year,
    referenceDate.month + 1,
    0,
  ).day;
  final daysLeft = daysInMonth - referenceDate.day;

  final projectedMonthEnd = _project(monthlyTotal, referenceDate);

  return HomeDerived(
    monthlyTotal: monthlyTotal,
    recentSorted: top5,
    duplicateIds: dupIds,
    projectedMonthEnd: projectedMonthEnd,
    daysLeft: daysLeft,
  );
}

/// Proyección run-rate del gasto al fin del mes (nunca negativa).
double _project(double spentSoFar, DateTime referenceDate) {
  if (spentSoFar <= 0) {
    return 0;
  }
  final daysInMonth = DateTime(
    referenceDate.year,
    referenceDate.month + 1,
    0,
  ).day;
  return spentSoFar / referenceDate.day * daysInMonth;
}
