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

/// Variante visual según el lifecycle del proyecto.
enum ProjectCardVariant { active, completed, archived }

/// Card de una meta: nombre, aportado/objetivo, avance y chips de estado.
///
/// El caller aplica la `ValueKey(project.id)`. `onQuickAportar` es `null` en
/// archivadas (no se aporta a una meta archivada). Con `progressUnavailable`
/// (los aportes no cargaron) los montos y el avance se muestran como '—'.
class ProjectCard extends StatelessWidget {
  const ProjectCard({
    required this.project,
    required this.progress,
    required this.onTap,
    this.onQuickAportar,
    this.variant = ProjectCardVariant.active,
    this.progressUnavailable = false,
    super.key,
  });

  final Project project;
  final ProjectProgress progress;
  final VoidCallback onTap;
  final VoidCallback? onQuickAportar;
  final ProjectCardVariant variant;
  final bool progressUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final target = project.targetAmount;
    final deadline = project.deadline;
    final eta = progress.etaDate;
    final pct = progress.progressPct;
    final unavailable = progressUnavailable;
    final pctLabel = unavailable
        ? '—'
        : pct == null
        ? null
        : '${pct.round()}%';

    final pctColor = switch (variant) {
      ProjectCardVariant.completed ||
      ProjectCardVariant.archived => scheme.onSurfaceVariant,
      ProjectCardVariant.active =>
        progress.hasNegativeTotal
            ? scheme.error
            : theme.extension<AppColors>()?.income ?? scheme.primary,
    };

    // Fecha de hoy solo para el chip 'Vencida': el deadline no trae su estado.
    final overdue = deadline != null && deadline.isBefore(DateTime.now());
    final etaChip = switch ((target, eta)) {
      (null, _) => const ProjectStatusChip(
        label: 'Fondo libre',
        tone: ProjectStatusChipTone.neutral,
      ),
      (_, final DateTime date) => ProjectStatusChip(
        label: '≈ ${formatMonthYear(date)}',
        tone: ProjectStatusChipTone.success,
      ),
      _ => const ProjectStatusChip(
        label: 'Sin aportes recientes',
        tone: ProjectStatusChipTone.neutral,
      ),
    };
    final etaText = switch ((target, eta)) {
      (null, _) => null,
      (_, final DateTime date) => 'listo en ${formatMonthYear(date)}',
      _ => 'sin aportes recientes',
    };
    final isActive = variant == ProjectCardVariant.active;
    final milestoneLabel = isActive && !unavailable
        ? milestoneChipLabel(progress.milestone)
        : null;
    final showNoMovement =
        isActive &&
        !unavailable &&
        !progress.hasMovementThisMonth &&
        !progress.createdThisMonth;

    final chips = <Widget>[
      if (milestoneLabel != null)
        ProjectStatusChip(
          label: milestoneLabel,
          tone: ProjectStatusChipTone.success,
        ),
      if (variant == ProjectCardVariant.completed)
        const ProjectStatusChip(
          label: 'Completada',
          tone: ProjectStatusChipTone.success,
        ),
      if (isActive) etaChip,
      if (isActive && deadline != null)
        ProjectStatusChip(
          label: overdue ? 'Vencida' : 'Hasta ${formatHumanDate(deadline)}',
          tone: overdue
              ? ProjectStatusChipTone.error
              : ProjectStatusChipTone.neutral,
        ),
      if (showNoMovement)
        const ProjectStatusChip(
          label: 'Sin aportes este mes',
          tone: ProjectStatusChipTone.warning,
        ),
    ];

    final totalLabel = unavailable
        ? '—'
        : AmountText.formatAmount(progress.total);
    final amountsLabel =
        'Aportado $totalLabel de '
        '${target == null ? 'sin objetivo' : AmountText.formatAmount(target)}';
    final semanticsLabel = [
      project.name,
      amountsLabel,
      ?pctLabel,
      ?etaText,
      ?(milestoneLabel == null
          ? null
          : milestoneSemanticsLabel(progress.milestone)),
      if (showNoMovement) 'Sin aportes este mes',
    ].join(', ');

    final card = Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProjectCardHeader(
                icon: iconFromCodePoint(project.icon),
                color: parseCategoryColor(project.color),
                name: project.name,
                total: unavailable ? null : progress.total,
                target: target,
                pctLabel: pctLabel,
                pctColor: unavailable ? scheme.onSurfaceVariant : pctColor,
                onQuickAportar: onQuickAportar,
              ),
              // Fondo libre (sin target → pct null): sin barra, el total ya
              // está en el header. `null` pintaba una barra indeterminada.
              if (!unavailable && pct != null) ...[
                const SizedBox(height: 12),
                GoalProgressBar(value: pct / 100, color: pctColor),
              ],
              if (chips.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 4, children: chips),
              ],
            ],
          ),
        ),
      ),
    );

    final opacity = switch (variant) {
      ProjectCardVariant.active => null,
      ProjectCardVariant.completed => 0.7,
      ProjectCardVariant.archived => 0.6,
    };

    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: opacity == null ? card : Opacity(opacity: opacity, child: card),
    );
  }
}

/// Avatar + nombre/montos + porcentaje + acción rápida de aporte.
class _ProjectCardHeader extends StatelessWidget {
  const _ProjectCardHeader({
    required this.icon,
    required this.color,
    required this.name,
    required this.total,
    required this.target,
    required this.pctLabel,
    required this.pctColor,
    required this.onQuickAportar,
  });

  final IconData icon;
  final Color? color;
  final String name;

  /// `null` cuando los aportes no cargaron: la línea de montos muestra '—'.
  final double? total;
  final double? target;
  final String? pctLabel;
  final Color pctColor;
  final VoidCallback? onQuickAportar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = pctLabel;
    final quickAportar = onQuickAportar;

    return Row(
      children: [
        CategoryAvatar(icon: icon, color: color, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: _ProjectCardTitles(name: name, total: total, target: target),
        ),
        if (pct != null) ...[
          const SizedBox(width: 8),
          Text(
            pct,
            style: theme.textTheme.titleSmall?.copyWith(
              color: pctColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
        if (quickAportar != null) ...[
          const SizedBox(width: 4),
          IconButton.filledTonal(
            onPressed: quickAportar,
            tooltip: 'Registrar aporte',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add, size: 18),
          ),
        ],
      ],
    );
  }
}

/// Nombre del proyecto y línea 'Aportado de objetivo'.
class _ProjectCardTitles extends StatelessWidget {
  const _ProjectCardTitles({
    required this.name,
    required this.total,
    required this.target,
  });

  final String name;

  /// `null` cuando los aportes no cargaron: la línea de montos muestra '—'.
  final double? total;
  final double? target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final targetAmount = target;
    final totalAmount = total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (totalAmount == null)
              Text('—', style: muted)
            else
              AmountText(amount: totalAmount, style: theme.textTheme.bodyLarge),
            Text(' de ', style: muted),
            if (targetAmount != null)
              AmountText(
                amount: targetAmount,
                style: theme.textTheme.bodySmall,
                color: theme.colorScheme.onSurfaceVariant,
              )
            else
              Text('—', style: muted),
          ],
        ),
      ],
    );
  }
}
