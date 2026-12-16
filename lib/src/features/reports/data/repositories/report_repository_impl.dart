import 'package:biyuya/src/core/domain/failure.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_totals.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/income_totals.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/reports/domain/entities/category_breakdown.dart';
import 'package:biyuya/src/features/reports/domain/entities/monthly_report.dart';
import 'package:biyuya/src/features/reports/domain/entities/weekly_category_breakdown.dart';
import 'package:biyuya/src/features/reports/domain/entities/weekly_report.dart';
import 'package:biyuya/src/features/reports/domain/repositories/report_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';

/// Señal interna del repo: un fetch del reporte falló. Solo la captura
/// [ReportRepositoryImpl.getMonthlyReport], que la traduce al `Error` del
/// reporte (evita 3 `Result.when` anidados).
class _ReportFetchFailure implements Exception {
  const _ReportFetchFailure(this.failure);

  final ReportFailure failure;
}

class ReportRepositoryImpl implements ReportRepositoryBase {
  const ReportRepositoryImpl(this._expenseRepository, this._incomeRepository);

  final ExpenseRepositoryBase _expenseRepository;
  final IncomeRepositoryBase _incomeRepository;

  @override
  Future<Result<MonthlyReport, ReportFailure>> getMonthlyReport({
    required int householdId,
    required int year,
    required int month,
    required List<Category> categories,
  }) async {
    try {
      final currentExpensesFuture = _expenseRepository.getExpensesByMonth(
        householdId: householdId,
        year: year,
        month: month,
      );

      final previousMonth = month == 1 ? 12 : month - 1;
      final previousYear = month == 1 ? year - 1 : year;
      final previousExpensesFuture = _expenseRepository.getExpensesByMonth(
        householdId: householdId,
        year: previousYear,
        month: previousMonth,
      );

      final incomesFuture = _incomeRepository.getIncomesByMonth(
        householdId: householdId,
        year: year,
        month: month,
      );

      final currentExpenses = _unwrap(await currentExpensesFuture);
      final previousExpenses = _unwrap(await previousExpensesFuture);
      final incomes = _unwrap(await incomesFuture);

      return Success(
        _buildMonthly(
          currentExpenses: currentExpenses,
          previousExpenses: previousExpenses,
          incomes: incomes,
          categories: categories,
          year: year,
          month: month,
        ),
      );
    } on _ReportFetchFailure catch (failure) {
      return Error<MonthlyReport, ReportFailure>(failure.failure);
    }
  }

  /// Valor de un [Result]; en fallo re-lanza [_ReportFetchFailure] para cortar
  /// con guard clauses en vez de 3 `Result.when` anidados.
  T _unwrap<T, F extends Failure>(Result<T, F> result) => result.when(
    (value) => value,
    (failure) => throw _ReportFetchFailure(ReportFailure(failure.message)),
  );

  /// Cálculo puro del reporte mensual con los tres fetch ya resueltos.
  MonthlyReport _buildMonthly({
    required List<Expense> currentExpenses,
    required List<Expense> previousExpenses,
    required List<Income> incomes,
    required List<Category> categories,
    required int year,
    required int month,
  }) {
    final excludedIds = excludedCategoryIds(categories);
    final incomeIds = includedCategoryIds(categories);

    final total = sumCountableExpenses(currentExpenses, excludedIds);
    final previousTotal = sumCountableExpenses(previousExpenses, excludedIds);

    final variation = previousTotal > 0
        ? ((total - previousTotal) / previousTotal) * 100
        : 0.0;

    final categoryBreakdowns = _calculateCategoryBreakdowns(
      expenses: currentExpenses,
      previousExpenses: previousExpenses,
      total: total,
      categories: categories,
    );

    final incomeTotal = sumCountableIncomes(incomes, incomeIds);

    return MonthlyReport(
      total: total,
      previousTotal: previousTotal,
      variation: variation,
      categoryBreakdowns: categoryBreakdowns,
      incomeTotal: incomeTotal,
      incomeBreakdowns: _calculateIncomeBreakdowns(
        incomes: incomes,
        incomeIds: incomeIds,
        incomeTotal: incomeTotal,
        categories: categories,
      ),
      year: year,
      month: month,
    );
  }

  @override
  Future<Result<WeeklyReport, ReportFailure>> getWeeklyReport({
    required int householdId,
    required DateTime weekStart,
    required List<Category> categories,
  }) async {
    final result = await _expenseRepository.getExpenses(
      householdId: householdId,
    );

    return switch (result) {
      Success(:final success) => Success(
        _buildWeeklyReport(
          expenses: success,
          weekStart: weekStart,
          categories: categories,
        ),
      ),
      Error(:final error) => Error<WeeklyReport, ReportFailure>(
        ReportFailure(error.message),
      ),
    };
  }

  WeeklyReport _buildWeeklyReport({
    required List<Expense> expenses,
    required DateTime weekStart,
    required List<Category> categories,
  }) {
    // ponytail: un solo fetch de todos los gastos del hogar y filtro en
    // memoria; una semana cruza meses, así que getExpensesByMonth no sirve.
    // Si el volumen crece, pasar a getExpensesPage con rango de fechas.
    final weekEnd = weekStart.add(const Duration(days: 7));
    final previousStart = weekStart.subtract(const Duration(days: 7));

    final currentWeek = expenses
        .where((e) => !e.date.isBefore(weekStart) && e.date.isBefore(weekEnd))
        .toList();
    final previousWeek = expenses
        .where(
          (e) => !e.date.isBefore(previousStart) && e.date.isBefore(weekStart),
        )
        .toList();

    final excludedIds = excludedCategoryIds(categories);
    final total = sumCountableExpenses(currentWeek, excludedIds);
    final previousWeekTotal = sumCountableExpenses(previousWeek, excludedIds);
    final variation = previousWeekTotal > 0
        ? ((total - previousWeekTotal) / previousWeekTotal) * 100
        : 0.0;

    return WeeklyReport(
      weekStart: weekStart,
      weekEnd: weekEnd,
      total: total,
      previousWeekTotal: previousWeekTotal,
      variation: variation,
      breakdowns: _calculateWeeklyBreakdowns(
        expenses: currentWeek,
        categories: categories,
      ),
      year: weekStart.year,
      week: _weekOfYear(weekStart),
    );
  }

