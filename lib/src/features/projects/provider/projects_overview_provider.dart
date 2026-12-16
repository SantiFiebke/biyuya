import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';
import 'package:biyuya/src/features/projects/domain/utils/project_math.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:equatable/equatable.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'projects_overview_provider.g.dart';

/// Proyecto + su snapshot de avance, listo para la UI.
class ProjectOverview extends Equatable {
  const ProjectOverview({
    required this.project,
    required this.progress,
    this.progressUnavailable = false,
  });

  final Project project;
  final ProjectProgress progress;

  /// Los aportes no cargaron: `progress` queda en cero y la UI muestra '—'.
  final bool progressUnavailable;

  @override
  List<Object?> get props => [project, progress, progressUnavailable];
}

/// Todos los proyectos del household con su progreso, en 2 queries
/// (proyectos + todos los aportes del household) + el outbox de aportes
/// pendientes (offline), mergeado por proyecto.
///
/// Aportes caídos: el overview igual se muestra, pero cada entrada vuelve con
/// `progressUnavailable: true` y progreso en cero (la UI muestra '—').
///
/// Orden estable de salida: activos primero (progressPct descendente, los sin
/// target al final, empate por `createdAt` descendente), después completados y
/// al final archivados. La UI decide si agrupa por secciones; el orden dentro
/// de cada estado ya viene resuelto acá.
@riverpod
Future<List<ProjectOverview>> projectsOverview(Ref ref) async {
  final householdId = ref
      .watch(authSessionControllerProvider)
      .value
      ?.householdIdValue;
  if (householdId == null) {
    return const <ProjectOverview>[];
  }

  final repository = ref.watch(projectRepositoryProvider);
  final pendingStore = ref.watch(pendingContributionStoreProvider);

  final projectsFuture = repository.getProjects(householdId: householdId);
  final contributionsFuture = repository.getContributions(
    householdId: householdId,
  );

  final (projectsResult, contributionsResult) = await (
    projectsFuture,
    contributionsFuture,
  ).wait;

  final projects = projectsResult.when(
    (data) => data,
    (failure) => throw StateError(failure.toString()),
  );

  // Aportes caídos: el overview igual se muestra, sin inventar avance.
  final (contributions, contributionsFailed) = contributionsResult.when(
    (data) => (data, false),
    (_) => (const <ProjectContribution>[], true),
  );
  final pendingContributions = await pendingStore.load();

  final byProject = <int, List<ProjectContribution>>{};
  for (final contribution in contributions) {
    byProject.putIfAbsent(contribution.projectId, () => []).add(contribution);
  }

  // Aportes capturados offline: solo cuentan si el proyecto existe remotamente.
  final projectIds = {for (final project in projects) project.id};
  final pendingByProject = <int, List<ProjectContribution>>{};
  for (final contribution in pendingContributions) {
    if (!projectIds.contains(contribution.projectId)) {
      continue;
    }
    pendingByProject
        .putIfAbsent(contribution.projectId, () => [])
        .add(contribution);
  }

  final overviews = [
    for (final project in projects)
      ProjectOverview(
        project: project,
        progressUnavailable: contributionsFailed,
        progress: computeProjectProgress(
          project: project,
          // computeProjectProgress solo suma y busca min/max de fechas: no
          // hace falta ordenar acá (el detalle sí ordena para mostrar).
          contributions: contributionsFailed
              ? const <ProjectContribution>[]
              // Dedupe por clientId: un pendiente ya sincronizado no se suma 2×.
              : mergeContributions(
                  byProject[project.id] ?? const <ProjectContribution>[],
                  pendingByProject[project.id] ?? const <ProjectContribution>[],
                ),
        ),
      ),
  ];

  return overviews..sort(
    (a, b) => compareProjectPriority(
      projectA: a.project,
      pctA: a.progress.progressPct,
      projectB: b.project,
      pctB: b.progress.progressPct,
    ),
  );
}
