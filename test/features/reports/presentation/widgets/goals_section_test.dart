import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:biyuya/src/features/reports/presentation/widgets/goals_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/test_helpers.dart';

GoalsMonthlyReport _report({
  double totalThisMonth = 0,
  List<GoalMonthRow> rows = const [],
  bool isCurrentMonth = true,
  bool hasMovementThisMonth = false,
}) {
  return GoalsMonthlyReport(
    year: 2026,
    month: 12,
    totalThisMonth: totalThisMonth,
    rows: rows,
    isCurrentMonth: isCurrentMonth,
    hasMovementThisMonth: hasMovementThisMonth,
  );
}

GoalMonthRow _row({
  int id = 1,
  String name = 'Vacaciones',
  double? targetAmount = 1000,
  double total = 0,
  double? pct,
  double amountThisMonth = 0,
}) {
  return GoalMonthRow(
    project: makeProject(id: id, name: name, targetAmount: targetAmount),
    progress: makeProgress(total: total, progressPct: pct),
    amountThisMonth: amountThisMonth,
  );
}

/// Fixed month controller so the wrapper test does not touch Supabase or the
/// real monthly report provider.
class _FixedReportController extends ReportController {
  @override
  AsyncValue<ReportState> build() =>
      const AsyncData(ReportState(year: 2026, month: 12));
}

class _LoadingReportController extends ReportController {
  @override
  AsyncValue<ReportState> build() => const AsyncLoading<ReportState>();
}

void main() {
  group('GoalsSection', () {
    testWidgets('renders title, monthly total and one row per goal', (
      tester,
    ) async {
      final report = _report(
        totalThisMonth: 150,
        hasMovementThisMonth: true,
        rows: [
          _row(total: 500, pct: 50, amountThisMonth: 100),
          _row(
            id: 2,
            name: 'Notebook',
            targetAmount: null,
            amountThisMonth: 50,
          ),
        ],
      );

      await tester.pumpWidget(wrapTest(child: GoalsSection(report: report)));

      expect(find.text('Metas'), findsOneWidget);
      expect(find.text('Total aportado este mes'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is AmountText && widget.amount == 150,
        ),
        findsOneWidget,
      );
      expect(find.text('Vacaciones'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Notebook'), findsOneWidget);
      expect(find.text('Libre'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(GoalReportRow).first,
          matching: find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == 100,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(GoalReportRow).last,
          matching: find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == 50,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('exposes the row as one semantic label', (tester) async {
      final handle = tester.ensureSemantics();
      final report = _report(
        totalThisMonth: 100,
        hasMovementThisMonth: true,
        rows: [_row(total: 500, pct: 50, amountThisMonth: 100)],
      );

      await tester.pumpWidget(wrapTest(child: GoalsSection(report: report)));

      expect(
        find.bySemanticsLabel(
          'Vacaciones, ${AmountText.formatAmount(100)} este mes, avance 50%',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('shows the empty state when there are no goals', (
      tester,
    ) async {
      await tester.pumpWidget(wrapTest(child: GoalsSection(report: _report())));

      expect(find.text('Sin metas todavía'), findsOneWidget);
      expect(
        find.text(
          'Creá una meta desde la pestaña Metas y acá vas a ver tus aportes',
        ),
        findsOneWidget,
      );
      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets('shows Sin aportes este mes only in the running month', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: GoalsSection(
            report: _report(rows: [_row(amountThisMonth: 0)]),
          ),
        ),
      );

      expect(find.text('Sin aportes este mes'), findsOneWidget);

      await tester.pumpWidget(
        wrapTest(
          child: GoalsSection(
            report: _report(
              rows: [_row(amountThisMonth: 0)],
              isCurrentMonth: false,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Sin aportes este mes'), findsNothing);
    });

    testWidgets(
      'hides Sin aportes este mes when the month moved but netted zero',
      (tester) async {
        final report = _report(
          totalThisMonth: 0,
          hasMovementThisMonth: true,
          rows: [
            _row(pct: 10, amountThisMonth: 100),
            _row(id: 2, name: 'Notebook', pct: 5, amountThisMonth: -100),
          ],
        );

        await tester.pumpWidget(wrapTest(child: GoalsSection(report: report)));

        expect(find.text('Sin aportes este mes'), findsNothing);
        // El total del mes es 0 (nada más lo muestra) pero hubo movimiento.
        expect(
          find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == 0,
          ),
          findsOneWidget,
        );
        expect(find.byType(GoalReportRow), findsNWidgets(2));
      },
    );

    testWidgets('renders a negative monthly amount with sign and error color', (
      tester,
    ) async {
      final report = _report(
        totalThisMonth: -25,
        hasMovementThisMonth: true,
        rows: [_row(amountThisMonth: -25)],
      );

      await tester.pumpWidget(wrapTest(child: GoalsSection(report: report)));

      final amounts = tester.widgetList<AmountText>(
        find.byWidgetPredicate(
          (widget) => widget is AmountText && widget.amount == -25,
        ),
      );
      expect(amounts, hasLength(2)); // total del mes + fila
      expect(amounts.every((amount) => amount.showSign), isTrue);
      expect(
        amounts.every(
          (amount) =>
              amount.color ==
              Theme.of(tester.element(find.byType(GoalsSection)))
                  .colorScheme
                  .error,
        ),
        isTrue,
      );
    });
  });

  group('GoalsReportSection', () {
    testWidgets('reads the selected month and renders the goals report', (
      tester,
    ) async {
      final report = _report(
        totalThisMonth: 10,
        hasMovementThisMonth: true,
        rows: [_row(total: 500, pct: 50, amountThisMonth: 10)],
      );

      await tester.pumpWidget(
        wrapTest(
          child: const GoalsReportSection(),
          overrides: [
            reportControllerProvider.overrideWith(_FixedReportController.new),
            goalsMonthlyReportProvider(
              year: 2026,
              month: 12,
            ).overrideWithValue(AsyncData(report)),
          ],
        ),
      );
      await tester.pump();

      expect(find.text('Metas'), findsOneWidget);
      expect(find.text('Vacaciones'), findsOneWidget);
    });

    testWidgets('shrinks while the report loads', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const GoalsReportSection(),
          overrides: [
            reportControllerProvider.overrideWith(_FixedReportController.new),
            goalsMonthlyReportProvider(
              year: 2026,
              month: 12,
            ).overrideWithValue(const AsyncLoading<GoalsMonthlyReport>()),
          ],
        ),
      );

      expect(find.byType(GoalsSection), findsNothing);
      expect(find.byType(ErrorView), findsNothing);
    });

    testWidgets('shows an ErrorView on failure and retry invalidates', (
      tester,
    ) async {
      var rebuilds = 0;

      await tester.pumpWidget(
        wrapTest(
          child: const GoalsReportSection(),
          overrides: [
            reportControllerProvider.overrideWith(_FixedReportController.new),
            goalsMonthlyReportProvider(year: 2026, month: 12).overrideWith((
              ref,
            ) {
              rebuilds++;
              throw StateError('boom');
            }),
          ],
        ),
      );
      await tester.pump();

      expect(find.byType(GoalsSection), findsNothing);
      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('No se pudieron cargar las metas'), findsOneWidget);
      expect(rebuilds, 1);

      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump();

      // The retry invalidates the family with the selected month.
      expect(rebuilds, 2);
      expect(find.text('No se pudieron cargar las metas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shrinks when there is no selected month', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const GoalsReportSection(),
          overrides: [
            reportControllerProvider.overrideWith(_LoadingReportController.new),
          ],
        ),
      );

      expect(find.text('Metas'), findsNothing);
    });
  });
}
