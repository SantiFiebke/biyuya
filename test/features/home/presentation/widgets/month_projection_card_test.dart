import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/features/home/presentation/widgets/month_projection_card.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/test_helpers.dart';

Future<void> _pumpCard(
  WidgetTester tester, {
  required double projectedMonthEnd,
  required int daysLeft,
}) async {
  await tester.pumpWidget(
    wrapTest(
      child: MonthProjectionCard(
        projectedMonthEnd: projectedMonthEnd,
        daysLeft: daysLeft,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('MonthProjectionCard', () {
    testWidgets('renders label, projected amount and days left', (
      tester,
    ) async {
      await _pumpCard(tester, projectedMonthEnd: 18750, daysLeft: 6);

      expect(find.text('Proyección fin de mes'), findsOneWidget);
      // 15000 / 24 * 30 = 18750 → es_AR currency: "18.750,00".
      expect(
        find.textContaining('18.750,00', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('6 días restantes'), findsOneWidget);
    });

    testWidgets('renders without error when spentSoFar is 0', (tester) async {
      await _pumpCard(tester, projectedMonthEnd: 0, daysLeft: 6);

      expect(tester.takeException(), isNull);
      expect(find.text('Proyección fin de mes'), findsOneWidget);
      expect(find.textContaining('0,00', findRichText: true), findsOneWidget);
      expect(find.text('6 días restantes'), findsOneWidget);
    });

    testWidgets('uses singular days copy when one day remains', (tester) async {
      await _pumpCard(tester, projectedMonthEnd: 1000, daysLeft: 1);

      expect(find.text('1 día restante'), findsOneWidget);
    });

    testWidgets('positive projection renders without sign or error color', (
      tester,
    ) async {
      await _pumpCard(tester, projectedMonthEnd: 18750, daysLeft: 6);

      final amount = tester.widget<AmountText>(find.byType(AmountText));
      expect(amount.amount, 18750);
      // Gasto run-rate: nunca negativo, así que no lleva signo ni color error.
      expect(amount.showSign, isFalse);
      expect(amount.color, isNull);
    });
  });
}
