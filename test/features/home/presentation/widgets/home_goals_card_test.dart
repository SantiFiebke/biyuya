import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/features/home/presentation/widgets/home_goals_card.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/provider/incomes_by_month_provider.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/contribution_controller.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

class _FakeContributionController extends ContributionController {
  @override
  AsyncValue<List<ProjectContribution>> build({required int projectId}) =>
      const AsyncData([]);

  @override
  Future<bool> createContribution({
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async => true;
}

ProjectOverview _overview(
  int id,
  String name, {
  ProjectStatus status = ProjectStatus.active,
  double total = 100,
  double? pct = 40,
}) => ProjectOverview(
  project: makeProject(id: id, name: name, status: status),
  progress: makeProgress(total: total, progressPct: pct),
);

List<Override> _overrides(
  List<ProjectOverview> overviews,
  FakeNavigator navigator,
) {
  final now = DateTime.now();
  return [
    projectsOverviewProvider.overrideWithValue(
      AsyncData<List<ProjectOverview>>(overviews),
    ),
    navigatorProvider.overrideWithValue(navigator),
    contributionControllerProvider(
      projectId: 1,
    ).overrideWith(_FakeContributionController.new),
    incomesByMonthProvider(
      year: now.year,
      month: now.month,
    ).overrideWithValue(const AsyncData<List<Income>>([])),
  ];
}

Future<FakeNavigator> _pump(
  WidgetTester tester,
  List<ProjectOverview> overviews,
) async {
  final navigator = FakeNavigator();
  await tester.pumpWidget(
    wrapTest(
      child: const HomeGoalsCard(),
      overrides: _overrides(overviews, navigator),
    ),
  );
  await tester.pumpAndSettle();
  return navigator;
}

void main() {
  group('HomeGoalsCard', () {
    testWidgets('hidden when there are no goals at all', (tester) async {
      await _pump(tester, const []);

      expect(find.text('Mis metas'), findsNothing);
      expect(find.text('Ver todas'), findsNothing);
    });

    testWidgets('hidden when there are no active goals', (tester) async {
      await _pump(tester, [
        _overview(1, 'Vieja', status: ProjectStatus.archived),
        _overview(2, 'Terminada', status: ProjectStatus.completed),
      ]);

      expect(find.text('Mis metas'), findsNothing);
    });

    testWidgets('hidden while the provider has no data yet', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const HomeGoalsCard(),
          overrides: [
            projectsOverviewProvider.overrideWithValue(
              const AsyncLoading<List<ProjectOverview>>(),
            ),
          ],
        ),
      );
      await tester.pump();

      expect(find.text('Mis metas'), findsNothing);
    });

    testWidgets('shows at most three goals plus the hidden count', (
      tester,
    ) async {
      await _pump(tester, [
        _overview(1, 'Meta 1'),
        _overview(2, 'Meta 2'),
        _overview(3, 'Meta 3'),
        _overview(4, 'Meta 4'),
        _overview(5, 'Meta 5'),
      ]);

      expect(find.text('Mis metas'), findsOneWidget);
      expect(find.text('Meta 1'), findsOneWidget);
      expect(find.text('Meta 2'), findsOneWidget);
      expect(find.text('Meta 3'), findsOneWidget);
      expect(find.text('Meta 4'), findsNothing);
      expect(find.text('Meta 5'), findsNothing);
      expect(find.text('+2 metas más'), findsOneWidget);
    });

    testWidgets('a goal without target renders the Libre label', (
      tester,
    ) async {
      await _pump(tester, [
        _overview(1, 'Fondo', total: 250, pct: null),
        _overview(2, 'Con meta'),
      ]);

      expect(find.text('Libre'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is AmountText && widget.amount == 250,
        ),
        findsOneWidget,
      );
    });

    testWidgets('"Ver todas" goes to the projects list', (tester) async {
      final navigator = await _pump(tester, [_overview(1, 'Meta 1')]);

      await tester.tap(find.text('Ver todas'));
      await tester.pump();

      expect(navigator.went, ['/projects']);
    });

    testWidgets('tapping a row pushes the goal detail', (tester) async {
      final navigator = await _pump(tester, [_overview(1, 'Meta 1')]);

      await tester.tap(find.text('Meta 1'));
      await tester.pump();

      expect(navigator.pushed, ['/projects/1']);
    });

    testWidgets('the quick aportar button opens the entry sheet', (
      tester,
    ) async {
      await _pump(tester, [_overview(1, 'Meta 1')]);

      await tester.tap(find.byTooltip('Aportar a Meta 1'));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo movimiento'), findsOneWidget);
    });
  });
}
