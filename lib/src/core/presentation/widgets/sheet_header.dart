import 'package:material_ui/material_ui.dart';

/// Drag handle, title and optional close button for modal bottom sheets.
class SheetHeader extends StatelessWidget {
  const new({required this.title, this.onClose, super.key});

  final String title;

  /// When null no close button is rendered; the caller owns the dismissal.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onClose = this.onClose;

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
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
              if (onClose != null)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Cerrar',
                  onPressed: onClose,
                ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
