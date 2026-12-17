import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_card.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_sheet.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_progress_comparison.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_section_header.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Lista de metas agrupada por lifecycle (activas → completadas → archivadas).
class ProjectListView extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ProjectListView> createState() => _ProjectListViewState();
}

class _ProjectListViewState extends ConsumerState<ProjectListView> {
  /// Colapso de archivadas: estado local de la vista, no de dominio.
  bool _archivedExpanded = false;

  /// Colapso de la comparación de avance: estado local de la vista.
  bool _comparisonExpanded = false;

  void _openProject(int projectId) {
    unawaited(
      context.push(AppRoute.projectDetail('$projectId')).catchError((
        Object e,
        StackTrace st,
      ) {
        debugPrint('Project detail navigation error: $e\n$st');
        return null;
      }),
    );
  }

  void _createProject() {
    unawaited(
      context.push(AppRoute.projectNew.path).catchError((
        Object e,
        StackTrace st,
      ) {
        debugPrint('Project create navigation error: $e\n$st');
        return null;
      }),
    );
  }

  void _quickAportar(ProjectOverview overview) {
    unawaited(
      ProjectEntrySheet.show(
        context,
        projectId: overview.project.id,
        projectName: overview.project.name,
      ).catchError((Object e, StackTrace st) {
        debugPrint('Quick contribution sheet error: $e\n$st');
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overviews = ref.watch(projectsOverviewProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Metas')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        tooltip: 'Nueva meta',
        onPressed: _createProject,
        icon: const Icon(Icons.add),
        label: const Text('Nueva meta'),
      ),
      body: overviews.when(
        loading: () => const _ProjectsLoading(),
        error: (error, _) => ErrorView(
          title: 'No se pudieron cargar tus metas',
          message: friendlyError(error),
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(projectsOverviewProvider),
        ),
        data: (data) => data.isEmpty
            ? EmptyView(
                title: 'Sin metas todavía',
                message: 'Creá una meta para empezar a ahorrar',
                actionLabel: 'Crear meta',
                onAction: _createProject,
              )
            : _ProjectsBody(
                overviews: data,
                archivedExpanded: _archivedExpanded,
                comparisonExpanded: _comparisonExpanded,
                onToggleArchived: () =>
                    setState(() => _archivedExpanded = !_archivedExpanded),
                onToggleComparison: () =>
                    setState(() => _comparisonExpanded = !_comparisonExpanded),
                onOpen: _openProject,
                onAportar: _quickAportar,
              ),
      ),
    );
  }
}

/// Cuerpo scrolleable: hint de orden + tres secciones por lifecycle.
class _ProjectsBody extends StatelessWidget {
  const new({
    required this.overviews,
    required this.archivedExpanded,
    required this.comparisonExpanded,
    required this.onToggleArchived,
    required this.onToggleComparison,
    required this.onOpen,
    required this.onAportar,
  });

  final List<ProjectOverview> overviews;
  final bool archivedExpanded;
  final bool comparisonExpanded;
  final VoidCallback onToggleArchived;
  final VoidCallback onToggleComparison;
  final ValueChanged<int> onOpen;
  final ValueChanged<ProjectOverview> onAportar;

  @override
  Widget build(BuildContext context) {
    final active = <ProjectOverview>[];
    final completed = <ProjectOverview>[];
    final archived = <ProjectOverview>[];
    for (final overview in overviews) {
      switch (overview.project.status) {
        case ProjectStatus.active:
          active.add(overview);
        case ProjectStatus.completed:
          completed.add(overview);
        case ProjectStatus.archived:
          archived.add(overview);
      }
    }

    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: _SortHint()),
        if (active.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: ProjectSectionHeader(
              title: 'Comparar avance',
              actionLabel: comparisonExpanded ? 'Ocultar' : 'Ver',
              onAction: onToggleComparison,
            ),
          ),
          if (comparisonExpanded)
            SliverToBoxAdapter(
              child: ProjectProgressComparison(overviews: active),
            ),
          const SliverToBoxAdapter(
            child: ProjectSectionHeader(title: 'Activas'),
          ),
          _ProjectCards(
            overviews: active,
            onOpen: onOpen,
            onAportar: onAportar,
          ),
        ],
        if (completed.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: ProjectSectionHeader(title: 'Completadas'),
          ),
          _ProjectCards(
            overviews: completed,
            variant: ProjectCardVariant.completed,
            onOpen: onOpen,
            onAportar: onAportar,
          ),
        ],
        if (archived.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: ProjectSectionHeader(
              title: 'Archivadas (${archived.length})',
              actionLabel: archivedExpanded ? 'Ocultar' : 'Ver',
              onAction: onToggleArchived,
            ),
          ),
          if (archivedExpanded)
            _ProjectCards(
              overviews: archived,
              variant: ProjectCardVariant.archived,
              onOpen: onOpen,
              onAportar: onAportar,
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 96)),
      ],
    );
  }
}

/// SliverList lazy de cards (el orden ya viene resuelto por el provider).
class _ProjectCards extends StatelessWidget {
  const new({
    required this.overviews,
    required this.onOpen,
    required this.onAportar,
    this.variant = ProjectCardVariant.active,
  });

  final List<ProjectOverview> overviews;
  final ValueChanged<int> onOpen;
  final ValueChanged<ProjectOverview> onAportar;
  final ProjectCardVariant variant;

  @override
  Widget build(BuildContext context) {
    return SliverList.builder(
      itemCount: overviews.length,
      itemBuilder: (context, index) {
        final overview = overviews[index];
        final id = overview.project.id;
        return ProjectCard(
          key: ValueKey(id),
          project: overview.project,
          progress: overview.progress,
          progressUnavailable: overview.progressUnavailable,
          variant: variant,
          onTap: () => onOpen(id),
          onQuickAportar: variant == ProjectCardVariant.archived
              ? null
              : () => onAportar(overview),
        );
      },
    );
  }
}

class _SortHint extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
      child: Text(
        'Más cerca de la meta primero',
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Skeleton del primer load: 4 cards falsos (Skeletonizer ignora sus taps).
class _ProjectsLoading extends StatelessWidget {
  const new();

  // Datos de relleno: el shimmer muestra la forma, no el contenido.
  static final _fakeProject = Project(
    id: -1,
    householdId: 0,
    name: 'Meta de ahorro',
    status: ProjectStatus.active,
    createdAt: DateTime(2026),
  );

  static const _fakeProgress = ProjectProgress(
    total: 1200,
    progressPct: 40,
    monthlyAvgRate: 150,
    etaDate: null,
    monthsLeft: null,
    isCompleted: false,
    hasNegativeTotal: false,
    sinceLastContribution: null,
  );

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      child: ListView.builder(
        padding: const EdgeInsetsDirectional.only(top: 8),
        itemCount: 4,
        itemBuilder: (context, index) => ProjectCard(
          project: _fakeProject,
          progress: _fakeProgress,
          onTap: () {},
        ),
      ),
    );
  }
}
