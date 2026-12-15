import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/provider/incomes_by_month_provider.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/presentation/views/project_list_view.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/goal_progress_bar.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_card.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_progress_comparison.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_section_header.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_status_chip.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

List<Override> _overview(List<ProjectOverview> overviews) => [
  projectsOverviewProvider.overrideWithValue(
    AsyncData<List<ProjectOverview>>(overviews),
  ),
];

/// Real router: the list pushes `/projects/new` and `/projects/:id`.
Widget _wrap({required List<Override> overrides}) {
  return wrapTestRouted(
    child: const ProjectListView(),
    location: '/projects',
    overrides: overrides,
    extraRoutes: [
      GoRoute(
        path: '/projects/new',
        builder: (_, _) => const Scaffold(body: Text('NEW PROJECT')),
      ),
      GoRoute(
        path: '/projects/:id',
        builder: (_, _) => const Scaffold(body: Text('PROJECT DETAIL')),
      ),
    ],
  );
}

/// Default determinate pct (40) matches the usual goal-with-target card.
ProjectOverview _overviewOf(
  Project project, {
  double total = 0,
  double? pct = 40,
  bool progressUnavailable = false,
  int? milestone,
  bool hasMovementThisMonth = false,
  bool createdThisMonth = false,
}) => ProjectOverview(
  project: project,
  progress: makeProgress(
    total: total,
    progressPct: pct,
    milestone: milestone,
    hasMovementThisMonth: hasMovementThisMonth,
    createdThisMonth: createdThisMonth,
  ),
  progressUnavailable: progressUnavailable,
);

