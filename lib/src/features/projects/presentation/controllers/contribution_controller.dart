import 'dart:async';

import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'contribution_controller.g.dart';

/// Aportes de un proyecto: remoto + outbox, con captura offline.
@riverpod
class ContributionController extends _$ContributionController
    with RequestGuard {
  /// Argumento del family, guardado en [build] para usar en los métodos.
  int _projectId = 0;

  @override
  AsyncValue<List<ProjectContribution>> build({required int projectId}) {
    _projectId = projectId;
    invalidateRequests();

    ref.listen(isOnlineProvider, (previous, next) {
      if (next.value == true) {
        _kick(retrySync);
      }
    });
    _kick(_flushPendingThenReload);
    return const AsyncData([]);
  }

  /// Seam: el trabajo lanzado sin await no puede fallar en silencio. Un flush
  /// con blob corrupto (PendingContributionStore.load → FormatException) cae
  /// acá y se expone como AsyncError en vez de perderse.
  void _kick(Future<void> Function() work) {
    unawaited(
      work().catchError((Object e, StackTrace st) {
        debugPrint('contribution controller error: $e\n$st');
        if (ref.mounted) {
          state = AsyncError(e, st);
        }
      }),
    );
  }

  /// Recarga remoto + outbox.
  Future<void> load() => _reload();

  /// Alias explícito de [load], para pull-to-refresh.
  Future<void> refresh() => _reload();

  Future<void> _reload() async {
    final token = startRequest();
    final pending = await ref.read(pendingContributionStoreProvider).load();
    if (!ref.mounted || isStale(token)) {
      return;
    }
    final pendingForProject = pending
        .where((contribution) => contribution.projectId == _projectId)
        .toList();

    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      _emit(pendingForProject);
      return;
    }

    state = const AsyncLoading();
    final result = await ref
        .read(projectRepositoryProvider)
        .getContributions(householdId: householdId, projectId: _projectId);
    if (!ref.mounted || isStale(token)) {
      return;
    }

    result.when<void>(
      (synced) =>
          _emit(mergeContributionsByDateDesc(synced, pendingForProject)),
      (failure) => _emitFailure(failure, pendingForProject),
    );
  }

  /// Cold start: flushea el outbox antes de recargar, así un aporte capturado
  /// offline (o huérfano de un controller que murió a mitad del submit, ver
  /// [createContribution]) se sincroniza sin depender de un cambio de
  /// conectividad; el flush es no-op si no hay pendientes.
  Future<void> _flushPendingThenReload() async {
    final pending = await ref.read(pendingContributionStoreProvider).load();
    if (!ref.mounted) {
      return;
    }
    if (pending.isNotEmpty) {
      await ref.read(contributionSyncServiceProvider).flush();
      if (!ref.mounted) {
        return;
      }
    }
    await _reload();
  }

  /// Único punto de salida de la lista.
  void _emit(List<ProjectContribution> contributions) {
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(contributions);
  }

  /// Fallo de carga: conserva los pendientes si hay, si no expone el error.
  void _emitFailure(Object failure, List<ProjectContribution> pending) {
    if (pending.isNotEmpty) {
      _emit(pending);
      return;
    }
    if (!ref.mounted) {
      return;
    }
    state = AsyncError(failure, StackTrace.current);
  }

  /// Invalida el overview, la lista de aportes del proyecto, el detalle por id
  /// y el reporte de metas (familia completa: cualquier mes deja de ser válido).
  void _invalidateDerived() {
    ref
      ..invalidate(projectsOverviewProvider)
      ..invalidate(projectByIdProvider(id: _projectId))
      ..invalidate(projectContributionsProvider(projectId: _projectId))
      ..invalidate(goalsMonthlyReportProvider);
  }

  /// Flushea el outbox, recarga e invalida derivados.
  Future<void> retrySync() async {
    final summary = await ref.read(contributionSyncServiceProvider).flush();
    // Sin esto un fallo real de PostgREST se descarta en silencio: el ítem
    // queda en cola y el usuario ve un aporte "pendiente" eterno.
    if (summary.failed > 0) {
      debugPrint('contribution sync failed: ${summary.errors}');
    }
    if (!ref.mounted) {
      return;
    }
    await _reload();
    _invalidateDerived();
  }

  Future<bool> createContribution({
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async {
    final session = ref.read(authSessionControllerProvider);
    final householdId = session.value?.householdIdValue;
    final userUuid = session.value?.id;
    if (householdId == null || userUuid == null) {
      return false;
    }

    final previous = state.value ?? [];
    state = const AsyncLoading();

    final clientId = const Uuid().v4();
    final pending = ProjectContribution.pending(
      amount: amount,
      date: date,
      householdId: householdId,
      projectId: _projectId,
      clientId: clientId,
      description: description,
      incomeId: incomeId,
      userUuid: userUuid,
      userName: session.value?.name,
    );

    // Capturado ANTES del await: si el controller se autoDisposea a mitad,
    // `ref.read` ya no es usable, pero el servicio sí flushea el pendiente.
    final syncService = ref.read(contributionSyncServiceProvider);
    await ref.read(pendingContributionStoreProvider).add(pending);
    if (!ref.mounted) {
      // El aporte ya está persistido en el outbox: devolver false acá mostraba
      // "No se pudo guardar" con el movimiento guardado. Flusheamos con el
      // servicio capturado para que el pendiente no quede huérfano y
      // reportamos éxito.
      unawaited(
        syncService
            .flush()
            .then((summary) {
              if (summary.failed > 0) {
                debugPrint('contribution sync failed: ${summary.errors}');
              }
            })
            .catchError((Object e, StackTrace st) {
              debugPrint('contribution orphan flush error: $e\n$st');
            }),
      );
      return true;
    }
    _emit([pending, ...previous]);
    _invalidateDerived();
    _kick(retrySync);
    return true;
  }

  Future<bool> updateContribution({
    required int id,
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async {
    final previous = state.value ?? [];
    final existingIndex = previous.indexWhere((e) => e.id == id);
    // Un aporte pendiente todavía no existe en el servidor.
    if (existingIndex != -1 &&
        previous[existingIndex].syncStatus == ContributionSyncStatus.pending) {
      return false;
    }

    state = const AsyncLoading();
    final result = await ref
        .read(projectRepositoryProvider)
        .updateContribution(
          id: id,
          amount: amount,
          date: date,
          description: description,
          incomeId: incomeId,
        );
    if (!ref.mounted) {
      // La mutación ya viajó al servidor y no se puede deshacer: reportamos su
      // resultado real en vez de un falso "no se pudo guardar". Sin state ni
      // invalidaciones: el controller ya murió.
      return await result.when((_) => true, (_) => false);
    }

    return await result.when(
      (updated) {
        final next = List.of(previous);
        final index = next.indexWhere((e) => e.id == id);
        if (index != -1) {
          next[index] = updated;
        }
        _emit(next);
        _invalidateDerived();
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  Future<bool> deleteContribution({required int id}) async {
    final previous = state.value ?? [];
    final index = previous.indexWhere((e) => e.id == id);

    // Aporte pendiente: nunca llegó al servidor, solo se saca del outbox.
    if (index != -1 &&
        previous[index].syncStatus == ContributionSyncStatus.pending) {
      final clientId = previous[index].clientId;
      if (clientId == null) {
        _emit(previous.where((e) => e.id != id).toList());
        _invalidateDerived();
        return true;
      }
      return await _discardPending(clientId);
    }

    state = const AsyncLoading();
    final result = await ref
        .read(projectRepositoryProvider)
        .deleteContribution(id: id);
    if (!ref.mounted) {
      // El borrado ya viajó al servidor: reportamos el resultado real en vez de
      // un falso "no se pudo eliminar".
      return await result.when((_) => true, (_) => false);
    }

    return await result.when(
      (_) {
        _emit(previous.where((e) => e.id != id).toList());
        _invalidateDerived();
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  Future<bool> _discardPending(String clientId) async {
    await ref.read(pendingContributionStoreProvider).remove(clientId);
    if (!ref.mounted) {
      // Ya salió del outbox: no hay nada que deshacer, es un descarte exitoso.
      return true;
    }
    await _reload();
    if (!ref.mounted) {
      return true;
    }
    _invalidateDerived();
    return true;
  }
}
