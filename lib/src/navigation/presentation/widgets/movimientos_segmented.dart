import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Segmented [Gastos | Ingresos] shared by both list screens of Movimientos.
///
/// Selection is derived from the current route; tapping navigates with `go`,
/// so both trees live in the same shell branch and the tab stays at index 1.
enum _MovimientosTab { gastos, ingresos }

class MovimientosSegmented extends StatelessWidget {
  const MovimientosSegmented({super.key});

  @override
  Widget build(BuildContext context) {
    final isIncome = GoRouterState.of(
      context,
    ).uri.path.startsWith(AppRoute.incomes.path);
    final selectedTab = isIncome
        ? _MovimientosTab.ingresos
        : _MovimientosTab.gastos;

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
      child: SegmentedButton<_MovimientosTab>(
        style: const ButtonStyle(
          minimumSize: WidgetStatePropertyAll<Size>(Size(0, 48)),
        ),
        segments: [
          ButtonSegment(
            value: _MovimientosTab.gastos,
            label: Semantics(
              label: 'Pestaña Gastos',
              excludeSemantics: true,
              child: const Text('Gastos'),
            ),
          ),
          ButtonSegment(
            value: _MovimientosTab.ingresos,
            label: Semantics(
              label: 'Pestaña Ingresos',
              excludeSemantics: true,
              child: const Text('Ingresos'),
            ),
          ),
        ],
        selected: {selectedTab},
        onSelectionChanged: (selection) {
          final tab = selection.first;
          if (tab == _MovimientosTab.ingresos) {
            context.go(AppRoute.incomes.path);
          } else {
            context.go(AppRoute.expenses.path);
          }
        },
      ),
    );
  }
}
