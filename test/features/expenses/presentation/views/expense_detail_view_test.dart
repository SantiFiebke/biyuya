import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/expenses/presentation/views/expense_detail_view.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

// ---------------------------------------------------------------------------
// Fake repository — lightweight inline copy (from expense_sync_service_test)
// Stubbed per-test via [getExpenseByIdFn].
// ---------------------------------------------------------------------------

class _FakeExpenseRepository implements ExpenseRepositoryBase {
  Future<Result<Expense?, ExpenseFailure>> Function(int id) getExpenseByIdFn =
      (id) async => const Error<Expense?, ExpenseFailure>(
        ExpenseFailure('not implemented'),
      );

  @override
  Future<Result<Expense?, ExpenseFailure>> getExpenseById({required int id}) =>
      getExpenseByIdFn(id);

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpenses({
    required int householdId,
  }) async => const Success([]);

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpensesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async => const Success([]);

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpensesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async => const Error(ExpenseFailure('getExpensesPage no implementado'));

  @override
  Future<Result<Expense, ExpenseFailure>> createExpense({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async => const Error(ExpenseFailure('not implemented'));

  @override
  Future<Result<Expense, ExpenseFailure>> updateExpense({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async => const Error(ExpenseFailure('not implemented'));

  @override
  Future<Result<void, ExpenseFailure>> deleteExpense({required int id}) async =>
      const Success(null);
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

final _pendingExpense = Expense(
  id: 2,
  amount: 50,
  date: DateTime(2025, 7, 12),
  description: 'Pending',
  householdId: 1,
  categoryId: 1,
  userUuid: 'user-1',
  clientId: 'client-2',
  syncStatus: ExpenseSyncStatus.pending,
  createdAt: DateTime(2025, 7, 12),
);

final _syncedExpense = Expense(
  id: 1,
  amount: 200,
  date: DateTime(2025, 7, 10),
  description: 'Synced',
  householdId: 1,
  categoryId: 1,
  userUuid: 'user-1',
  createdAt: DateTime(2025, 7, 10),
);

// ---------------------------------------------------------------------------
// Provider overrides
// ---------------------------------------------------------------------------

/// Builds repository overrides for the given expense lookup fixture.
List<Override> _repoOverrides(Expense? fixture) => [
  expenseRepositoryProvider.overrideWithValue(
    _FakeExpenseRepository()
      ..getExpenseByIdFn = (id) async =>
          Success<Expense?, ExpenseFailure>(fixture),
  ),
];

void main() {
  group('ExpenseDetailView pending actions', () {
    testWidgets('shows "Descartar" action for a pending expense', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: ExpenseDetailView(expenseId: _pendingExpense.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              const AsyncData<List<Category>>([]),
            ),
            ..._repoOverrides(_pendingExpense),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Descartar'), findsOneWidget);
      expect(find.byTooltip('Editar'), findsNothing);
    });

    testWidgets('shows "Editar" and no "Descartar" for a synced expense', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: ExpenseDetailView(expenseId: _syncedExpense.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              const AsyncData<List<Category>>([]),
            ),
            ..._repoOverrides(_syncedExpense),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Editar'), findsOneWidget);
      expect(find.byTooltip('Descartar'), findsNothing);
    });
  });

  // Regression: `_EditButton` pushed the edit route WITHOUT `extra`, so the
  // form received a null expense and reopened as a new-expense form.
  group('ExpenseDetailView navigation', () {
    testWidgets('Editar pushes the edit route with the expense as extra', (
      tester,
    ) async {
      String? pushedLocation;
      Object? pushedExtra;
      final router = GoRouter(
        initialLocation: '/expenses/${_syncedExpense.id}',
        routes: [
          GoRoute(
            path: '/expenses/:id',
            builder: (_, _) => ExpenseDetailView(expenseId: _syncedExpense.id),
          ),
          GoRoute(
            path: '/expenses/:id/edit',
            builder: (_, state) {
              pushedLocation = state.uri.path;
              pushedExtra = state.extra;
              return const Scaffold(body: Text('Edit route'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            categoryControllerProvider.overrideWithValue(
              const AsyncData<List<Category>>([]),
            ),
            ..._repoOverrides(_syncedExpense),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Editar'));
      await tester.pumpAndSettle();

      expect(
        pushedLocation,
        AppRoute.expenseEdit(_syncedExpense.id.toString()),
      );
      expect(pushedExtra, isA<Expense>());
      final extra = pushedExtra;
      if (extra is Expense) {
        expect(extra.id, _syncedExpense.id);
      }
      expect(find.text('Edit route'), findsOneWidget);
    });
  });
}
