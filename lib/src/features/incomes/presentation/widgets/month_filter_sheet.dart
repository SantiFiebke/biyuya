import 'package:material_ui/material_ui.dart';

const _monthNames = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

/// Bottom sheet de filtro por mes: últimos 12 meses (incluye el actual).
///
/// [onSelected] recibe el primer día del mes elegido; [onClear] quita el filtro.
Future<void> showMonthFilterSheet(
  BuildContext context, {
  required ValueChanged<DateTime> onSelected,
  required VoidCallback onClear,
  DateTime? selectedStartDate,
}) async {
  final now = DateTime.now();
  // shortcut: solo últimos 12 meses; agregar navegación por año cuando haga
  // falta mirar más atrás.
  final months = [
    for (var i = 0; i < 12; i++) DateTime(now.year, now.month - i),
  ];
  final selected = selectedStartDate == null
      ? null
      : DateTime(selectedStartDate.year, selectedStartDate.month);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (context) => DraggableScrollableSheet(
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) => SafeArea(
        child: Column(
          children: [
            const _SheetHeader(),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: months.length + 1,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _MonthRow(
                      label: 'Todos los meses',
                      selected: selected == null,
                      onTap: () {
                        onClear();
                        Navigator.pop(context);
                      },
                    );
                  }
                  final month = months[index - 1];
                  return _MonthRow(
                    label: '${_monthNames[month.month - 1]} ${month.year}',
                    selected: month == selected,
                    onTap: () {
                      onSelected(month);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Drag handle + title + close button.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const SizedBox(height: 8),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Filtrar por mes',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Cerrar',
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

/// Single selectable month row.
class _MonthRow extends StatelessWidget {
  const _MonthRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        Icons.calendar_month_outlined,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(label),
      trailing: selected
          ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
          : null,
      onTap: onTap,
    );
  }
}
