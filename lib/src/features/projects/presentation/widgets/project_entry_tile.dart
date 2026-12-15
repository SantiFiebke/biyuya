import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Fila del historial de una meta: aporte (tinte ingreso) o retiro (tinte
/// gasto). La fila expone un único nodo de accesibilidad con el label
/// direccional, la fecha y la nota.
class ProjectEntryTile extends StatelessWidget {
  const ProjectEntryTile({required this.entry, this.onTap, super.key});

  final ProjectContribution entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = theme.extension<AppColors>();
    final isWithdrawal = entry.amount < 0;
    final kind = isWithdrawal ? 'Retiro' : 'Aporte';
    final color = isWithdrawal ? appColors?.expense : appColors?.income;
    final note = entry.description;
    final date = formatHumanDate(entry.date);
    final subtitle = entry.incomeId == null ? date : '$date · de un ingreso';
    final spokenAmount = AmountText.formatAmount(entry.amount.abs());
    final label = note == null
        ? '$kind de \$$spokenAmount, $subtitle'
        : '$kind de \$$spokenAmount, $subtitle, $note';

    return Semantics(
      label: label,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          leading: CategoryAvatar(
            icon: isWithdrawal ? Icons.arrow_upward : Icons.arrow_downward,
            color: color,
          ),
          title: Text(
            note ?? kind,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: AmountText(
              amount: entry.amount,
              showSign: true,
              color: color,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ),
      ),
    );
  }
}