void main() {
  group('ProjectListView', () {
    testWidgets('shows app bar title and sort hint', (tester) async {
      await tester.pumpWidget(
        _wrap(overrides: _overview([_overviewOf(makeProject())])),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Metas')),
        findsOneWidget,
      );
      expect(find.text('Más cerca de la meta primero'), findsOneWidget);
    });

    testWidgets('shows empty state when there are no goals', (tester) async {
      await tester.pumpWidget(_wrap(overrides: _overview(const [])));
      await tester.pumpAndSettle();

      expect(find.text('Sin metas todavía'), findsOneWidget);
      expect(find.text('Creá una meta para empezar a ahorrar'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Crear meta'), findsOneWidget);
    });

    testWidgets('empty state CTA pushes the create form', (tester) async {
      await tester.pumpWidget(_wrap(overrides: _overview(const [])));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crear meta'));
      await tester.pumpAndSettle();

      expect(find.text('NEW PROJECT'), findsOneWidget);
    });

    testWidgets('shows error state with a working retry', (tester) async {
      await tester.pumpWidget(
        _wrap(
          overrides: [
            projectsOverviewProvider.overrideWithValue(
              AsyncError<List<ProjectOverview>>(
                StateError('boom'),
                StackTrace.empty,
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No se pudieron cargar tus metas'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Reintentar'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('groups goals into active and completed sections', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(makeProject()),
            _overviewOf(
              makeProject(
                id: 2,
                name: 'Notebook',
                status: ProjectStatus.completed,
              ),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Activas'), findsOneWidget);
      expect(find.text('Completadas'), findsOneWidget);
      expect(find.text('Vacaciones'), findsOneWidget);
      expect(find.text('Notebook'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byWidgetPredicate(
            (widget) => widget is ProjectCard && widget.project.id == 2,
          ),
          matching: find.text('Completada'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('archived section is collapsed until the toggle is tapped', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(makeProject()),
            _overviewOf(
              makeProject(id: 2, name: 'Vieja', status: ProjectStatus.archived),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final archivedHeader = find.widgetWithText(
        ProjectSectionHeader,
        'Archivadas (1)',
      );
      expect(find.text('Archivadas (1)'), findsOneWidget);
      expect(
        find.descendant(of: archivedHeader, matching: find.text('Ver')),
        findsOneWidget,
      );
      expect(find.text('Vieja'), findsNothing);

      await tester.tap(
        find.descendant(of: archivedHeader, matching: find.text('Ver')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vieja'), findsOneWidget);
      expect(
        find.descendant(of: archivedHeader, matching: find.text('Ocultar')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: archivedHeader, matching: find.text('Ver')),
        findsNothing,
      );

      await tester.tap(
        find.descendant(of: archivedHeader, matching: find.text('Ocultar')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vieja'), findsNothing);
      expect(
        find.descendant(of: archivedHeader, matching: find.text('Ver')),
        findsOneWidget,
      );
    });

    testWidgets('active card shows the fondo libre chip without a target', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(overrides: _overview([_overviewOf(makeProject(), pct: null)])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fondo libre'), findsOneWidget);
      expect(find.text('Completada'), findsNothing);
      // Sin pct no hay barra (antes era una indeterminada animada).
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('active card shows the ETA chip and the deadline chip', (
      tester,
    ) async {
      final eta = DateTime(2027, 1, 3);
      final deadline = DateTime(2027, 6, 2);
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            ProjectOverview(
              project: makeProject(targetAmount: 1000, deadline: deadline),
              progress: makeProgress(
                total: 400,
                progressPct: 40,
                monthlyAvgRate: 400,
                etaDate: eta,
                monthsLeft: 5,
              ),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('≈ enero 2027'), findsOneWidget);
      expect(find.text('Hasta 2 de junio'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('Vencida'), findsNothing);
    });

    testWidgets('unavailable progress shows em dashes, no bar and no amounts', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(
              makeProject(targetAmount: 1000),
              total: 400,
              progressUnavailable: true,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      // '—' for the aportado total and for the percentage.
      expect(find.text('—'), findsNWidgets(2));
      expect(find.byType(GoalProgressBar), findsNothing);
      expect(find.text('40%'), findsNothing);
      expect(find.textContaining('400'), findsNothing);
    });

    testWidgets('past deadline renders the Vencida chip in the error tone', (
      tester,
    ) async {
      final pastDeadline = DateTime(2020, 1, 5);
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(
              makeProject(targetAmount: 1000, deadline: pastDeadline),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final chip = tester.widget<ProjectStatusChip>(
        find.widgetWithText(ProjectStatusChip, 'Vencida'),
      );
      expect(chip.tone, ProjectStatusChipTone.error);
    });

    testWidgets('tapping a card opens the project detail', (tester) async {
      await tester.pumpWidget(
        _wrap(overrides: _overview([_overviewOf(makeProject())])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vacaciones'));
      await tester.pumpAndSettle();

      expect(find.text('PROJECT DETAIL'), findsOneWidget);
    });

    testWidgets('quick aportar opens the contribution sheet', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _wrap(
          overrides: [
            ..._overview([_overviewOf(makeProject())]),
            // The sheet mounts its income link field, which reads this family.
            incomesByMonthProvider(
              year: now.year,
              month: now.month,
            ).overrideWithValue(const AsyncData<List<Income>>([])),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Registrar aporte'));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Nuevo movimiento')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Vacaciones')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Confirmar aporte')),
        findsOneWidget,
      );
      expect(find.text('PROJECT DETAIL'), findsNothing);
    });

    testWidgets('comparison section is collapsed until Ver is tapped', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(makeProject(), pct: 60, total: 600),
            _overviewOf(makeProject(id: 2, name: 'Notebook'), pct: 30),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Comparar avance'), findsOneWidget);
      expect(find.byType(ProjectProgressComparison), findsNothing);

      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();

      expect(find.byType(ProjectProgressComparison), findsOneWidget);
      expect(find.text('Ocultar'), findsOneWidget);
      expect(find.text('60%'), findsNWidgets(2));
      expect(find.text('30%'), findsNWidgets(2));

      await tester.tap(find.text('Ocultar'));
      await tester.pumpAndSettle();

      expect(find.byType(ProjectProgressComparison), findsNothing);
    });

    testWidgets('comparison is hidden when there are no active goals', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(
              makeProject(status: ProjectStatus.completed),
              pct: 100,
              total: 100,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Comparar avance'), findsNothing);
      expect(find.byType(ProjectProgressComparison), findsNothing);
    });

    testWidgets('active cards show the milestone and warn about no movement', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(makeProject(targetAmount: 1000), milestone: 50),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hito 50%'), findsOneWidget);
      expect(find.text('Sin aportes este mes'), findsOneWidget);
    });

    testWidgets('active cards hide the warning after a movement this month', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          overrides: _overview([
            _overviewOf(
              makeProject(targetAmount: 1000),
              milestone: 50,
              hasMovementThisMonth: true,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hito 50%'), findsOneWidget);
      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets('FAB pushes the create form', (tester) async {
      await tester.pumpWidget(
        _wrap(overrides: _overview([_overviewOf(makeProject())])),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.text('Nueva meta'), findsOneWidget);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('NEW PROJECT'), findsOneWidget);
    });
  });
}
