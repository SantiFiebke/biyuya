import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/goal_progress_bar.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_status_chip.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Cabecera del detalle de una meta: identidad, total aportado, avance hacia el
/// objetivo y métricas derivadas del progreso.
class ProjectSummaryCard extends StatelessWidget {
  const ProjectSummaryCard({
    required this.project,
    required this.progress,
    this.progressUnavailable = false,
    super.key,
  });

  final Project project;
  final ProjectProgress progress;

  /// Los aportes no cargaron: montos y avance se muestran como '—'.
  final bool progressUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = theme.extension<AppColors>();
    final target = project.targetAmount;
    final pct = progress.progressPct;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SummaryHeader(
              project: project,
              progress: progress,
              progressUnavailable: progressUnavailable,
            ),
            const SizedBox(height: 20),
            Text(
              'Aportado',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            if (progressUnavailable)
              Text(
                '—',
                style: theme.textTheme.headlineLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              AmountText(
                amount: progress.total,
                style: theme.textTheme.headlineLarge,
                color: progress.total < 0
                    ? theme.colorScheme.error
                    : appColors?.income,
                showSign: progress.total < 0,
              ),
            if (target != null && pct != null) ...[
              const SizedBox(height: 16),
              _GoalSection(
                target: target,
                progressPct: pct,
                unavailable: progressUnavailable,
              ),
            ],
            const SizedBox(height: 20),
            _Metrics(project: project, progress: progress),
            if (progress.monthlyNeededForDeadline != null) ...[
              const SizedBox(height: 8),
              _GoalDeadlineHint(progress: progress),
            ],
            if (progress.hasNegativeTotal) ...[
              const SizedBox(height: 16),
              const _NegativeTotalBanner(),
            ],
          ],
        ),
      ),
    );
  }
}

/// Avatar, nombre y chips de estado/hito/sin aportes de la meta.
class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({
    required this.project,
    required this.progress,
    required this.progressUnavailable,
  });

  final Project project;
  final ProjectProgress progress;
  final bool progressUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final milestone = progress.milestone;
    final milestoneLabel = !progressUnavailable && milestone != null
        ? milestoneChipLabel(milestone)
        : null;
    final showNoMovement =
        project.status == ProjectStatus.active &&
        !progressUnavailable &&
        !progress.hasMovementThisMonth &&
        !progress.createdThisMonth;

    return Row(
      children: [
        CategoryAvatar(
          icon: iconFromCodePoint(project.icon),
          color: parseCategoryColor(project.color),
          size: 48,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                project.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _StatusChip(status: project.status),
                    // Con la meta ya completada, 'Meta alcanzada' duplicaría el estado.
                    if (milestoneLabel case final String label
                        when milestone != 100 ||
                            project.status == ProjectStatus.active)
                      ProjectStatusChip(
                        label: label,
                        tone: ProjectStatusChipTone.success,
                      ),
                    if (showNoMovement)
                      const ProjectStatusChip(
                        label: 'Sin aportes este mes',
                        tone: ProjectStatusChipTone.warning,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Chip de estado del proyecto, mapeado al tono del chip compartido.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final ProjectStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (status) {
      ProjectStatus.active => ('Activa', ProjectStatusChipTone.success),
      ProjectStatus.completed => ('Completada', ProjectStatusChipTone.success),
      ProjectStatus.archived => ('Archivada', ProjectStatusChipTone.neutral),
    };
    return ProjectStatusChip(label: label, tone: tone);
  }
}

/// Barra de avance + objetivo y porcentaje.
class _GoalSection extends StatelessWidget {
  const _GoalSection({
    required this.target,
    required this.progressPct,
    this.unavailable = false,
  });

  final double target;
  final double progressPct;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!unavailable)
          GoalProgressBar(
            value: progressPct / 100,
            minHeight: 8,
            semanticsLabel: 'Avance hacia el objetivo',
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'de \$${AmountText.formatAmount(target)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              unavailable ? '—' : '${progressPct.toStringAsFixed(0)}%',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Objetivo, ritmo mensual, ETA y fecha límite.
class _Metrics extends StatelessWidget {
  const _Metrics({required this.project, required this.progress});

  final Project project;
  final ProjectProgress progress;

  @override
  Widget build(BuildContext context) {
    final target = project.targetAmount;
    final eta = progress.etaDate;
    final deadline = project.deadline;

    return Wrap(
      spacing: 24,
      runSpacing: 12,
      children: [
        _MetricTile(
          label: 'Objetivo',
          value: target == null
              ? 'Sin objetivo'
              : '\$${AmountText.formatAmount(target)}',
        ),
        _MetricTile(
          label: 'Ritmo mensual',
          value: progress.monthlyAvgRate <= 0
              ? 'Sin ritmo'
              : '\$${AmountText.formatAmount(progress.monthlyAvgRate)}/mes',
        ),
        _MetricTile(
          label: 'ETA',
          value: eta == null ? 'Sin ritmo' : '≈ ${formatMonthYear(eta)}',
        ),
        _MetricTile(
          label: 'Fecha límite',
          value: deadline == null ? 'Sin fecha' : formatShortDate(deadline),
        ),
      ],
    );
  }
}

/// Sugerencia de aporte mensual para llegar al deadline.
class _GoalDeadlineHint extends StatelessWidget {
  const _GoalDeadlineHint({required this.progress});

  final ProjectProgress progress;

  @override
  Widget build(BuildContext context) {
    final needed = progress.monthlyNeededForDeadline;
    if (needed == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (progress.monthlyAvgRate >= needed) {
      return Text('Vas en camino para llegar a tu fecha límite', style: muted);
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Para llegar en tu fecha límite faltan ', style: muted),
        AmountText(
          amount: needed,
          style: theme.textTheme.bodySmall,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        Text(' por mes', style: muted),
      ],
    );
  }
}

/// Una métrica: label chico arriba, valor abajo.
class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Aviso de saldo negativo (los retiros superan los aportes).
class _NegativeTotalBanner extends StatelessWidget {
  const _NegativeTotalBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onErrorContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 20, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Saldo negativo: los retiros superan los aportes',
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
