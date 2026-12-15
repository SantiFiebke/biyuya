import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/goal_progress_bar.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/test_helpers.dart';

Future<void> _pumpCard(
  WidgetTester tester, {
  required Project project,
  required ProjectProgress progress,
  ProjectCardVariant variant = ProjectCardVariant.active,
  bool progressUnavailable = false,
}) {
  return tester.pumpWidget(
    wrapTest(
      child: ProjectCard(
        project: project,
        progress: progress,
        onTap: () {},
        variant: variant,
        progressUnavailable: progressUnavailable,
      ),
    ),
  );
}

void main() {
  group('ProjectCard progress bar', () {
    testWidgets('fondo libre (no target, no pct) renders no bar', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(),
        progress: makeProgress(total: 350),
      );

      expect(find.text('Fondo libre'), findsOneWidget);
      expect(find.byType(GoalProgressBar), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('a numeric pct renders the determinate bar', (tester) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 400, progressPct: 40),
      );

      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.4);
    });

    testWidgets('unavailable progress renders no bar', (tester) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 400, progressPct: 40),
        progressUnavailable: true,
      );

      expect(find.byType(LinearProgressIndicator), findsNothing);
    });
  });

  group('ProjectCard milestones and monthly movement', () {
    testWidgets('active card shows the reached milestone chip', (tester) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(
          total: 500,
          progressPct: 50,
          milestone: 50,
          hasMovementThisMonth: true,
        ),
      );

      expect(find.text('Hito 50%'), findsOneWidget);
      expect(find.text('Meta alcanzada'), findsNothing);
    });

    testWidgets('milestone chip is hidden when progress is unavailable', (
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

    testWidgets('milestone chip is only shown on active cards', (tester) async {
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
        variant: ProjectCardVariant.completed,
      );

      expect(find.text('Meta alcanzada'), findsNothing);
      expect(find.text('Completada'), findsOneWidget);
    });

    testWidgets('warns Sin aportes este mes for an old goal with no movement', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 500, progressPct: 50),
      );

      expect(find.text('Sin aportes este mes'), findsOneWidget);
    });

    testWidgets('does not warn when the goal moved this month', (tester) async {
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

    testWidgets('does not warn when the goal was created this month', (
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

    testWidgets('does not warn when progress is unavailable', (tester) async {
      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 0, progressPct: 50),
        progressUnavailable: true,
      );

      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets('card semantics include the milestone and the month warning', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      await _pumpCard(
        tester,
        project: makeProject(targetAmount: 1000),
        progress: makeProgress(total: 500, progressPct: 50, milestone: 50),
      );

      expect(
        find.bySemanticsLabel(RegExp('Hito alcanzado 50%')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Sin aportes este mes')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
