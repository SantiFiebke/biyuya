import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/features/reports/domain/entities/category_breakdown.dart';
import 'package:biyuya/src/features/reports/domain/entities/monthly_report.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Sección "Ingresos del mes" ligada al controller del reporte mensual.
/// Sin controller propio: consume el mismo [MonthlyReport], así hereda el
/// `MonthNavigator` del reporte.
class IncomeReportSection extends ConsumerWidget {
  const IncomeReportSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncReport = ref.watch(reportControllerProvider);

    return asyncReport.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (state) {
        final report = state.report;
        if (report == null) {
          return const SizedBox.shrink();
        }
        return IncomeSection(report: report);
      },
      // Mantiene el reporte anterior visible durante reload/refresh.
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
    );
  }
}

/// Dumb widget: recibe el reporte ya calculado, sin providers ni lógica.
class IncomeSection extends StatelessWidget {
  const IncomeSection({required this.report, super.key});

  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final incomeColor =
        theme.extension<AppColors>()?.income ?? theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Ingresos del mes',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        AmountText(
          amount: report.incomeTotal,
          style: theme.textTheme.headlineSmall,
          color: incomeColor,
        ),
        const SizedBox(height: 12),
        if (report.incomeBreakdowns.isEmpty)
          Text(
            'Sin ingresos este mes',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          )
        else
          ...report.incomeBreakdowns.map(
            (breakdown) => IncomeBreakdownTile(breakdown: breakdown),
          ),
        const SizedBox(height: 12),
        _MonthlyNetRow(net: report.net),
      ],
    );
  }
}

/// Fila "Neto del mes" del reporte: ingresos − gastos, en rojo si es negativo.
class _MonthlyNetRow extends StatelessWidget {
  const _MonthlyNetRow({required this.net});

  final double net;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isNegative = net < 0;
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );

    return Semantics(
      label: 'Neto del mes: ${AmountText.formatAmount(net)}',
      excludeSemantics: true,
      child: Row(
        children: [
          Text(
            'Neto del mes',
            style: style?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: AmountText(
              amount: net,
              color: isNegative ? cs.error : cs.onSurface,
              style: style,
              showSign: isNegative,
            ),
          ),
        ],
      ),
    );
  }
}

/// Mismo tile que el del desglose de gastos (`CategoryBreakdownTile`), sin
/// badge "No es gasto" y con el monto en color de ingreso.
class IncomeBreakdownTile extends StatelessWidget {
  const IncomeBreakdownTile({required this.breakdown, super.key});

  final CategoryBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color =
        parseCategoryColor(breakdown.categoryColor) ??
        theme.colorScheme.primary;
    final icon = iconFromCodePoint(breakdown.categoryIcon);
    final incomeColor =
        theme.extension<AppColors>()?.income ?? theme.colorScheme.primary;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CategoryAvatar(icon: icon, color: color),
        title: Text(breakdown.categoryName),
        subtitle: Text('${breakdown.percentage.toStringAsFixed(1)}%'),
        trailing: AmountText(
          amount: breakdown.amount,
          style: theme.textTheme.titleSmall,
          color: incomeColor,
        ),
      ),
    );
  }
}
