import 'package:material_ui/material_ui.dart';

/// Encabezado de sección de la lista de metas ('Activas', 'Archivadas (3)') con
/// acción opcional a la derecha ('Ver' / 'Ocultar').
class ProjectSectionHeader extends StatelessWidget {
  const ProjectSectionHeader({
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitleText = subtitle;
    final label = actionLabel;
    final action = onAction;

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitleText != null)
                  Text(
                    subtitleText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (label != null && action != null)
            TextButton(onPressed: action, child: Text(label)),
        ],
      ),
    );
  }
}
