import 'dart:async';

import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/reports/data/repositories/report_repository_impl.dart';
import 'package:biyuya/src/features/reports/domain/repositories/report_repository_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../../helpers/test_helpers.dart';

/// Records every `getExpensesByMonth` call and serves expenses from a
/// `'year-month'` map; when [failure] is set every month fetch fails.
class _FakeExpenseRepository implements ExpenseRepositoryBase {
  final List<({int householdId, int year, int month})> monthCalls = [];
  final Map<String, List<Expense>> expensesByMonth = <String, List<Expense>>{};
  final Map<String, Completer<Result<List<Expense>, ExpenseFailure>>> gates =
      <String, Completer<Result<List<Expense>, ExpenseFailure>>>{};
  List<Expense> allExpenses = const <Expense>[];
  ExpenseFailure? failure;

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpensesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async {
    monthCalls.add((householdId: householdId, year: year, month: month));
    final gate = gates['$year-$month'];
    if (gate != null) {
      return await gate.future;
    }
    final failure = this.failure;
    if (failure != null) {
      return Error(failure);
    }
    return Success(expensesByMonth['$year-$month'] ?? const <Expense>[]);
  }

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpenses({
    required int householdId,
  }) async {
    final failure = this.failure;
    if (failure != null) {
      return Error(failure);
    }
    return Success(allExpenses);
  }

