import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/presentation/views/project_detail_view.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_tile.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_summary_card.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

class _FakeProjectById extends ProjectById {
  _FakeProjectById(this.project);

  final Project? project;

  @override
  Future<Project?> build({required int id}) async => project;
}

const _incomeColor = Color(0xFF00A86B);
const _expenseColor = Color(0xFFE53E3E);

ThemeData _theme() => ThemeData(
  extensions: const [AppColors(income: _incomeColor, expense: _expenseColor)],
);

List<Override> _overrides({
  Project? project,
  List<ProjectContribution>? entries,
}) => [
  projectByIdProvider(id: 1).overrideWith(() => _FakeProjectById(project)),
  projectContributionsProvider(projectId: 1).overrideWithValue(
    AsyncData<List<ProjectContribution>>(entries ?? const []),
  ),
];

Future<void> _pump(
  WidgetTester tester, {
  Project? project,
  List<ProjectContribution>? entries,
}) async {
  await tester.pumpWidget(
    wrapTest(
      child: const ProjectDetailView(projectId: 1),
      theme: _theme(),
      overrides: _overrides(project: project, entries: entries),
    ),
  );
  await tester.pumpAndSettle();
}

/// Today's date so `computeProjectProgress` stays deterministic.
DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void main() {
  group('ProjectDetailView summary', () {
    testWidgets('shows total, target, percentage and metrics', (tester) async {
      await _pump(
        tester,
        project: makeProject(targetAmount: 1000),
        entries: [makeContribution(amount: 400, date: _today())],
      );

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Vacaciones'),
        ),
        findsOneWidget,
      );
      expect(find.text('Activa'), findsOneWidget);
      expect(find.text('Aportado'), findsOneWidget);

      final total = tester.widget<AmountText>(
        find.descendant(
          of: find.byType(ProjectSummaryCard),
          matching: find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == 400,
          ),
        ),
      );
      expect(total.color, _incomeColor);

      expect(find.text('40%'), findsOneWidget);
      expect(find.text(r'de $1.000,00'), findsOneWidget);
      expect(find.text('Objetivo'), findsOneWidget);
      expect(find.text(r'$1.000,00'), findsOneWidget);
      expect(find.text('Ritmo mensual'), findsOneWidget);
      expect(find.text('ETA'), findsOneWidget);
      expect(find.text('Fecha límite'), findsOneWidget);
      expect(find.text('Sin fecha'), findsOneWidget);
    });

    testWidgets('shows ritmo and ETA once there is a contribution', (
      tester,
    ) async {
      final now = DateTime.now();
      await _pump(
        tester,
        project: makeProject(targetAmount: 5000),
        entries: [
          makeContribution(
            amount: 400,
            date: DateTime(now.year, now.month - 2, now.day),
          ),
        ],
      );

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text && (widget.data?.endsWith('/mes') ?? false),
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text && (widget.data?.startsWith('≈ ') ?? false),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a goal without target is a fondo libre', (tester) async {
      await _pump(tester, project: makeProject());

      expect(find.text('Aportado'), findsOneWidget);
      expect(find.text('Objetivo'), findsOneWidget);
      expect(find.text('Sin objetivo'), findsOneWidget);
      expect(find.text('Sin ritmo'), findsNWidgets(2));
      expect(find.text('Sin fecha'), findsOneWidget);
      // Sin target no hay sección de avance ni porcentaje.
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('negative total is signed, red and flagged by a banner', (
      tester,
    ) async {
      await _pump(
        tester,
        project: makeProject(),
        entries: [makeContribution(amount: -150, date: _today())],
      );

      final total = tester.widget<AmountText>(
        find.descendant(
          of: find.byType(ProjectSummaryCard),
          matching: find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == -150,
          ),
        ),
      );
      expect(total.showSign, isTrue);
      // Summary usa colorScheme.error para el total negativo.
      expect(
        total.color,
        Theme.of(
          tester.element(find.byType(ProjectSummaryCard)),
        ).colorScheme.error,
      );

      expect(
        find.text('Saldo negativo: los retiros superan los aportes'),
        findsOneWidget,
      );
    });

    testWidgets('a positive total has no negative banner', (tester) async {
      await _pump(
        tester,
        project: makeProject(),
        entries: [makeContribution(amount: 100, date: _today())],
      );

      expect(
        find.text('Saldo negativo: los retiros superan los aportes'),
        findsNothing,
      );
    });
  });

  group('ProjectDetailView historial', () {
    testWidgets('renders one tile per entry with sign and color', (
      tester,
    ) async {
      await _pump(
        tester,
        project: makeProject(),
        entries: [
          makeContribution(
            amount: 400,
            description: 'Aguinaldo',
            date: _today(),
          ),
          makeContribution(
            id: 2,
            amount: -50,
            description: 'Extracción',
            date: _today(),
            incomeId: 9,
          ),
        ],
      );

      expect(find.byType(ProjectEntryTile), findsNWidgets(2));
      expect(find.text('Aguinaldo'), findsOneWidget);
      expect(find.text('Extracción'), findsOneWidget);
      // Vinculado a un ingreso → subtitle marcado.
      expect(find.text('Hoy · de un ingreso'), findsOneWidget);
      expect(find.text('Hoy'), findsOneWidget);

      final aporte = tester.widget<AmountText>(
        find.byWidgetPredicate(
          (widget) => widget is AmountText && widget.amount == 400,
        ),
      );
      expect(aporte.showSign, isTrue);
      expect(aporte.color, _incomeColor);

      final retiro = tester.widget<AmountText>(
        find.byWidgetPredicate(
          (widget) => widget is AmountText && widget.amount == -50,
        ),
      );
      expect(retiro.showSign, isTrue);
      expect(retiro.color, _expenseColor);
    });

    testWidgets('shows the empty history state with a quick add action', (
      tester,
    ) async {
      await _pump(tester, project: makeProject());

      expect(find.text('Todavía no hay aportes'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Aportar'), findsOneWidget);
      expect(find.byType(ProjectEntryTile), findsNothing);
      expect(find.text('0 movimientos'), findsOneWidget);
    });
  });

  group('ProjectDetailView menu', () {
    testWidgets('active goal offers edit, complete and archive', (
      tester,
    ) async {
      await _pump(tester, project: makeProject());

      await tester.tap(find.byTooltip('Opciones de la meta'));
      await tester.pumpAndSettle();

      expect(find.text('Editar meta'), findsOneWidget);
      expect(find.text('Marcar como completada'), findsOneWidget);
      expect(find.text('Archivar'), findsOneWidget);
      expect(find.text('Reactivar'), findsNothing);
    });

    testWidgets('archived goal offers reactivate instead', (tester) async {
      await _pump(tester, project: makeProject(status: ProjectStatus.archived));

      await tester.tap(find.byTooltip('Opciones de la meta'));
      await tester.pumpAndSettle();

      expect(find.text('Editar meta'), findsOneWidget);
      expect(find.text('Reactivar'), findsOneWidget);
      expect(find.text('Marcar como completada'), findsNothing);
      expect(find.text('Archivar'), findsNothing);
    });

    testWidgets('completed goal hides the complete action', (tester) async {
      await _pump(
        tester,
        project: makeProject(status: ProjectStatus.completed),
      );

      await tester.tap(find.byTooltip('Opciones de la meta'));
      await tester.pumpAndSettle();

      expect(find.text('Editar meta'), findsOneWidget);
      expect(find.text('Marcar como completada'), findsNothing);
      expect(find.text('Archivar'), findsOneWidget);
    });
  });

  group('ProjectDetailView aporte CTA', () {
    testWidgets('enabled for an active goal', (tester) async {
      await _pump(tester, project: makeProject());

      final cta = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(cta.onPressed, isNotNull);
    });

    testWidgets('disabled with a helper for a completed goal', (tester) async {
      await _pump(
        tester,
        project: makeProject(status: ProjectStatus.completed),
      );

      final cta = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(cta.onPressed, isNull);
      expect(find.text('Meta completada'), findsOneWidget);
    });

    testWidgets('disabled with a helper for an archived goal', (tester) async {
      await _pump(tester, project: makeProject(status: ProjectStatus.archived));

      final cta = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(cta.onPressed, isNull);
      expect(find.text('Meta archivada'), findsOneWidget);
    });
  });

  group('ProjectDetailView contributions error', () {
    testWidgets('shows the movements error with a working retry', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const ProjectDetailView(projectId: 1),
          theme: _theme(),
          overrides: [
            projectByIdProvider(
              id: 1,
            ).overrideWith(() => _FakeProjectById(makeProject())),
            projectContributionsProvider(projectId: 1).overrideWithValue(
              AsyncError<List<ProjectContribution>>(
                StateError('contributions down'),
                StackTrace.empty,
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No se pudieron cargar los movimientos'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Reintentar'), findsOneWidget);
      // La vista de "Meta no encontrada" ya no se usa para un fallo de red.
      expect(find.text('Meta no encontrada'), findsNothing);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('ProjectDetailView not found', () {
    testWidgets('a missing goal shows the not-found state', (tester) async {
      await _pump(tester);

      expect(find.text('Meta no encontrada'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Volver'), findsOneWidget);
    });
  });
}
