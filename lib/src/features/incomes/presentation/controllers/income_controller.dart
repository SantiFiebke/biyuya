import 'dart:async';

import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/income_merge.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_list_controller.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'income_controller.g.dart';

@riverpod
class IncomeController extends _$IncomeController with RequestGuard {
  bool _isSubmitting = false;

  @override
  AsyncValue<List<Income>> build() {
    _isSubmitting = false;
    invalidateRequests();

    ref.listen(isOnlineProvider, (previous, next) {
      if (next.value == true) {
        _kick(retrySync);
      }
    });
    _kick(() => Future.microtask(_loadIncomes));
    return const AsyncData([]);
  }

  /// Seam: el trabajo lanzado sin await no puede fallar en silencio (p. ej.
  /// `PendingIncomeStore.load` → `jsonDecode`). Con datos ya visibles solo se
  /// loguea: un fallo de sync no debe borrar la lista que el usuario ve.
  void _kick(Future<void> Function() work) {
    unawaited(
      work().catchError((Object e, StackTrace st) {
        debugPrint('income controller error: $e\n$st');
        if (ref.mounted && (state.value?.isEmpty ?? true)) {
          state = AsyncError(e, st);
        }
      }),
    );
  }

  /// Default load: current month only.
  Future<void> _loadIncomes() {
    final now = DateTime.now();
    return loadIncomesByMonth(year: now.year, month: now.month);
  }

  Future<void> loadIncomesByMonth({
    required int year,
    required int month,
  }) async {
    final token = startRequest();
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      _emitIncomes(const []);
      return;
    }