  @override
  Future<Result<Expense, ExpenseFailure>> createExpense({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async => throw UnimplementedError();

  @override
  Future<Result<Expense, ExpenseFailure>> updateExpense({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async => throw UnimplementedError();

  @override
  Future<Result<void, ExpenseFailure>> deleteExpense({required int id}) async =>
      throw UnimplementedError();

  @override
  Future<Result<Expense?, ExpenseFailure>> getExpenseById({required int id}) =>
      throw UnimplementedError();

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpensesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async => throw UnimplementedError();
}

/// Income repository with per-month gates to hold fetches open during
/// concurrency tests.
class _GatedIncomeRepository extends FakeIncomeRepository {
  final List<({int householdId, int year, int month})> monthCalls = [];
  final Map<String, Completer<Result<List<Income>, IncomeFailure>>> gates =
      <String, Completer<Result<List<Income>, IncomeFailure>>>{};

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) {
    monthCalls.add((householdId: householdId, year: year, month: month));
    final gate = gates['$year-$month'];
    if (gate != null) {
      return gate.future;
    }
    return super.getIncomesByMonth(
      householdId: householdId,
      year: year,
      month: month,
    );
  }
}

void main() {
  late _FakeExpenseRepository expenseRepo;
  late FakeIncomeRepository incomeRepo;
  late List<Category> categories;
  late ReportRepositoryImpl repository;

  setUp(() {
    expenseRepo = _FakeExpenseRepository();
    incomeRepo = FakeIncomeRepository();
    repository = ReportRepositoryImpl(expenseRepo, incomeRepo);

    // September 2026 (current month under test).
    expenseRepo.expensesByMonth['2026-9'] = [
      makeExpense(amount: 300, date: DateTime(2026, 9)),
      makeExpense(id: 2, amount: 150, categoryId: 2, date: DateTime(2026, 9)),
    ];
    // August 2026 (previous month rollover).
    expenseRepo.expensesByMonth['2026-8'] = [
      makeExpense(id: 3, amount: 200, date: DateTime(2026, 8)),
    ];

    // Categories are now passed in by the caller (categoriesProvider), no
    // longer fetched by the repository itself.
    categories = [
      makeCategory(name: 'Comida'),
      makeCategory(id: 2, name: 'Transporte'),
      makeCategory(id: 9, name: 'Sueldo', kind: CategoryKind.income),
      makeCategory(id: 10, name: 'Mascotas'),
    ];
  });

  group('ReportRepositoryImpl.getMonthlyReport', () {
    test(
      'fetches current AND previous month from the expense repository',
      () async {
        final result = await repository.getMonthlyReport(
          householdId: 1,
          year: 2026,
          month: 9,
          categories: categories,
        );

        expect(result.isSuccess(), isTrue);
        expect(
          expenseRepo.monthCalls,
          contains((householdId: 1, year: 2026, month: 9)),
          reason: 'current month must be fetched',
        );
        expect(
          expenseRepo.monthCalls,
          contains((householdId: 1, year: 2026, month: 8)),
          reason: 'previous month rollover must be fetched',
        );
        expect(expenseRepo.monthCalls, hasLength(2));
      },
    );

    test(
      'totals and breakdowns derive from the expense repository data and the '
      'passed categories',
      () async {
        final result = await repository.getMonthlyReport(
          householdId: 1,
          year: 2026,
          month: 9,
          categories: categories,
        );

        expect(result.isSuccess(), isTrue);
        final report = result.when(
          (report) => report,
          (failure) => throw StateError('expected Success, got $failure'),
        );

        expect(report.year, 2026);
        expect(report.month, 9);
        expect(report.total, 450); // 300 + 150
        expect(report.previousTotal, 200); // August
        expect(report.variation, closeTo(125.0, 0.001)); // (450-200)/200*100

        // Sorted by amount desc: Comida (300) then Transporte (150).
        expect(report.categoryBreakdowns, hasLength(2));

        final comida = report.categoryBreakdowns[0];
        expect(comida.categoryId, 1);
        expect(comida.categoryName, 'Comida');
        expect(comida.amount, 300);
        expect(comida.percentage, closeTo(300 / 450 * 100, 0.001));
        expect(comida.previousAmount, 200);

        final transporte = report.categoryBreakdowns[1];
        expect(transporte.categoryId, 2);
        expect(transporte.categoryName, 'Transporte');
        expect(transporte.amount, 150);
        expect(transporte.percentage, closeTo(150 / 450 * 100, 0.001));
        expect(transporte.previousAmount, 0);
      },
    );

    test('expense repository error maps to Error(ReportFailure)', () async {
      expenseRepo.failure = const ExpenseFailure('db exploded');

      final result = await repository.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );

      expect(result.isError(), isTrue);
      final failure = result.when(
        (report) => throw StateError('expected Error, got $report'),
        (failure) => failure,
      );
      expect(failure, isA<ReportFailure>());
      expect(failure.message, contains('db exploded'));
    });

    test(
      'starts current, previous and income fetches before awaiting any',
      () async {
        final current = Completer<Result<List<Expense>, ExpenseFailure>>();
        final previous = Completer<Result<List<Expense>, ExpenseFailure>>();
        final incomes = Completer<Result<List<Income>, IncomeFailure>>();
        final gatedIncome = _GatedIncomeRepository();
        final repo = ReportRepositoryImpl(expenseRepo, gatedIncome);
        expenseRepo.gates['2026-9'] = current;
        expenseRepo.gates['2026-8'] = previous;
        gatedIncome.gates['2026-9'] = incomes;

        final future = repo.getMonthlyReport(
          householdId: 1,
          year: 2026,
          month: 9,
          categories: categories,
        );
        await waitForLoad();

        expect(
          expenseRepo.monthCalls,
          containsAll(<({int householdId, int year, int month})>[
            (householdId: 1, year: 2026, month: 9),
            (householdId: 1, year: 2026, month: 8),
          ]),
        );
        expect(
          gatedIncome.monthCalls,
          contains((householdId: 1, year: 2026, month: 9)),
        );

        // Complete out of order: incomes, previous month, then current month.
        incomes.complete(const Success(<Income>[]));
        await waitForLoad();
        previous.complete(
          Success([makeExpense(id: 3, amount: 200, date: DateTime(2026, 8))]),
        );
        await waitForLoad();
        current.complete(
          Success([
            makeExpense(amount: 300, date: DateTime(2026, 9)),
            makeExpense(
              id: 2,
              amount: 150,
              categoryId: 2,
              date: DateTime(2026, 9),
            ),
          ]),
        );

        final result = await future;
        final report = result.when(
          (report) => report,
          (failure) => throw StateError('expected Success, got $failure'),
        );
        expect(report.total, 450);
        expect(report.previousTotal, 200);
        expect(report.variation, closeTo(125.0, 0.001));
      },
    );

    test('concurrent failure still maps to Error(ReportFailure)', () async {
      final current = Completer<Result<List<Expense>, ExpenseFailure>>();
      final previous = Completer<Result<List<Expense>, ExpenseFailure>>();
      final incomes = Completer<Result<List<Income>, IncomeFailure>>();
      final gatedIncome = _GatedIncomeRepository();
      final repo = ReportRepositoryImpl(expenseRepo, gatedIncome);
      expenseRepo.gates['2026-9'] = current;
      expenseRepo.gates['2026-8'] = previous;
      gatedIncome.gates['2026-9'] = incomes;

      final future = repo.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );
      await waitForLoad();

      expect(expenseRepo.monthCalls, hasLength(2));
      expect(gatedIncome.monthCalls, hasLength(1));

      current.complete(const Error(ExpenseFailure('db exploded')));
      previous.complete(const Success(<Expense>[]));
      incomes.complete(const Success(<Income>[]));

      final result = await future;
      expect(result.isError(), isTrue);
      final failure = result.when(
        (report) => throw StateError('expected Error, got $report'),
        (failure) => failure,
      );
      expect(failure, isA<ReportFailure>());
      expect(failure.message, contains('db exploded'));
    });
  });

  group('ReportRepositoryImpl.getMonthlyReport incomes', () {
    Income income({
      required int id,
      required double amount,
      int categoryId = 9,
    }) {
      return Income(
        id: id,
        amount: amount,
        date: DateTime(2026, 9, 10),
        householdId: 1,
        categoryId: categoryId,
        createdAt: DateTime(2026, 9, 10),
      );
    }

    test('incomeTotal sums only income-kind categories', () async {
      incomeRepo.incomesByMonth['2026-9'] = [
        income(id: 1, amount: 1000),
        income(id: 2, amount: 500),
        // Expense/unknown-kind categories are not income.
        income(id: 3, amount: 300, categoryId: 10),
        income(id: 4, amount: 700, categoryId: 2),
      ];

      final result = await repository.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );

      final report = result.when(
        (report) => report,
        (failure) => throw StateError('expected Success, got $failure'),
      );
      expect(report.incomeTotal, 1500);
      // Expense totals are unaffected by incomes.
      expect(report.total, 450);
    });

    test('incomeBreakdowns group by category over incomeTotal', () async {
      incomeRepo.incomesByMonth['2026-9'] = [
        income(id: 1, amount: 1000),
        income(id: 2, amount: 500),
      ];

      final result = await repository.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );

      final report = result.when(
        (report) => report,
        (failure) => throw StateError('expected Success, got $failure'),
      );
      final breakdown = report.incomeBreakdowns.single;
      expect(breakdown.categoryId, 9);
      expect(breakdown.categoryName, 'Sueldo');
      expect(breakdown.amount, 1500);
      expect(breakdown.percentage, closeTo(100, 0.001));
      expect(breakdown.isExpense, isFalse);
    });

    test('net = incomeTotal - countable expenses', () async {
      incomeRepo.incomesByMonth['2026-9'] = [income(id: 1, amount: 1000)];

      final result = await repository.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );

      final report = result.when(
        (report) => report,
        (failure) => throw StateError('expected Success, got $failure'),
      );
      expect(report.incomeTotal, 1000);
      expect(report.total, 450);
      expect(report.net, 550);
    });

