import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_summary_card.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/test_helpers.dart';

Future<void> _pumpCard(
  WidgetTester tester, {
  required Project project,
  required ProjectProgress progress,
  bool progressUnavailable = false,
}) {
  return tester.pumpWidget(
    wrapTest(
      child: ProjectSummaryCard(
        project: project,
        progress: progress,
        progressUnavailable: progressUnavailable,
      ),
    ),
  );
}

void main() {
  group('ProjectSummaryCard milestone chips', () {
    testWidgets('active card shows the current milestone', (tester) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 250, progressPct: 25, milestone: 25),
      );

      expect(find.text('Hito 25%'), findsOneWidget);
    });

    testWidgets('Meta alcanzada is hidden once the goal is completed', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(
          status: ProjectStatus.completed,
          targetAmount: 1000,
        ),
        progress: makeProgress(
          total: 1000,
          progressPct: 100,
          milestone: 100,
          isCompleted: true,
        ),
      );

      expect(find.text('Meta alcanzada'), findsNothing);
      expect(find.text('Completada'), findsOneWidget);
    });

    testWidgets('Meta alcanzada shows while the goal is still active', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(
          total: 1000,
          progressPct: 100,
          milestone: 100,
          isCompleted: true,
        ),
      );

      expect(find.text('Meta alcanzada'), findsOneWidget);
      expect(find.text('Activa'), findsOneWidget);
    });

    testWidgets('a completed goal keeps a lower milestone chip', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(
          status: ProjectStatus.completed,
          targetAmount: 1000,
        ),
        progress: makeProgress(total: 500, progressPct: 50, milestone: 50),
      );

      expect(find.text('Hito 50%'), findsOneWidget);
    });

    testWidgets('no milestone chip when progress is unavailable', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 500, progressPct: 50, milestone: 50),
        progressUnavailable: true,
      );

      expect(find.text('Hito 50%'), findsNothing);
    });
  });

  group('ProjectSummaryCard monthly movement', () {
    testWidgets(
      'warns Sin aportes este mes for an active goal with no movement',
      (tester) async {
        await _pumpCard(
          tester,
          project: makeProject(targetAmount: 1000),
          progress: makeProgress(total: 500, progressPct: 50),
        );

        expect(find.text('Sin aportes este mes'), findsOneWidget);
      },
    );

    testWidgets('hides the warning when there was movement this month', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(
          total: 500,
          progressPct: 50,
          hasMovementThisMonth: true,
        ),
      );

      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets('hides the warning for a goal created this month', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(
          total: 500,
          progressPct: 50,
          createdThisMonth: true,
        ),
      );

      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets('hides the warning for non-active goals', (tester) async {
      await _pumpCard(
        tester,
        project: makeProject(
          status: ProjectStatus.completed,
          targetAmount: 1000,
        ),
        progress: makeProgress(total: 500, progressPct: 50),
      );

      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets('hides the warning when progress is unavailable', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 500, progressPct: 50),
        progressUnavailable: true,
      );

      expect(find.text('Sin aportes este mes'), findsNothing);
    });
  });

  group('ProjectSummaryCard deadline hint', () {
    testWidgets('shows the missing monthly amount when behind pace', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000, deadline: DateTime(2027)),
        progress: makeProgress(
          total: 500,
          progressPct: 50,
          monthlyAvgRate: 25,
          monthlyNeededForDeadline: 80,
        ),
      );

      expect(
        find.text('Para llegar en tu fecha límite faltan '),
        findsOneWidget,
      );
      expect(find.textContaining('por mes'), findsOneWidget);
      expect(
        find.text('Vas en camino para llegar a tu fecha límite'),
        findsNothing,
      );
    });

    testWidgets('shows on track when the pace reaches the deadline', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000, deadline: DateTime(2027)),
        progress: makeProgress(
          total: 500,
          progressPct: 50,
          monthlyAvgRate: 100,
          monthlyNeededForDeadline: 80,
        ),
      );

      expect(
        find.text('Vas en camino para llegar a tu fecha límite'),
        findsOneWidget,
      );
      expect(find.textContaining('faltan'), findsNothing);
    });

    testWidgets('no hint without a monthly need (no deadline or target met)', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 500, progressPct: 50),
      );

      expect(find.textContaining('fecha límite'), findsNothing);
    });
  });
}
