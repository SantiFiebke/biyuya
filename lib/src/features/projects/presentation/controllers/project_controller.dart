import 'dart:async';

import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'project_controller.g.dart';

/// Lista de proyectos del household (todos los status).
@riverpod
class ProjectController extends _$ProjectController with RequestGuard {
  @override
  AsyncValue<List<Project>> build() {
    invalidateRequests();

    ref.listen(isOnlineProvider, (previous, next) {
      if (next.value == true) {
        _kick(retrySync);
      }
    });
    _kick(() => Future.microtask(_reload));
    return const AsyncData([]);
  }

  /// Seam: el trabajo lanzado sin await no puede fallar en silencio. Un flush
  /// con blob corrupto (PendingContributionStore.load → FormatException) cae
  /// acá y se expone como AsyncError en vez de perderse.
  void _kick(Future<void> Function() work) {
    unawaited(
      work().catchError((Object e, StackTrace st) {
        debugPrint('project controller error: $e\n$st');
        if (ref.mounted) {
          state = AsyncError(e, st);
        }
      }),
    );
  }

  /// Recarga la lista desde el servidor.
  Future<void> load() => _reload();

  /// Alias explícito de [load], para pull-to-refresh.
  Future<void> refresh() => _reload();

  Future<void> _reload() async {
    final token = startRequest();
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      _emit(const []);
      return;
    }

    state = const AsyncLoading();
    final result = await ref
        .read(projectRepositoryProvider)
        .getProjects(householdId: householdId);
    if (!ref.mounted || isStale(token)) {
      return;
    }

    result.when<void>(
      _emit,
      (failure) => state = AsyncError(failure, StackTrace.current),
    );
  }

  /// Único punto de salida de la lista.
  void _emit(List<Project> projects) {
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(projects);
  }

  /// Invalida el overview, los detalles por id ya vivos y el reporte de metas
  /// (familia completa: cualquier mes deja de ser válido).
  void _invalidateDerived() {
    ref
      ..invalidate(projectsOverviewProvider)
      ..invalidate(projectByIdProvider)
      ..invalidate(goalsMonthlyReportProvider);
  }

  /// Flushea los aportes pendientes, recarga e invalida derivados.
  Future<void> retrySync() async {
    await ref.read(contributionSyncServiceProvider).flush();
    if (!ref.mounted) {
      return;
    }
    await _reload();
    _invalidateDerived();
  }

  Future<bool> createProject({
    required String name,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async {
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      return false;
    }

    final previous = state.value ?? [];
    state = const AsyncLoading();

    final result = await ref
        .read(projectRepositoryProvider)
        .createProject(
          householdId: householdId,
          name: name,
          icon: icon,
          color: color,
          targetAmount: targetAmount,
          deadline: deadline,
          description: description,
        );
    if (!ref.mounted) {
      // La meta ya se creó en el servidor: reportamos el resultado real en vez
      // de un falso "error al guardar". Sin state ni invalidaciones.
      return await result.when((_) => true, (_) => false);
    }

    return await result.when(
      (created) {
        _emit([created, ...previous]);
        _invalidateDerived();
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  Future<bool> updateProject({
    required int id,
    required String name,
    required ProjectStatus status,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async {
    final previous = state.value ?? [];
    state = const AsyncLoading();

    final result = await ref
        .read(projectRepositoryProvider)
        .updateProject(
          id: id,
          name: name,
          status: status,
          icon: icon,
          color: color,
          targetAmount: targetAmount,
          deadline: deadline,
          description: description,
        );
    if (!ref.mounted) {
      // La actualización ya viajó al servidor: reportamos su resultado real en
      // vez de un falso fallo (cambiar el status de la meta mostraba error con
      // el cambio ya aplicado).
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

  /// Cambia solo el lifecycle conservando el resto de los campos del proyecto.
  Future<bool> changeStatus({
    required int id,
    required ProjectStatus status,
  }) async {
    final current = state.value ?? [];
    final index = current.indexWhere((e) => e.id == id);
    if (index == -1) {
      return false;
    }
    final project = current[index];

    return await updateProject(
      id: project.id,
      name: project.name,
      status: status,
      icon: project.icon,
      color: project.color,
      targetAmount: project.targetAmount,
      deadline: project.deadline,
      description: project.description,
    );
  }
}
