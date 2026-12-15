import 'package:biyuya/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Tono semántico del chip; el mapeo a colores vive en el widget.
enum ProjectStatusChipTone { success, neutral, warning, error }

/// Label del chip de hito (25/50/75/100); `null` si no hay hito.
String? milestoneChipLabel(int? milestone) => switch (milestone) {
  25 => 'Hito 25%',
  50 => 'Hito 50%',
  75 => 'Hito 75%',
  100 => 'Meta alcanzada',
  _ => null,
};

/// Label de `Semantics` del hito ('Hito alcanzado NN%' / 'Meta alcanzada').
String? milestoneSemanticsLabel(int? milestone) => switch (milestone) {
  25 => 'Hito alcanzado 25%',
  50 => 'Hito alcanzado 50%',
  75 => 'Hito alcanzado 75%',
  100 => 'Meta alcanzada',
  _ => null,
};

/// Chip chico de estado/etiqueta de una meta (ETA, deadline, completada).
class ProjectStatusChip extends StatelessWidget {
  const ProjectStatusChip({required this.label, required this.tone, super.key});

  final String label;
  final ProjectStatusChipTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // No hay token incomeContainer: se deriva del token de ingreso con alpha.
    final income = theme.extension<AppColors>()?.income ?? scheme.primary;

    final (Color background, Color foreground) = switch (tone) {
      ProjectStatusChipTone.success => (income.withValues(alpha: 0.16), income),
      ProjectStatusChipTone.neutral => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      ProjectStatusChipTone.warning => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      ProjectStatusChipTone.error => (
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
    };

    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 6,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
