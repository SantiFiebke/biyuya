import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/goal_progress_bar.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Sección "Metas" del reporte: toma el mes seleccionado del
/// `reportControllerProvider` (única fuente de verdad del mes) y delega el
/// cálculo al provider de metas. Sin controller propio.
class GoalsReportSection extends ConsumerWidget {
  const GoalsReportSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `.value` retiene el mes anterior durante reload/refresh (sin hueco).
    final selected = ref.watch(reportControllerProvider).value;
    if (selected == null) {
      return const SizedBox.shrink();
    }

    final asyncReport = ref.watch(
      goalsMonthlyReportProvider(year: selected.year, month: selected.month),
    );

    return asyncReport.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => ErrorView(
        title: 'No se pudieron cargar las metas',
        retryLabel: 'Reintentar',
        onRetry: () => ref.invalidate(
          goalsMonthlyReportProvider(
            year: selected.year,
            month: selected.month,
          ),
        ),
      ),
      data: (report) => GoalsSection(report: report),
      // Mantiene la sección anterior visible durante reload/refresh.
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
    );
  }
}

/// Dumb widget: recibe el reporte de metas ya calculado, sin providers.
class GoalsSection extends StatelessWidget {
  const GoalsSection({required this.report, super.key});

  final GoalsMonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final incomeColor = theme.extension<AppColors>()?.income ?? scheme.primary;
    final isNegative = report.totalThisMonth < 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Metas',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Total aportado este mes',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        AmountText(
          amount: report.totalThisMonth,
          style: theme.textTheme.headlineSmall,
          color: isNegative ? scheme.error : incomeColor,
          showSign: isNegative,
        ),
        const SizedBox(height: 12),
        if (report.rows.isEmpty)
          const EmptyView(
            title: 'Sin metas todavía',
            message:
                'Creá una meta desde la pestaña Metas y acá vas a ver tus '
                'aportes',
          )
        else ...[
          // Solo en el mes en curso: en meses pasados el cero es esperado. Se
          // mira si hubo movimiento, no el neto: +100 y −100 da total 0.
          if (report.isCurrentMonth && !report.hasMovementThisMonth)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Sin aportes este mes',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final row in report.rows)
            GoalReportRow(key: ValueKey(row.project.id), row: row),
        ],
      ],
    );
  }
}

/// Fila read-only de una meta en el reporte: avatar, avance y neto del mes.
/// Espejo de `_GoalRow` de `home_goals_card` sin tap ni botón de aporte.
class GoalReportRow extends StatelessWidget {
  const GoalReportRow({required this.row, super.key});

  final GoalMonthRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final incomeColor = theme.extension<AppColors>()?.income ?? scheme.primary;
    final project = row.project;
    final progress = row.progress;
    final pct = progress.progressPct;
    final amount = row.amountThisMonth;
    final isNegative = amount < 0;
    final pctLabel = pct == null ? 'Libre' : '${pct.round()}%';
    final semanticsLabel = pct == null
        ? '${project.name}, ${AmountText.formatAmount(amount)} este mes, '
              'fondo libre'
        : '${project.name}, ${AmountText.formatAmount(amount)} este mes, '
              'avance $pctLabel';

    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            CategoryAvatar(
              icon: iconFromCodePoint(project.icon),
              color: parseCategoryColor(project.color),
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    project.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  if (pct == null)
                    AmountText(
                      amount: progress.total,
                      style: theme.textTheme.labelMedium,
                      color: scheme.onSurfaceVariant,
                    )
                  else
                    GoalProgressBar(value: pct / 100, minHeight: 4),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              pctLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            AmountText(
              amount: amount,
              style: theme.textTheme.titleSmall,
              color: isNegative ? scheme.error : incomeColor,
              showSign: isNegative,
            ),
          ],
        ),
      ),
    );
  }
}
