import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_totals.dart';
import 'package:biyuya/src/features/expenses/domain/utils/duplicate_detection.dart';
import 'package:biyuya/src/features/home/presentation/providers/home_derived_provider.dart';

/// Pure helper: computes [HomeDerived] from expenses + categories.
/// Available as a standalone utility; the reactive consumer lives in
/// [package:biyuya/src/features/home/presentation/providers/home_derived_provider].
HomeDerived computeHomeDerived({
  required List<Expense> expenses,
  required List<Category> categories,
  DateTime? now,
}) {
  final referenceDate = now ?? DateTime.now();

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

  final projectedMonthEnd = _project(
    daysLeft >= 0 ? monthlyTotal : 0,
    referenceDate,
  );

  return HomeDerived(
    monthlyTotal: monthlyTotal,
    recentSorted: top5,
    duplicateIds: dupIds,
    projectedMonthEnd: projectedMonthEnd,
    daysLeft: daysLeft,
  );
}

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
