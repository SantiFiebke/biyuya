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
  /// Ventana de undo del borrado diferido
  /// (shortcut: fija; parametrizar cuando un test necesite la ventana corta).
  static const _undoWindow = Duration(seconds: 6);

  bool _isSubmitting = false;

  /// Borrados en ventana de undo: id → timer del commit real. Mientras el id
  /// esté acá la fila no se emite, aunque un reload la traiga de vuelta.
  final Map<int, Timer> _pendingDeletes = {};

  /// Snapshot de cada fila oculta: sirve para restaurarla sin red en
  /// [undoDelete] y para saber si el commit va contra el outbox o el server.
  final Map<int, Income> _pendingDeleteSnapshots = {};

  @override
  AsyncValue<List<Income>> build() {
    // La ventana de undo vive en este notifier: sin keepAlive, una view que
    // sólo hace `ref.read` lo dispone al desmontarse, cancela los timers y el
    // borrado diferido se pierde sin commitear. keepAlive no bloquea
    // invalidate/refresh.
    ref.keepAlive();
    _isSubmitting = false;
    invalidateRequests();

    ref.onDispose(() {
      // Un invalidate (logout) sí dispone la instancia: el timer se cancela y
      // la fila vuelve a aparecer en el próximo build.
      for (final timer in _pendingDeletes.values) {
        timer.cancel();
      }
      _pendingDeletes.clear();
      _pendingDeleteSnapshots.clear();
    });

    // El controller ya no se auto-disposea: sin este listener, un logout/login
    // a otro hogar dejaría los ingresos del hogar anterior en pantalla.
    ref.listen(authSessionControllerProvider, (previous, next) {
      if (next.value?.householdId != previous?.value?.householdId) {
        _kick(_loadIncomes);
      }
    });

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

    // Retiene la lista anterior durante la carga (sin volver al skeleton).
    // ignore: invalid_use_of_internal_member — retener valor previo en AsyncLoading
    state = const AsyncLoading<List<Income>>().copyWithPrevious(state);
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

  /// Single exit point: sets incomes state, never re-showing a row whose
  /// delete is still inside its undo window.
  void _emitIncomes(List<Income> incomes) {
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(_visible(incomes));
  }

  /// Drops incomes whose id is in [_pendingDeletes].
  List<Income> _visible(List<Income> incomes) {
    if (_pendingDeletes.isEmpty) {
      return incomes;
    }
    return incomes.where((e) => !_pendingDeletes.containsKey(e.id)).toList();
  }

  /// Ids ocultos por un borrado diferido todavía no commiteado. La lista
  /// paginada los excluye para que un refresh no haga reaparecer la fila.
  Set<int> get pendingDeleteIds => Set.unmodifiable(_pendingDeletes.keys);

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
  ///
  /// [keepDataOnFailure]: un fallo del reload no pisa con [AsyncError] una
  /// lista que ya tiene datos (restore tras un commit de borrado fallido).
  Future<void> _reloadMerge({bool keepDataOnFailure = false}) async {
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
    result.when((synced) => _merge(synced, pending), (failure) {
      if (keepDataOnFailure && (state.value?.isNotEmpty ?? false)) {
        debugPrint('income reload error: ${failure.message}');
        return;
      }
      _emitLoadFailure(failure, pending);
    });
  }

  /// Single choke point for derived state: report (refrescado sin perder el
  /// mes seleccionado, solo si ya está vivo) + la lista paginada.
  /// La lista se refresca (no se invalida): invalidarla reconstruiría el
  /// controller y `build()` borraría filtros y paginación del usuario.
  void _invalidateDerived() {
    _refreshList();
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

  /// Refresca la lista paginada conservando filtros y paginación. No-op si la
  /// vista lista nunca se montó (`exists` evita crearla).
  void _refreshList() {
    if (!ref.read(incomeListControllerProvider.exists)) {
      return;
    }
    // Fire-and-forget: un fallo de la lista se loguea, no escapa como error.
    unawaited(
      ref.read(incomeListControllerProvider.notifier).refresh().catchError((
        Object e,
        StackTrace st,
      ) {
        debugPrint('income list refresh error: $e\n$st');
      }),
    );
  }

  /// Saca la fila del estado de la lista en este frame: el tile usa
  /// `onDismissed` y un Dismissible despedido no puede seguir en el árbol.
  void _hideInList(int id) {
    if (!ref.read(incomeListControllerProvider.exists)) {
      return;
    }
    ref.read(incomeListControllerProvider.notifier).hideRow(id);
  }

  /// Devuelve la fila a la lista paginada sin red (undo / commit fallido).
  void _restoreInList(Income income) {
    if (!ref.read(incomeListControllerProvider.exists)) {
      return;
    }
    ref.read(incomeListControllerProvider.notifier).restoreRow(income);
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
    // Retiene la lista anterior durante el alta (sin volver al skeleton).
    // ignore: invalid_use_of_internal_member — retener valor previo en AsyncLoading
    state = const AsyncLoading<List<Income>>().copyWithPrevious(state);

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
    // La lista se refresca (no se invalida): invalidarla borraría filtros.
    _refreshList();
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

    // Retiene la lista anterior durante la edición (sin volver al skeleton).
    // ignore: invalid_use_of_internal_member — retener valor previo en AsyncLoading
    state = const AsyncLoading<List<Income>>().copyWithPrevious(state);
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

  /// Borrado diferido: la fila sale del estado (controller y lista paginada) al
  /// instante y el outbox/repo se toca al expirar [_undoWindow]. Devuelve true
  /// cuando la fila quedó oculta.
  Future<bool> deleteIncome({required int id}) async {
    final current = state.value ?? const <Income>[];
    final index = current.indexWhere((e) => e.id == id);
    final snapshot = index == -1 ? null : current[index];

    // Re-borrar el mismo id (o borrar mientras ya estaba oculto) reinicia la
    // ventana en vez de dejar dos timers.
    _pendingDeletes.remove(id)?.cancel();
    _pendingDeleteSnapshots.remove(id);
    if (snapshot != null) {
      _pendingDeleteSnapshots[id] = snapshot;
    }
    _pendingDeletes[id] = Timer(_undoWindow, () {
      unawaited(
        _commitDelete(id).catchError((Object e, StackTrace st) {
          debugPrint('income delete commit error: $e\n$st');
        }),
      );
    });

    _emitIncomes(current);
    _hideInList(id);
    _invalidateDerived();

    // Pending: sale del outbox ya, así el flush no lo sube después de borrado.
    // Si el flush ya lo había leído y subido, [_commitDelete] borra la fila del
    // server por `clientId`.
    final clientId = snapshot?.clientId;
    if (snapshot?.syncStatus == IncomeSyncStatus.pending && clientId != null) {
      await ref.read(pendingIncomeStoreProvider).remove(clientId);
    }
    return true;
  }

  /// Commit real del borrado diferido: outbox para pending, repo para server.
  Future<void> _commitDelete(int id) async {
    _pendingDeletes.remove(id);
    final snapshot = _pendingDeleteSnapshots.remove(id);
    if (!ref.mounted) {
      return;
    }

    if (snapshot?.syncStatus == IncomeSyncStatus.pending) {
      final clientId = snapshot?.clientId;
      final synced = clientId == null ? null : _syncedFor(clientId);
      if (synced == null) {
        // Nunca tocó el server: ya salió del outbox al iniciar el borrado.
        _invalidateDerived();
        return;
      }
      // El flush alcanzó a subirlo: se borra la fila real.
      await _deleteServerRow(synced.id);
      return;
    }

    await _deleteServerRow(id, restore: snapshot);
  }

  /// Fila ya subida (id > 0) con ese `clientId`, si el flush la sincronizó
  /// dentro de la ventana de undo.
  Income? _syncedFor(String clientId) {
    for (final income in state.value ?? const <Income>[]) {
      if (income.id > 0 && income.clientId == clientId) {
        return income;
      }
    }
    return null;
  }

  Future<void> _deleteServerRow(int serverId, {Income? restore}) async {
    final result = await ref
        .read(incomeRepositoryProvider)
        .deleteIncome(id: serverId);
    if (!ref.mounted) {
      return;
    }
    if (result.when((_) => true, (_) => false)) {
      _invalidateDerived();
      return;
    }
    // Fallo: la fila vuelve al estado real; no se propaga como AsyncError de
    // esta lista (el snackbar lo muestra la UI).
    await _restoreAfterFailedCommit(restore);
  }

  /// Restore tras un commit fallido: reinserta el snapshot sin red (merge por
  /// fecha desc) y reintenta el reload sin pisar con [AsyncError] lo visible.
  Future<void> _restoreAfterFailedCommit(Income? restore) async {
    if (restore != null) {
      _emitIncomes(
        mergeIncomesByDateDesc(state.value ?? const <Income>[], [restore]),
      );
      // La lista paginada lo recupera en el mismo frame, sin esperar al reload.
      _restoreInList(restore);
    }
    _refreshList();
    await _reloadMerge(keepDataOnFailure: true);
  }

  /// Cancela la ventana de undo y vuelve a mostrar la fila. No-op si el id ya
  /// no está pendiente de borrado.
  Future<void> undoDelete(int id) async {
    final timer = _pendingDeletes.remove(id);
    if (timer == null) {
      return;
    }
    timer.cancel();
    final snapshot = _pendingDeleteSnapshots.remove(id);
    if (!ref.mounted || snapshot == null) {
      _refreshList();
      return;
    }

    final clientId = snapshot.clientId;
    if (snapshot.syncStatus == IncomeSyncStatus.pending && clientId != null) {
      // Vuelve al outbox: sin esto el próximo reload ya no lo conoce.
      await ref.read(pendingIncomeStoreProvider).add(snapshot);
      if (!ref.mounted) {
        return;
      }
    }
    // Si el flush ya lo subió, la fila real está en pantalla: no duplicarla.
    if (clientId == null || _syncedFor(clientId) == null) {
      _emitIncomes(
        mergeIncomesByDateDesc(state.value ?? const <Income>[], [snapshot]),
      );
      // La fila vuelve a la lista en el mismo frame; el refresh va después.
      _restoreInList(snapshot);
    }
    // La lista la había filtrado al ocultarla: refresca para recuperarla.
    _refreshList();
  }
}
