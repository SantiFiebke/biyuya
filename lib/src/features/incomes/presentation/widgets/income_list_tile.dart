import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/core/presentation/widgets/pending_badge.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

enum _IncomeTileAction { edit, delete }

/// Fila de la lista de ingresos: monto en verde de ingreso + badge pendiente.
class IncomeListTile extends StatelessWidget {
  const new({
    required this.income,
    required this.category,
    required this.onTap,
    required this.onDelete,
    super.key,
  });

  final Income income;
  final Category? category;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final incomeColor = Theme.of(context).extension<AppColors>()?.income;
    final isPending = income.syncStatus == IncomeSyncStatus.pending;

    return Dismissible(
      key: ValueKey(income.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 20),
        color: Theme.of(context).colorScheme.error,
        child: Icon(Icons.delete, color: Theme.of(context).colorScheme.onError),
      ),
      onDismissed: (_) => onDelete(),
      child: Semantics(
        // El swipe no es alcanzable con lector de pantalla ni switch access:
        // la misma acción se expone como acción semántica.
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Eliminar'): onDelete,
        },
        child: ListTile(
          isThreeLine: isPending,
          leading: CategoryAvatar(
            icon: iconFromCodePoint(category?.icon),
            color: parseCategoryColor(category?.color),
          ),
          title: Text(
            income.description ?? category?.name ?? 'Sin descripción',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // single ellipsized line; full data lives in the detail view.
              Text(
                '${category?.name ?? ''} · ${formatHumanDate(income.date)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (isPending)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: PendingBadge(),
                ),
            ],
          ),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AmountText(amount: income.amount, color: incomeColor),
                ),
                const SizedBox(width: 4),
                PopupMenuButton<_IncomeTileAction>(
                  tooltip: 'Más opciones',
                  onSelected: (action) {
                    switch (action) {
                      case _IncomeTileAction.edit:
                        onTap();
                      case _IncomeTileAction.delete:
                        onDelete();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: _IncomeTileAction.edit,
                      child: Text('Editar'),
                    ),
                    PopupMenuItem(
                      value: _IncomeTileAction.delete,
                      child: Text(
                        'Eliminar',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
