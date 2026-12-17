import 'dart:async';

import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/provider/incomes_by_month_provider.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/contribution_controller.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_sheet.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

/// Records contribution writes instead of touching the repository/outbox.
class _FakeContributionController extends ContributionController {
  final List<ProjectContribution> created = [];
  final List<int> updatedIds = [];
  final List<ProjectContribution> updated = [];
  final List<int> deletedIds = [];

  /// When set, `createContribution` stays in flight until it completes.
  Completer<void>? createGate;

  @override
  AsyncValue<List<ProjectContribution>> build({required int projectId}) =>
      const AsyncData([]);

  @override
  Future<bool> createContribution({
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async {
    created.add(
      makeContribution(
        id: 50,
        amount: amount,
        date: date,
        description: description,
        incomeId: incomeId,
        projectId: projectId,
      ),
    );
    final gate = createGate;
    if (gate != null) {
      await gate.future;
    }
    return true;
  }

  @override
  Future<bool> updateContribution({
    required int id,
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async {
    updatedIds.add(id);
    updated.add(
      makeContribution(
        id: id,
        amount: amount,
        date: date,
        description: description,
        incomeId: incomeId,
      ),
    );
    return true;
  }

  @override
  Future<bool> deleteContribution({required int id}) async {
    deletedIds.add(id);
    return true;
  }
}

final Project _activeGoal = makeProject(targetAmount: 1000);

final _activeOverview = ProjectOverview(
  project: _activeGoal,
  progress: makeProgress(total: 400, progressPct: 40),
);

late _FakeContributionController _controller;

List<Override> _overrides({
  int projectId = 1,
  List<ProjectOverview> overviews = const [],
}) {
  final now = DateTime.now();
  return [
    contributionControllerProvider(projectId: projectId)
        .overrideWith(() => _controller),
    projectsOverviewProvider.overrideWithValue(
      AsyncData<List<ProjectOverview>>(overviews),
    ),
    incomesByMonthProvider(
      year: now.year,
      month: now.month,
    ).overrideWithValue(const AsyncData<List<Income>>([])),
  ];
}

Future<void> _openSheet(
  WidgetTester tester, {
  int? projectId,
  String? projectName,
  int? incomeId,
  double? incomeAmount,
  ProjectContribution? entry,
  List<ProjectOverview> overviews = const [],
}) async {
  _controller = _FakeContributionController();
  await tester.pumpWidget(
    wrapTest(
      child: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () {
            unawaited(
              ProjectEntrySheet.show(
                context,
                projectId: projectId,
                projectName: projectName,
                incomeId: incomeId,
                incomeAmount: incomeAmount,
                entry: entry,
              ).catchError((Object e) => debugPrint('sheet error: $e')),
            );
          },
          child: const Text('OPEN'),
        ),
      ),
      overrides: _overrides(
        projectId: projectId ?? entry?.projectId ?? 1,
        overviews: overviews,
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.text('OPEN'));
  await tester.pumpAndSettle();
}

Finder get _amountField => find.byType(TextFormField).first;

Future<void> _tapCta(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  group('ProjectEntrySheet create', () {
    testWidgets('contribution is persisted with a positive amount', (
      tester,
    ) async {
      await _openSheet(
        tester,
        projectId: 1,
        projectName: 'Vacaciones',
        overviews: [_activeOverview],
      );

      expect(find.text('Nuevo movimiento'), findsOneWidget);
      expect(find.text('Vacaciones'), findsOneWidget);
      expect(find.text('Confirmar aporte'), findsOneWidget);

      await tester.enterText(_amountField, '150');
      await _tapCta(tester, 'Confirmar aporte');

      expect(_controller.created, hasLength(1));
      expect(_controller.created.single.amount, 150);
      expect(find.text('Movimiento agregado'), findsOneWidget);
      expect(find.text('Nuevo movimiento'), findsNothing);
    });

    testWidgets('a withdrawal is persisted as a negative amount', (
      tester,
    ) async {
      await _openSheet(
        tester,
        projectId: 1,
        projectName: 'Vacaciones',
        overviews: [_activeOverview],
      );

      await tester.tap(find.text('Retiro'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmar retiro'), findsOneWidget);

      await tester.enterText(_amountField, '80');
      await _tapCta(tester, 'Confirmar retiro');

      expect(_controller.created, hasLength(1));
      expect(_controller.created.single.amount, -80);
    });

    testWidgets('an empty amount is rejected', (tester) async {
      await _openSheet(
        tester,
        projectId: 1,
        projectName: 'Vacaciones',
        overviews: [_activeOverview],
      );

      await _tapCta(tester, 'Confirmar aporte');

      expect(find.text('Ingresá un monto'), findsOneWidget);
      expect(_controller.created, isEmpty);
    });

    testWidgets('a rapid double tap creates only one contribution', (
      tester,
    ) async {
      await _openSheet(
        tester,
        projectId: 1,
        projectName: 'Vacaciones',
        overviews: [_activeOverview],
      );
      await tester.enterText(_amountField, '150');

      // Keep the first submit in flight so the second tap hits the guard.
      _controller.createGate = Completer<void>();
      await tester.ensureVisible(find.text('Confirmar aporte'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirmar aporte'));
      await tester.tap(find.text('Confirmar aporte'));

      expect(_controller.created, hasLength(1));

      _controller.createGate!.complete();
      await tester.pumpAndSettle();

      expect(_controller.created, hasLength(1));
      expect(find.text('Movimiento agregado'), findsOneWidget);
    });
  });

  group('ProjectEntrySheet edit', () {
    final entry = makeContribution(
      id: 5,
      amount: -50,
      description: 'Extracción',
      date: DateTime(2026, 9, 10),
    );

    // Regression: `_DateField` used `initialValue`, so picking a date never
    // replaced the initial 'Hoy'.
    testWidgets('picking another date updates the date field', (tester) async {
      await _openSheet(
        tester,
        projectId: 1,
        projectName: 'Vacaciones',
        overviews: [_activeOverview],
      );

      final dateField = find.widgetWithText(TextFormField, 'Fecha');
      expect(tester.widget<TextFormField>(dateField).controller?.text, 'Hoy');

      await tester.ensureVisible(dateField);
      await tester.pumpAndSettle();
      await tester.tap(dateField);
      await tester.pumpAndSettle();

      final picked = await pickPreviousDayInDatePicker(tester);

      expect(
        tester.widget<TextFormField>(dateField).controller?.text,
        formatHumanDate(picked),
      );
      expect(find.text('Hoy'), findsNothing);
    });

    testWidgets('prefills amount, direction and description', (tester) async {
      await _openSheet(tester, entry: entry, overviews: [_activeOverview]);

      expect(find.text('Editar movimiento'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_amountField).controller?.text,
        '50,00',
      );
      // Prefilled negative amount → direction Retiro.
      expect(find.text(r'Retirás $50,00'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Nota (opcional)'),
            )
            .controller
            ?.text,
        'Extracción',
      );
      expect(find.text('Guardar cambios'), findsOneWidget);
      expect(find.text('Eliminar este movimiento'), findsOneWidget);
    });

    testWidgets('saving an edit updates the entry', (tester) async {
      await _openSheet(tester, entry: entry, overviews: [_activeOverview]);

      await tester.enterText(_amountField, '75');
      await _tapCta(tester, 'Guardar cambios');

      expect(_controller.updatedIds, [5]);
      expect(_controller.updated.single.amount, -75);
      expect(find.text('Movimiento actualizado'), findsOneWidget);
    });

    testWidgets('deleting asks for confirmation and removes the entry', (
      tester,
    ) async {
      await _openSheet(tester, entry: entry, overviews: [_activeOverview]);

      await tester.ensureVisible(find.text('Eliminar este movimiento'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar este movimiento'));
      await tester.pumpAndSettle();

      expect(find.text('Eliminar movimiento'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Eliminar'));
      await tester.pumpAndSettle();

      expect(_controller.deletedIds, [5]);
      expect(find.text('Movimiento eliminado'), findsOneWidget);
      expect(find.text('Editar movimiento'), findsNothing);
    });

    testWidgets('cancelling the delete keeps the entry', (tester) async {
      await _openSheet(tester, entry: entry, overviews: [_activeOverview]);

      await tester.ensureVisible(find.text('Eliminar este movimiento'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar este movimiento'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();

      expect(_controller.deletedIds, isEmpty);
      expect(find.text('Editar movimiento'), findsOneWidget);
    });
  });

  group('ProjectEntrySheet from an income', () {
    testWidgets('amount is prefilled and a goal must be picked', (
      tester,
    ) async {
      await _openSheet(
        tester,
        incomeId: 7,
        incomeAmount: 2000,
        overviews: [_activeOverview],
      );

      expect(find.text('Vinculado a este ingreso'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_amountField).controller?.text,
        '2.000,00',
      );
      expect(find.text('Elegí una meta'), findsOneWidget);

      final projectPicker = find.byType(DropdownButton<int?>);
      await tester.ensureVisible(projectPicker);
      await tester.pumpAndSettle();
      await tester.tap(projectPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vacaciones').last);
      await tester.pumpAndSettle();

      await _tapCta(tester, 'Confirmar aporte');

      expect(_controller.created, hasLength(1));
      expect(_controller.created.single.amount, 2000);
      expect(_controller.created.single.incomeId, 7);
      expect(_controller.created.single.projectId, 1);
    });

    testWidgets('without active goals it offers to create one', (tester) async {
      await _openSheet(
        tester,
        incomeId: 7,
        incomeAmount: 2000,
        overviews: [
          ProjectOverview(
            project: makeProject(id: 2, status: ProjectStatus.archived),
            progress: makeProgress(),
          ),
        ],
      );

      expect(find.text('No tenés metas activas'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Crear meta'), findsOneWidget);
      expect(find.text('Elegí una meta'), findsNothing);
    });
  });

  group('ProjectEntrySheet with the real ContributionController (F2)', () {
    late MockProjectRepository repo;
    late FakePendingContributionStore store;

    setUp(() {
      repo = MockProjectRepository();
      store = FakePendingContributionStore();
      when(
        () => repo.getContributions(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer((_) async => const Success([]));
      // Offline: the flush fails, so the aporte has to stay in the outbox.
      when(
        () => repo.createContribution(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          userUuid: any(named: 'userUuid'),
          description: any(named: 'description'),
          incomeId: any(named: 'incomeId'),
          clientId: any(named: 'clientId'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('offline')));
    });

    testWidgets(
      'confirming reports success and keeps the pending in the outbox',
      (tester) async {
        final now = DateTime.now();
        await tester.pumpWidget(
          wrapTest(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  unawaited(
                    ProjectEntrySheet.show(
                      context,
                      projectId: 1,
                      projectName: 'Vacaciones',
                    ).catchError((Object e) => debugPrint('sheet error: $e')),
                  );
                },
                child: const Text('OPEN'),
              ),
            ),
            overrides: [
              projectRepositoryProvider.overrideWithValue(repo),
              pendingContributionStoreProvider.overrideWithValue(store),
              authSessionControllerProvider.overrideWith(
                FakeAuthSessionController.new,
              ),
              isOnlineProvider.overrideWith(
                (ref) => const Stream<bool>.empty(),
              ),
              incomesByMonthProvider(
                year: now.year,
                month: now.month,
              ).overrideWithValue(const AsyncData<List<Income>>([])),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('OPEN'));
        await tester.pumpAndSettle();

        await tester.enterText(_amountField, '150');
        await _tapCta(tester, 'Confirmar aporte');
        // Let the unawaited outbox flush / reload finish before asserting.
        await tester.pumpAndSettle();

        expect(find.text('No se pudo guardar el movimiento'), findsNothing);
        expect(find.text('Movimiento agregado'), findsOneWidget);
        expect(store.items, hasLength(1));
        expect(store.items.single.amount, 150);
        expect(store.items.single.projectId, 1);
      },
    );
  });
}
