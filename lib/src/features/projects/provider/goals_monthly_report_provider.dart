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

part 'goals_monthly_report_provider.g.dart';

/// Reporte mensual de metas: filas (proyecto + avance + neto del mes) y el
/// total del mes.
class GoalsMonthlyReport extends Equatable {
  const GoalsMonthlyReport({
    required this.year,
    required this.month,
    required this.totalThisMonth,
    required this.rows,
    required this.isCurrentMonth,
    required this.hasMovementThisMonth,
  });

  final int year;
  final int month;

  /// Σ `amountThisMonth` de las filas (con signo, puede ser negativa).
  final double totalThisMonth;
  final List<GoalMonthRow> rows;

  /// [year]/[month] es el mes en curso (`DateTime.now()` al cargar).
  final bool isCurrentMonth;

  /// Hubo al menos un aporte (o retiro) en [year]/[month] — el mes del reporte,
  /// no el mes en curso. Un +100 y un −100 netos a 0 siguen siendo movimiento.
  final bool hasMovementThisMonth;

  @override
  List<Object?> get props => [
    year,
    month,
    totalThisMonth,
    rows,
    isCurrentMonth,
    hasMovementThisMonth,
  ];
}

/// Un proyecto no archivado con su snapshot de avance y lo movido en el mes.
class GoalMonthRow extends Equatable {
  const GoalMonthRow({
    required this.project,
    required this.progress,
    required this.amountThisMonth,
  });

  final Project project;
  final ProjectProgress progress;

  /// Σ con signo de los aportes del proyecto en `year`/`month` (puede ser
  /// negativa).
  final double amountThisMonth;

  @override
  List<Object?> get props => [project, progress, amountThisMonth];
}

/// Reporte de metas de un mes/año: proyectos activos y completados (los
/// archivados no entran) con su neto del mes.
///
/// Mismo acceso a datos que `projectsOverview`: proyectos + aportes del
/// household + outbox de aportes pendientes (solo de proyectos existentes).
/// Cualquier query caída lanza [StateError] → `AsyncError` (la sección muestra
/// un ErrorView con reintento; no se inventan ceros).
@riverpod
Future<GoalsMonthlyReport> goalsMonthlyReport(
  Ref ref, {
  required int year,
  required int month,
}) async {
  final now = DateTime.now();
  final isCurrentMonth = year == now.year && month == now.month;

  final householdId = ref
      .watch(authSessionControllerProvider)
      .value
      ?.householdIdValue;
  if (householdId == null) {
    return GoalsMonthlyReport(
      year: year,
      month: month,
      totalThisMonth: 0,
      rows: const <GoalMonthRow>[],
      isCurrentMonth: isCurrentMonth,
      hasMovementThisMonth: false,
    );
  }

  final repository = ref.watch(projectRepositoryProvider);
  final pendingStore = ref.watch(pendingContributionStoreProvider);

  final projects = (await repository.getProjects(
    householdId: householdId,
  )).when((data) => data, (failure) => throw StateError(failure.message));
  final contributions = (await repository.getContributions(
    householdId: householdId,
  )).when((data) => data, (failure) => throw StateError(failure.message));

  final byProject = <int, List<ProjectContribution>>{};
  for (final contribution in contributions) {
    byProject.putIfAbsent(contribution.projectId, () => []).add(contribution);
  }

  // Aportes capturados offline: solo cuentan si el proyecto existe remotamente.
  // Dedupe por clientId: un pendiente ya sincronizado no se suma 2×.
  final projectIds = {for (final project in projects) project.id};
  final pendingByProject = <int, List<ProjectContribution>>{};
  for (final contribution in await pendingStore.load()) {
    if (!projectIds.contains(contribution.projectId)) {
      continue;
    }
    pendingByProject
        .putIfAbsent(contribution.projectId, () => [])
        .add(contribution);
  }
  for (final entry in pendingByProject.entries) {
    byProject[entry.key] = mergeContributions(
      byProject[entry.key] ?? const <ProjectContribution>[],
      entry.value,
    );
  }

  final rows =
      [
        for (final project in projects)
          if (project.status != ProjectStatus.archived)
            _rowFor(
              project: project,
              contributions:
                  byProject[project.id] ?? const <ProjectContribution>[],
              year: year,
              month: month,
            ),
      ]..sort(
        (a, b) => compareProjectPriority(
          projectA: a.project,
          pctA: a.progress.progressPct,
          projectB: b.project,
          pctB: b.progress.progressPct,
        ),
      );

  final totalThisMonth = rows.fold<double>(
    0,
    (sum, row) => sum + row.amountThisMonth,
  );

  // Cualquier movimiento del mes (también de proyectos archivados y aportes
  // pendientes): un neto 0 no significa "sin aportes".
  final hasMovementThisMonth = byProject.values.any(
    (contributions) => contributions.any(
      (contribution) =>
          contribution.date.year == year && contribution.date.month == month,
    ),
  );

  return GoalsMonthlyReport(
    year: year,
    month: month,
    totalThisMonth: totalThisMonth,
    rows: rows,
    isCurrentMonth: isCurrentMonth,
    hasMovementThisMonth: hasMovementThisMonth,
  );
}

GoalMonthRow _rowFor({
  required Project project,
  required List<ProjectContribution> contributions,
  required int year,
  required int month,
}) {
  final amountThisMonth = contributions.fold<double>(
    0,
    (sum, contribution) =>
        contribution.date.year == year && contribution.date.month == month
        ? sum + contribution.amount
        : sum,
  );
  return GoalMonthRow(
    project: project,
    progress: computeProjectProgress(
      project: project,
      contributions: contributions,
    ),
    amountThisMonth: amountThisMonth,
  );
}
