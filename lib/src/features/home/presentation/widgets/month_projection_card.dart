import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:material_ui/material_ui.dart';

/// Tile compacto con la proyección del gasto al fin del mes.
class MonthProjectionCard extends StatelessWidget {
  const MonthProjectionCard({
    required this.projectedMonthEnd,
    required this.daysLeft,
    super.key,
  });

  /// Proyección del gasto calculada por el provider derivado (sin cálculos en
  /// build). Siempre ≥ 0; el guard de signo queda por si se reusa.
  final double projectedMonthEnd;

  /// Días restantes en el mes — precomputados en el controller.
  final int daysLeft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Proyección fin de mes',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    daysLeft == 1
                        ? '1 día restante'
                        : '$daysLeft días restantes',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            AmountText(
              amount: projectedMonthEnd,
              color: projectedMonthEnd < 0 ? cs.error : null,
              style: theme.textTheme.titleLarge,
              showSign: projectedMonthEnd < 0,
            ),
          ],
        ),
      ),
    );
  }
}
