import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:material_ui/material_ui.dart';

/// Tile compacto con la proyección de gasto al fin del mes.
class MonthProjectionCard extends StatelessWidget {
  const MonthProjectionCard({
    required this.projectedMonthEnd,
    required this.daysLeft,
    super.key,
  });

  /// Proyección calculada por HomeController (sin cálculos en build).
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
              style: theme.textTheme.titleLarge,
            ),
          ],
        ),
      ),
    );
  }
}
