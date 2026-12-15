import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/incomes/presentation/views/income_detail_view.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

/// Lightweight fake: only [getIncomeById] is stubbed per test.
class _FakeIncomeRepository implements IncomeRepositoryBase {
  Future<Result<Income?, IncomeFailure>> Function(int id) getIncomeByIdFn =
      (id) async =>
          const Error<Income?, IncomeFailure>(IncomeFailure('not implemented'));

  @override
  Future<Result<Income?, IncomeFailure>> getIncomeById({required int id}) =>
      getIncomeByIdFn(id);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomes({
    required int householdId,
  }) async => const Success(<Income>[]);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async => const Success(<Income>[]);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<Income, IncomeFailure>> createIncome({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<Income, IncomeFailure>> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<void, IncomeFailure>> deleteIncome({required int id}) async =>
      const Success(null);
}

final _syncedIncome = Income(
  id: 1,
  amount: 2000,
  date: DateTime(2025, 7, 10),
  description: 'Sueldo julio',
  householdId: 1,
  categoryId: 2,
  createdAt: DateTime(2025, 7, 10),
);

final _pendingIncome = Income(
  id: 2,
  amount: 500,
  date: DateTime(2025, 7, 12),
  description: 'Freelance',
  householdId: 1,
  categoryId: 2,
  clientId: 'client-2',
  syncStatus: IncomeSyncStatus.pending,
  createdAt: DateTime(2025, 7, 12),
);

final _categories = [
  Category(
    id: 2,
    name: 'Sueldo',
    householdId: 1,
    createdAt: DateTime(2025),
    kind: CategoryKind.income,
  ),
];

List<Override> _repoOverrides(Income? fixture) => [
  incomeRepositoryProvider.overrideWithValue(
    _FakeIncomeRepository()
      ..getIncomeByIdFn = (id) async =>
          Success<Income?, IncomeFailure>(fixture),
  ),
];

void main() {
  group('IncomeDetailView', () {
    testWidgets('renders amount, description, category, date and fallback -', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _syncedIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_syncedIncome),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Detalle del ingreso'), findsOneWidget);
      expect(find.text('Sueldo julio'), findsOneWidget);
      expect(find.text('Sueldo'), findsOneWidget);
      expect(find.text('Descripción'), findsOneWidget);
      expect(find.text('Categoría'), findsOneWidget);
      expect(find.text('Fecha'), findsOneWidget);
      expect(find.text('Registrado por'), findsOneWidget);
      // No userName on the fixture → fallback placeholder.
      expect(find.text('-'), findsOneWidget);
    });

    testWidgets('shows the registered-by name when available', (tester) async {
      final income = Income(
        id: 1,
        amount: 2000,
        date: DateTime(2025, 7, 10),
        description: 'Sueldo julio',
        householdId: 1,
        categoryId: 2,
        userName: 'Ana',
        createdAt: DateTime(2025, 7, 10),
      );

      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: income.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(income),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('-'), findsNothing);
    });

    testWidgets('shows edit and delete actions for a synced income', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _syncedIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_syncedIncome),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Editar'), findsOneWidget);
      expect(find.byTooltip('Eliminar'), findsOneWidget);
    });

    testWidgets('hides edit but keeps delete for a pending income', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _pendingIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_pendingIncome),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Editar'), findsNothing);
      expect(find.byTooltip('Eliminar'), findsOneWidget);
    });

    testWidgets('delete action opens the confirmation dialog', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _syncedIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_syncedIncome),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Eliminar'));
      await tester.pumpAndSettle();

      expect(find.text('Eliminar ingreso'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Eliminar'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Cancelar'), findsOneWidget);
    });

    testWidgets('shows not-found state for a missing income', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const IncomeDetailView(incomeId: 999),
          overrides: _repoOverrides(null),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ingreso no encontrado'), findsOneWidget);
    });

    testWidgets(
      'load failure shows ErrorView with retry that invalidates without throwing',
      (tester) async {
        var calls = 0;
        final repository = _FakeIncomeRepository()
          ..getIncomeByIdFn = (id) async {
            calls++;
            return const Error<Income?, IncomeFailure>(
              IncomeFailure('offline'),
            );
          };

        await tester.pumpWidget(
          wrapTest(
            child: const IncomeDetailView(incomeId: 1),
            overrides: [incomeRepositoryProvider.overrideWithValue(repository)],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorView), findsOneWidget);
        expect(find.text('No se pudo cargar el ingreso'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);

        final callsBeforeRetry = calls;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(calls, greaterThan(callsBeforeRetry));
        // Still failing: the retry re-renders the error state, not a blank page.
        expect(find.byType(ErrorView), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
      },
    );
  });

  group('IncomeDetailView - asignar a meta', () {
    Override goalsOverride() => projectsOverviewProvider.overrideWithValue(
      AsyncData<List<ProjectOverview>>([
        ProjectOverview(
          project: makeProject(targetAmount: 1000),
          progress: makeProgress(total: 400),
        ),
      ]),
    );

    testWidgets('offers the CTA for a synced income', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _syncedIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_syncedIncome),
            goalsOverride(),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Asignar a meta'), findsOneWidget);
      expect(
        find.text('Vinculá este ingreso a una meta de ahorro'),
        findsOneWidget,
      );
    });

    testWidgets('hides the CTA for a pending income', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _pendingIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_pendingIncome),
            goalsOverride(),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Asignar a meta'), findsNothing);
    });

    testWidgets('tapping the CTA opens the sheet with the income fixed', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: IncomeDetailView(incomeId: _syncedIncome.id),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_categories),
            ),
            ..._repoOverrides(_syncedIncome),
            goalsOverride(),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Asignar a meta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Asignar a meta'));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo movimiento'), findsOneWidget);
      expect(find.text('Vinculado a este ingreso'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller
            ?.text,
        '2.000,00',
      );
    });
  });
}