    test('without incomes net is minus the expense total', () async {
      final result = await repository.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );

      final report = result.when(
        (report) => report,
        (failure) => throw StateError('expected Success, got $failure'),
      );
      expect(report.incomeTotal, 0);
      expect(report.incomeBreakdowns, isEmpty);
      expect(report.net, -450);
    });

    test('income repository error maps to Error(ReportFailure)', () async {
      // FakeIncomeRepository has no failure switch; force one via a throwing
      // subclass.
      final failing = _FailingIncomeRepository();
      final repo = ReportRepositoryImpl(expenseRepo, failing);

      final result = await repo.getMonthlyReport(
        householdId: 1,
        year: 2026,
        month: 9,
        categories: categories,
      );

      expect(result.isError(), isTrue);
    });
  });

  group('ReportRepositoryImpl.getWeeklyReport', () {
    // Monday 2026-09-07; week = [09-07, 09-14), previous = [08-31, 09-07).
    final weekStart = DateTime(2026, 9, 7);

    test('excludes income categories from the weekly total', () async {
      expenseRepo.allExpenses = [
        makeExpense(amount: 100, date: DateTime(2026, 9, 8)),
        makeExpense(
          id: 2,
          amount: 500,
          categoryId: 10,
          date: DateTime(2026, 9, 9),
        ),
        makeExpense(
          id: 3,
          amount: 400,
          categoryId: 9,
          date: DateTime(2026, 9, 10),
        ),
      ];

      final result = await repository.getWeeklyReport(
        householdId: 1,
        weekStart: weekStart,
        categories: categories,
      );

      final report = result.when(
        (report) => report,
        (failure) => throw StateError('expected Success, got $failure'),
      );
      expect(report.total, 600); // 100 + 500, income 400 excluded
      expect(
        report.breakdowns.firstWhere((b) => b.categoryId == 9).isExpense,
        isFalse,
      );
    });

    test(
      'variation is (total - previousWeekTotal) / previousWeekTotal * 100',
      () async {
        expenseRepo.allExpenses = [
          makeExpense(amount: 300, date: DateTime(2026, 9, 7)),
          makeExpense(id: 2, date: DateTime(2026, 9, 8)),
          makeExpense(id: 3, amount: 200, date: DateTime(2026, 9)),
        ];

        final result = await repository.getWeeklyReport(
          householdId: 1,
          weekStart: weekStart,
          categories: categories,
        );

        expect(result.isSuccess(), isTrue);
        final report = result.when(
          (report) => report,
          (failure) => throw StateError('expected Success, got $failure'),
        );

        expect(report.total, 400); // 300 + 100
        expect(report.previousWeekTotal, 200);
        expect(report.variation, closeTo(100.0, 0.001)); // (400-200)/200*100
        expect(report.weekEnd, DateTime(2026, 9, 14));
        expect(report.year, 2026);
      },
    );

    test('variation is 0 when previousWeekTotal is 0', () async {
      expenseRepo.allExpenses = [
        makeExpense(amount: 300, date: DateTime(2026, 9, 7)),
      ];

      final result = await repository.getWeeklyReport(
        householdId: 1,
        weekStart: weekStart,
        categories: categories,
      );

      final report = result.when(
        (report) => report,
        (failure) => throw StateError('expected Success, got $failure'),
      );

      expect(report.previousWeekTotal, 0);
      expect(report.variation, 0.0);
      expect(report.hasPreviousData, isFalse);
    });
  });
}

/// Income repository whose month fetch always fails — exercises the error
/// branch of `getMonthlyReport`.
class _FailingIncomeRepository extends FakeIncomeRepository {
  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async => const Error(IncomeFailure('income db down'));
}
