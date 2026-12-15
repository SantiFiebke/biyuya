import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'project_contributions_provider.g.dart';

// ponytail: el detalle lee por provider y la hoja por controller; dos lecturas
// del mismo query. Unificar en F3.

/// Aportes sincronizados + pendientes (outbox) sin duplicar: un pendiente que
/// ya viajó al servidor pero sigue en el outbox (mismo `clientId`) se cuenta
/// una sola vez y gana la versión pendiente. Copia primero para no mutar las
/// listas de entrada.
List<ProjectContribution> mergeContributions(
  List<ProjectContribution> synced,
  List<ProjectContribution> pending,
) {
  final pendingClientIds = {
    for (final contribution in pending)
      if (contribution.clientId != null) contribution.clientId,
  };
  return [
    for (final contribution in synced)
      if (!pendingClientIds.contains(contribution.clientId)) contribution,
    ...pending,
  ];
}

/// [mergeContributions] ordenado por fecha descendente.
List<ProjectContribution> mergeContributionsByDateDesc(
  List<ProjectContribution> synced,
  List<ProjectContribution> pending,
) =>
    mergeContributions(synced, pending)
      ..sort((a, b) => b.date.compareTo(a.date));

/// Aportes de un proyecto: remoto + pendientes del outbox.
///
/// Offline: un fallo de red con pendientes muestra solo el outbox; sin
/// pendientes se propaga el fallo (`AsyncError` + retry en el detalle).
@riverpod
Future<List<ProjectContribution>> projectContributions(
  Ref ref, {
  required int projectId,
}) async {
  final householdId = ref
      .watch(authSessionControllerProvider)
      .value
      ?.householdIdValue;
  if (householdId == null) {
    return const <ProjectContribution>[];
  }

  final pendingStore = ref.watch(pendingContributionStoreProvider);
  final repository = ref.watch(projectRepositoryProvider);

  final pending = await pendingStore.load();
  final pendingForProject = pending
      .where((contribution) => contribution.projectId == projectId)
      .toList();

  final result = await repository.getContributions(
    householdId: householdId,
    projectId: projectId,
  );

  return result.when<List<ProjectContribution>>(
    (synced) => mergeContributionsByDateDesc(synced, pendingForProject),
    // Mismo patrón que projectByIdProvider: sin pendientes que mostrar, el
    // fallo remoto se re-lanza para que el detalle muestre ErrorView + retry.
    (failure) => pendingForProject.isEmpty
        ? throw StateError(failure.message)
        : pendingForProject,
  );
}
