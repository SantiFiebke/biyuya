import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/goal_progress_bar.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Filas comparativas de avance de las metas activas (orden del provider).
class ProjectProgressComparison extends StatelessWidget {
  const ProjectProgressComparison({required this.overviews, super.key});

  final List<ProjectOverview> overviews;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final overview in overviews)
          _ComparisonRow(
            key: ValueKey(overview.project.id),
            overview: overview,
          ),
      ],
    );
  }
}

/// Una meta: nombre, barra de avance y porcentaje.
class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({required this.overview, super.key});

  final ProjectOverview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = overview.project.name;
    final pct = overview.progress.progressPct;
    final pctLabel = overview.progressUnavailable
        ? '—'
        : pct == null
        ? 'Libre'
        : '${pct.round()}%';
    final semanticsLabel = pct == null || overview.progressUnavailable
        ? '$name, $pctLabel'
        : '$name, $pctLabel de la meta';

    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 6),
        child: Row(
          children: [
            SizedBox(
              width: 96,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              // Sin pct (fondo libre / aportes caídos) no va barra: `null` en
              // LinearProgressIndicator es una barra indeterminada animada.
              child: switch ((overview.progressUnavailable, pct)) {
                (true, _) => Text('—', style: theme.textTheme.labelMedium),
                (false, final double pct) => GoalProgressBar(
                  value: pct / 100,
                  minHeight: 6,
                  semanticsLabel: 'Avance de $name',
                ),
                (false, null) => AmountText(
                  amount: overview.progress.total,
                  style: theme.textTheme.labelMedium,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              },
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              child: Text(
                pctLabel,
                textAlign: TextAlign.end,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
