import 'package:biyuya/src/navigation/presentation/widgets/movimientos_segmented.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Two Movimientos pages so the segmented can navigate between them, exactly
/// like the shell branch does with `go('/incomes')` / `go('/expenses')`.
GoRouter _router() => GoRouter(
  initialLocation: '/expenses',
  routes: [
    GoRoute(
      path: '/expenses',
      builder: (_, _) => const Scaffold(
        body: Column(
          children: [
            MovimientosSegmented(),
            Expanded(child: Center(child: Text('GASTOS PAGE'))),
          ],
        ),
      ),
    ),
    GoRoute(
      path: '/incomes',
      builder: (_, _) => const Scaffold(
        body: Column(
          children: [
            MovimientosSegmented(),
            Expanded(child: Center(child: Text('INGRESOS PAGE'))),
          ],
        ),
      ),
    ),
  ],
);

Future<void> _pump(WidgetTester tester) async {
  final router = _router();
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
}

void main() {
  group('MovimientosSegmented', () {
    testWidgets('renders Gastos | Ingresos with semantics labels', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      await _pump(tester);

      expect(find.byType(MovimientosSegmented), findsOneWidget);
      expect(find.text('Gastos'), findsOneWidget);
      expect(find.text('Ingresos'), findsOneWidget);
      expect(find.bySemanticsLabel('Pestaña Gastos'), findsOneWidget);
      expect(find.bySemanticsLabel('Pestaña Ingresos'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('tapping Ingresos navigates to the income list', (
      tester,
    ) async {
      await _pump(tester);

      expect(find.text('GASTOS PAGE'), findsOneWidget);

      await tester.tap(find.text('Ingresos'));
      await tester.pumpAndSettle();

      expect(find.text('INGRESOS PAGE'), findsOneWidget);
      expect(find.text('GASTOS PAGE'), findsNothing);
    });

    testWidgets('tapping Gastos navigates back to the expense list', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.text('Ingresos'));
      await tester.pumpAndSettle();
      expect(find.text('INGRESOS PAGE'), findsOneWidget);

      await tester.tap(find.text('Gastos'));
      await tester.pumpAndSettle();

      expect(find.text('GASTOS PAGE'), findsOneWidget);
      expect(find.text('INGRESOS PAGE'), findsNothing);
    });
  });
}
