import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/category_avatar.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/goal_progress_bar.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_sheet.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Card "Mis metas" del Home: hasta 3 metas activas con su avance.
///
/// Se oculta cuando el provider todavía no tiene datos (loading/error) o no
/// hay metas activas, así el scroll del Home nunca queda con un hueco.
class HomeGoalsCard extends ConsumerWidget {
  const new({super.key});

  static const _maxRows = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // select: loading/error flips that keep the same list must not rebuild.
    final overviews = ref.watch(
      projectsOverviewProvider.select((s) => s.value),
    );
    if (overviews == null) {
      return const SizedBox.shrink();
    }
    final active = [
      for (final overview in overviews)
        if (overview.project.status == ProjectStatus.active) overview,
    ];
    if (active.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final visible = active.take(_maxRows).toList();
    final hidden = active.length - visible.length;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Mis metas',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(navigatorProvider).go(AppRoute.projects.path),
                  child: const Text('Ver todas'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (final overview in visible)
              _GoalRow(key: ValueKey(overview.project.id), overview: overview),
            if (hidden > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '+$hidden ${hidden == 1 ? 'meta más' : 'metas más'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Fila de una meta: tap abre el detalle, el botón abre la carga de aporte.
class _GoalRow extends ConsumerWidget {
  const new({required this.overview, super.key});

  final ProjectOverview overview;

  void _openSheet(BuildContext context) {
    unawaited(
      ProjectEntrySheet.show(
        context,
        projectId: overview.project.id,
        projectName: overview.project.name,
      ).catchError((Object e, StackTrace st) {
        debugPrint('Goal contribution sheet error: $e\n$st');
      }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final project = overview.project;
    final progress = overview.progress;
    final progressUnavailable = overview.progressUnavailable;
    final pct = progress.progressPct;
    final pctLabel = progressUnavailable
        ? '—'
        : pct == null
        ? 'Libre'
        : '${pct.round()}%';
    final totalLabel = progressUnavailable
        ? '—'
        : AmountText.formatAmount(progress.total);

    void openDetail() => ref
        .read(navigatorProvider)
        .push(AppRoute.projectDetail('${project.id}'));

    final semanticsLabel = switch ((progressUnavailable, pct)) {
      (true, _) => '${project.name}. Avance sin datos, total \$$totalLabel',
      (false, null) => '${project.name}. Fondo libre, total \$$totalLabel',
      (false, double pct) =>
        '${project.name}. Avance ${pct.round()}%, total \$$totalLabel',
    };

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: semanticsLabel,
            onTap: openDetail,
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: openDetail,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  children: [
                    CategoryAvatar(
                      icon: iconFromCodePoint(project.icon),
                      color: parseCategoryColor(project.color),
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 4),
                          if (progressUnavailable)
                            Text(
                              '—',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            )
                          else if (pct == null)
                            AmountText(
                              amount: progress.total,
                              style: theme.textTheme.labelMedium,
                              color: theme.colorScheme.onSurfaceVariant,
                            )
                          else
                            GoalProgressBar(value: pct / 100, minHeight: 4),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      pctLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          tooltip: 'Aportar a ${project.name}',
          onPressed: () => _openSheet(context),
        ),
      ],
    );
  }
}