  List<CategoryBreakdown> _calculateCategoryBreakdowns({
    required List<Expense> expenses,
    required List<Expense> previousExpenses,
    required double total,
    required List<Category> categories,
  }) {
    final categoryTotals = <int, double>{};
    for (final expense in expenses) {
      final categoryId = expense.categoryId;
      categoryTotals[categoryId] =
          (categoryTotals[categoryId] ?? 0) + expense.amount;
    }

    final previousCategoryTotals = <int, double>{};
    for (final expense in previousExpenses) {
      final categoryId = expense.categoryId;
      previousCategoryTotals[categoryId] =
          (previousCategoryTotals[categoryId] ?? 0) + expense.amount;
    }

    // Unión: categorías presentes en el mes actual O en el anterior.
    final categoryIds = <int>{
      ...categoryTotals.keys,
      ...previousCategoryTotals.keys,
    };

    if (categoryIds.isEmpty) {
      return [];
    }

    final breakdowns = <CategoryBreakdown>[];
    for (final categoryId in categoryIds) {
      final category = categories.where((c) => c.id == categoryId).firstOrNull;
      final amount = categoryTotals[categoryId] ?? 0;
      final previousAmount = previousCategoryTotals[categoryId] ?? 0;
      // isExpense derivado de kind: income nunca es gasto.
      final isExpense = category?.kind != CategoryKind.income;
      // Categorías no-gasto no consumen % del total de gastos.
      final percentage = isExpense && total > 0 ? (amount / total) * 100 : 0.0;

      breakdowns.add(
        CategoryBreakdown(
          categoryId: categoryId,
          categoryName: category?.name ?? 'Sin categoría',
          categoryColor: category?.color,
          categoryIcon: category?.icon,
          budgetAmount: category?.budgetAmount,
          amount: amount,
          percentage: percentage,
          previousAmount: previousAmount,
          isExpense: isExpense,
        ),
      );
    }

    breakdowns.sort((a, b) => b.amount.compareTo(a.amount));

    return breakdowns;
  }

  /// Desglose de ingresos del mes por categoría. Reusa [CategoryBreakdown] con
  /// `isExpense: false` y porcentaje sobre [incomeTotal] (no sobre gastos).
  List<CategoryBreakdown> _calculateIncomeBreakdowns({
    required List<Income> incomes,
    required Set<int> incomeIds,
    required double incomeTotal,
    required List<Category> categories,
  }) {
    final categoryTotals = <int, double>{};
    for (final income in incomes) {
      if (!incomeIds.contains(income.categoryId)) {
        continue;
      }
      categoryTotals[income.categoryId] =
          (categoryTotals[income.categoryId] ?? 0) + income.amount;
    }

    final breakdowns = <CategoryBreakdown>[];
    for (final entry in categoryTotals.entries) {
      final category = categories.where((c) => c.id == entry.key).firstOrNull;
      breakdowns.add(
        CategoryBreakdown(
          categoryId: entry.key,
          categoryName: category?.name ?? 'Sin categoría',
          categoryColor: category?.color,
          categoryIcon: category?.icon,
          amount: entry.value,
          percentage: incomeTotal > 0 ? (entry.value / incomeTotal) * 100 : 0.0,
          isExpense: false,
        ),
      );
    }

    breakdowns.sort((a, b) => b.amount.compareTo(a.amount));

    return breakdowns;
  }

  List<WeeklyCategoryBreakdown> _calculateWeeklyBreakdowns({
    required List<Expense> expenses,
    required List<Category> categories,
  }) {
    final categoryTotals = <int, double>{};
    for (final expense in expenses) {
      final categoryId = expense.categoryId;
      categoryTotals[categoryId] =
          (categoryTotals[categoryId] ?? 0) + expense.amount;
    }

    final breakdowns = <WeeklyCategoryBreakdown>[];
    for (final entry in categoryTotals.entries) {
      final category = categories.where((c) => c.id == entry.key).firstOrNull;
      breakdowns.add(
        WeeklyCategoryBreakdown.fromBudget(
          categoryId: entry.key,
          categoryName: category?.name ?? 'Sin categoría',
          amount: entry.value,
          // Sin presupuesto cargado: hasBudget false → status ok, sin
          // semáforo en la UI.
          budgetAmount: category?.budgetAmount,
          categoryColor: category?.color,
          categoryIcon: category?.icon,
          isExpense: category?.kind != CategoryKind.income,
        ),
      );
    }

    breakdowns.sort((a, b) => b.amount.compareTo(a.amount));

    return breakdowns;
  }

  /// Número de semana dentro del año (semanas que empiezan en lunes).
  int _weekOfYear(DateTime date) {
    final jan1 = DateTime(date.year);
    final daysSinceMonday = date.difference(jan1).inDays + jan1.weekday - 1;
    return daysSinceMonday ~/ 7 + 1;
  }
}