    final pending = await ref.read(pendingIncomeStoreProvider).load();
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }

    state = const AsyncLoading();
    final repository = ref.read(incomeRepositoryProvider);
    final result = await repository.getIncomesByMonth(
      householdId: householdId,
      year: year,
      month: month,
    );
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }
    result.when(
      (synced) => _merge(synced, pending),
      (failure) => _emitLoadFailure(failure, pending),
    );
  }

  String? get _userUuid {
    return ref.read(authSessionControllerProvider).value?.id;
  }

  /// Single exit point: sets incomes state.
  void _emitIncomes(List<Income> incomes) {
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(incomes);
  }

  /// Single failure exit point for load/reload paths: keep pending incomes
  /// visible when present, otherwise surface the error.
  void _emitLoadFailure(Object failure, List<Income> pending) {
    if (pending.isNotEmpty) {
      _emitIncomes(pending);
    } else {
      if (!ref.mounted) {
        return;
      }
      state = AsyncError(failure, StackTrace.current);
    }
  }

  /// Merges synced + pending via [mergeIncomesByDateDesc] and emits them.
  void _merge(List<Income> synced, List<Income> pending) {
    _emitIncomes(mergeIncomesByDateDesc(synced, pending));
  }

  /// Reloads the outbox, refreshes the current-month network list and
  /// re-merges. Keeps the previous state visible instead of flashing loading.
  Future<void> _reloadMerge() async {
    final token = startRequest();
    final pending = await ref.read(pendingIncomeStoreProvider).load();
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      _emitIncomes(pending);
      return;
    }

    final now = DateTime.now();
    final result = await ref
        .read(incomeRepositoryProvider)
        .getIncomesByMonth(
          householdId: householdId,
          year: now.year,
          month: now.month,
        );
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }
    result.when(
      (synced) => _merge(synced, pending),
      (failure) => _emitLoadFailure(failure, pending),
    );
  }

  /// Single choke point for derived state: report (refrescado sin perder el
  /// mes seleccionado, solo si ya está vivo) + la lista paginada.
  void _invalidateDerived() {
    ref.invalidate(incomeListControllerProvider);
    // ref.exists: leer `.notifier` crearía el provider. Crear el reporte en el
    // arranque competiría con su build() y quedaría atascado en AsyncLoading.
    if (ref.read(reportControllerProvider.exists)) {
      // Fallo del reporte no toca el estado de ingresos: se loguea, no se
      // propaga como AsyncError de esta lista.
      unawaited(
        ref.read(reportControllerProvider.notifier).refresh().catchError((
          Object e,
          StackTrace st,
        ) {
          debugPrint('income report refresh error: $e\n$st');
        }),
      );
    }
  }

  /// Flushes the outbox, refreshes state and reports.
  Future<void> retrySync() async {
    await ref.read(incomeSyncServiceProvider).flush();
    await _reloadMerge();
    _invalidateDerived();
  }

  Future<bool> createIncome({
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    final session = ref.read(authSessionControllerProvider);
    final householdId = session.value?.householdIdValue;
    final userUuid = _userUuid;

    if (householdId == null || userUuid == null) {
      return false;
    }

    final previous = state.value ?? [];
    state = const AsyncLoading();

    final clientId = const Uuid().v4();
    final pendingIncome = Income.pending(
      amount: amount,
      date: date,
      householdId: householdId,
      categoryId: categoryId,
      clientId: clientId,
      description: description,
      userUuid: userUuid,
      userName: session.value?.name,
    );

    await ref.read(pendingIncomeStoreProvider).add(pendingIncome);
    if (!ref.mounted) {
      return false;
    }
    _emitIncomes([pendingIncome, ...previous]);
    ref.invalidate(incomeListControllerProvider);
    _kick(retrySync);
    return true;
  }

  Future<bool> discardPending(String clientId) async {
    await ref.read(pendingIncomeStoreProvider).remove(clientId);
    if (!ref.mounted) {
      return false;
    }
    await _reloadMerge();
    if (!ref.mounted) {
      return false;
    }
    _invalidateDerived();
    return true;
  }

  Future<bool> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    final previous = state.value ?? [];
    final existingIndex = previous.indexWhere((e) => e.id == id);
    if (existingIndex != -1 &&
        previous[existingIndex].syncStatus == IncomeSyncStatus.pending) {
      return false;
    }

    state = const AsyncLoading();
    final repository = ref.read(incomeRepositoryProvider);
    final result = await repository.updateIncome(
      id: id,
      amount: amount,
      date: date,
      description: description,
      categoryId: categoryId,
    );
    if (!ref.mounted) {
      return false;
    }

    return await result.when(
      (updated) {
        final next = List.of(previous);
        final index = next.indexWhere((e) => e.id == id);
        if (index != -1) {
          next[index] = updated;
        }
        _emitIncomes(next);
        _invalidateDerived();
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  /// Submits a new or updated income.
  /// Returns true on success, false on error.
  Future<bool> submitIncome({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async {
    if (_isSubmitting) {
      return false;
    }
    _isSubmitting = true;
    try {
      if (incomeId != null) {
        return await updateIncome(
          id: incomeId,
          amount: amount,
          date: date,
          description: description,
          categoryId: categoryId,
        );
      }
      return await createIncome(
        amount: amount,
        date: date,
        description: description,
        categoryId: categoryId,
      );
    } finally {
      _isSubmitting = false;
    }
  }

  Future<bool> deleteIncome({required int id}) async {
    final previous = state.value ?? [];
    final index = previous.indexWhere((e) => e.id == id);

    // Pending income never hit the server: just drop it from the outbox.
    if (index != -1 && previous[index].syncStatus == IncomeSyncStatus.pending) {
      final clientId = previous[index].clientId;
      if (clientId != null) {
        return await discardPending(clientId);
      }
      _emitIncomes(previous.where((e) => e.id != id).toList());
      _invalidateDerived();
      return true;
    }

    state = const AsyncLoading();
    final repository = ref.read(incomeRepositoryProvider);
    final result = await repository.deleteIncome(id: id);
    if (!ref.mounted) {
      return false;
    }

    return await result.when(
      (_) {
        final remaining = previous.where((e) => e.id != id).toList();
        _emitIncomes(remaining);
        _invalidateDerived();
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }
}
