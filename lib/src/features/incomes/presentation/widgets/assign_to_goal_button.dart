import 'dart:async';

import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// CTA del detalle de un ingreso para vincularlo a una meta de ahorro.
class AssignToGoalButton extends StatelessWidget {
  const AssignToGoalButton({
    required this.incomeId,
    required this.incomeAmount,
    super.key,
  });

  final int incomeId;
  final double incomeAmount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: () {
              unawaited(
                ProjectEntrySheet.show(
                  context,
                  incomeId: incomeId,
                  incomeAmount: incomeAmount,
                ).catchError((Object e, StackTrace st) {
                  debugPrint('Assign to goal sheet error: $e\n$st');
                }),
              );
            },
            icon: const Icon(Icons.savings_outlined),
            label: const Text('Asignar a meta'),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Vinculá este ingreso a una meta de ahorro',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
