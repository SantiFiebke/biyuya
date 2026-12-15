import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_progress_comparison.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/test_helpers.dart';

ProjectOverview _overview(
  Project project, {
  double total = 0,
  double? pct,
  bool progressUnavailable = false,
}) => ProjectOverview(
  project: project,
  progress: makeProgress(total: total, progressPct: pct),
  progressUnavailable: progressUnavailable,
);

Future<void> _pump(WidgetTester tester, List<ProjectOverview> overviews) =>
    tester.pumpWidget(
      wrapTest(child: ProjectProgressComparison(overviews: overviews)),
    );

void main() {
  group('ProjectProgressComparison', () {
    testWidgets('fondo libre row shows the total instead of a bar', (
      tester,
    ) async {
      await _pump(tester, [_overview(makeProject(), total: 350)]);

      expect(find.text('Libre'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is AmountText && widget.amount == 350,
        ),
        findsOneWidget,
      );
    });

    testWidgets('unavailable row shows an em dash and no bar', (tester) async {
      await _pump(tester, [
        _overview(
          makeProject(targetAmount: 1000),
          total: 400,
          pct: 40,
          progressUnavailable: true,
        ),
      ]);

      // '—' for the percentage label and for the row body.
      expect(find.text('—'), findsNWidgets(2));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('40%'), findsNothing);
    });

    testWidgets('a numeric pct keeps the determinate bar', (tester) async {
      await _pump(tester, [
        _overview(makeProject(targetAmount: 1000), total: 400, pct: 40),
      ]);

      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.4);
      expect(find.text('40%'), findsOneWidget);
    });
  });
}
