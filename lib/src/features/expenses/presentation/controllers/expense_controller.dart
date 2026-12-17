import 'dart:async';

import 'package:biyuya/src/core/constants/app_constants.dart';
import 'package:biyuya/src/core/data/widget_daily_total_sync.dart';
import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_merge.dart';
import 'package:biyuya/src/features/expenses/domain/expense_totals.dart';
import 'package:biyuya/src/features/expenses/domain/services/featured_categories_calculator.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_list_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:biyuya/src/features/expenses/provider/expense_sync_providers.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:logger/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'expense_controller.g.dart';

final _log = Logger(printer: PrettyPrinter(methodCount: 0));

@riverpod
class ExpenseController extends _$ExpenseController with RequestGuard {
  bool _isSubmitting = false;

  /// Borrados con ventana de undo abierta: id del gasto -> timer del commit.
  final Map<int, Timer> _pendingDeletes = <int, Timer>{};

  /// Snapshot de cada gasto oculto, para restaurarlo sin red en [undoDelete].
  final Map<int, Expense> _pendingDeleteSnapshots = <int, Expense>{};

  @override
  AsyncValue<List<Expense>> build() {
    // La ventana de undo vive en este notifier: sin keepAlive, una view que
    // sólo hace `ref.read` lo dispone al desmontarse, cancela los timers y el
    // borrado diferido se pierde sin commitear. keepAlive no bloquea
    // invalidate/refresh (logout sigue limpiando el estado).
    ref.keepAlive();
    // ponytail: reset submit guard — notifier instance survives invalidate,
    // so a logout mid-submit must not leave _isSubmitting stuck true.
    _isSubmitting = false;
    invalidateRequests();
    // Un invalidate (logout) sí dispone la instancia: ahí se cancelan los
    // timers y los snapshots, y los borrados diferidos abiertos se pierden sin
    // commitear.
    ref.onDispose(() {
      for (final timer in _pendingDeletes.values) {
        timer.cancel();
      }
      _pendingDeletes.clear();
      _pendingDeleteSnapshots.clear();
    });

    ref.listen(isOnlineProvider, (previous, next) {
      if (next.value == true) {
        unawaited(retrySync());
      }
    });
    // Cold start: categories may still be loading when expenses are emitted,
    // so re-sync featured chips once they arrive.
    ref.listen<AsyncValue<List<Category>>>(categoryControllerProvider, (
      previous,
      next,
    ) {
      if (next.value == null) {
        return;
      }
      _syncFeaturedCategories(state.value ?? const <Expense>[]);
    });
    unawaited(
      Future.microtask(() async {
        try {
          await _loadExpenses();
        } on Object catch (error, stackTrace) {
          _log.w('Expenses load failed', error: error, stackTrace: stackTrace);
        }
      }),
    );
    return const AsyncLoading();
  }

  /// Default load: current month only — monthly total, recent entries and
  /// today's total for home, plus the current month for debt settlement.
  /// Full history is deliberately not fetched here.
  Future<void> _loadExpenses() {
    final now = DateTime.now();
    return loadExpensesByMonth(year: now.year, month: now.month);
  }

  Future<void> loadExpensesByMonth({
    required int year,
    required int month,
  }) async {
    if (!ref.mounted) {
      return;
    }
    final token = startRequest();
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      _emitExpenses(const []);
      return;
    }

    final repository = ref.read(expenseRepositoryProvider);
    // Start network immediately so cache/pending reads overlap with it.
    final networkFuture = repository.getExpensesByMonth(
      householdId: householdId,
      year: year,
      month: month,
    );
    final cached = await const ExpenseMonthCache().load(
      householdId: householdId,
      year: year,
      month: month,
    );
    if (!ref.mounted) {
      return;
    }
    final pending = await ref.read(pendingExpenseStoreProvider).load();
    if (!ref.mounted || isStale(token)) {
      return;
    }

    final hasCache = cached != null;
    if (hasCache) {
      _emitExpenses(mergeExpensesByDateDesc(cached, pending));
    } else {
      state = const AsyncLoading();
    }

    final result = await networkFuture;
    if (!ref.mounted || isStale(token)) {
      return;
    }
    result.when(
      (synced) => _merge(synced, pending),
      // Keep cached+pending visible instead of replacing with an empty error.
      (failure) {
        if (!hasCache) {
          _emitLoadFailure(failure, pending);
        }
      },
    );
  }

  String? get _userUuid {
    return ref.read(authSessionControllerProvider).value?.id;
  }

  /// Single exit point: sets expenses state and syncs widget total.
  void _emitExpenses(List<Expense> expenses) {
    if (!ref.mounted) {
      return;
    }
    final visible = _visible(expenses);
    state = AsyncData(visible);
    final now = DateTime.now();
    final categories =
        ref.read(categoryControllerProvider).value ?? const <Category>[];
    final todayTotal = sumCountableExpenses(
      visible.where(
        (e) =>
            e.date.year == now.year &&
            e.date.month == now.month &&
            e.date.day == now.day,
      ),
      excludedCategoryIds(categories),
    );
    unawaited(WidgetDailyTotalSync.syncTotal(todayTotal));

    _syncFeaturedCategories(visible);
  }

  /// Filtra los ids con borrado diferido abierto: ninguna emisión (reload,
  /// retrySync, merge) debe hacer reaparecer la fila durante la ventana.
  List<Expense> _visible(List<Expense> expenses) {
    if (_pendingDeletes.isEmpty) {
      return expenses;
    }
    return expenses.where((e) => !_pendingDeletes.containsKey(e.id)).toList();
  }

  /// Gasto oculto por un borrado diferido todavía no commiteado.
  bool isPendingDelete(int id) => _pendingDeletes.containsKey(id);

  /// Ids ocultos por un borrado diferido todavía no commiteado. La lista
  /// paginada los excluye para que un refresh no haga reaparecer la fila.
  Set<int> get pendingDeleteIds => Set.unmodifiable(_pendingDeletes.keys);

  /// Resolves the featured category chips from [expenses] and the currently
  /// loaded categories, then pushes them to the widget. Safe to call when
  /// categories are still loading (falls back to an empty list).
  void _syncFeaturedCategories(List<Expense> expenses) {
    final ids = topCategoryIdsLastWeek(
      expenses,
      DateTime.now(),
      // Explicit limit keeps the featured count visible at the call site.
      // ignore: avoid_redundant_argument_values
      limit: kFeaturedCategoryCount,
    );
    final categories =
        ref.read(categoryControllerProvider).value ?? const <Category>[];
    final byId = {for (final category in categories) category.id: category};
    final resolved = ids.map((id) => byId[id]).whereType<Category>().toList();
    // Fewer than 2 categories with recent activity: fall back to the first
    // loaded categories so the widget always has something to show.
    final featured = resolved.length < 2
        ? categories.take(kFeaturedCategoryCount).toList()
        : resolved;
    unawaited(WidgetDailyTotalSync.syncFeaturedCategories(featured));
  }

  /// Single failure exit point for load/reload paths: keep pending expenses
  /// visible when present, otherwise surface the error.
  void _emitLoadFailure(Object failure, List<Expense> pending) {
    if (pending.isNotEmpty) {
      _emitExpenses(pending);
    } else {
      if (!ref.mounted) {
        return;
      }
      state = AsyncError(failure, StackTrace.current);
    }
  }

  /// Merges synced + pending via [mergeExpensesByDateDesc] and emits them.
  void _merge(List<Expense> synced, List<Expense> pending) {
    _emitExpenses(mergeExpensesByDateDesc(synced, pending));
  }

  /// Reloads the outbox, refreshes the current-month network list and
  /// re-merges. Keeps the previous state visible instead of flashing loading.
  ///
  /// Con [keepDataOnFailure] un fallo de red no pisa el estado ya visible (lo
  /// reinsertado tras un commit fallido, p.ej.): el reload queda best-effort.
  Future<void> _reloadMerge({bool keepDataOnFailure = false}) async {
    final token = startRequest();
    final pending = await ref.read(pendingExpenseStoreProvider).load();
    if (!ref.mounted || isStale(token)) {
      return;
    }
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      _emitExpenses(pending);
      return;
    }

    final now = DateTime.now();
    final result = await ref
        .read(expenseRepositoryProvider)
        .getExpensesByMonth(
          householdId: householdId,
          year: now.year,
          month: now.month,
        );
    if (!ref.mounted || isStale(token)) {
      return;
    }
    result.when((synced) => _merge(synced, pending), (failure) {
      if (keepDataOnFailure && state.hasValue) {
        return;
      }
      _emitLoadFailure(failure, pending);
    });
  }

  /// Single choke point for derived state: report (refrescado sin perder el
  /// mes seleccionado, solo si ya está vivo) + la lista paginada.
  /// La lista se refresca (no se invalida): invalidar reconstruiría el
  /// controller y `build()` borraría filtros y paginación del usuario.
  void _invalidateDerived() {
    _refreshExpenseList();
    // ref.exists: leer `.notifier` crearía el provider. Crear el reporte en el
    // arranque (retrySync via listener de conectividad) hacía que su refresh()
    // compitiera con build() y quedara atascado en AsyncLoading.
    if (ref.read(reportControllerProvider.exists)) {
      unawaited(
        ref.read(reportControllerProvider.notifier).refresh()
        // Fire-and-forget: un fallo del reporte no debe escapar como error
        // no manejado fuera de `Result`.
        .catchError((Object error, StackTrace stackTrace) {
          _log.w('Report refresh failed', error: error, stackTrace: stackTrace);
        }),
      );
    }
  }

  /// Refresca la lista paginada conservando filtros y paginación.
  /// No-op si la vista lista nunca se montó (`exists` evita crearla).
  void _refreshExpenseList() {
    if (!ref.read(expenseListControllerProvider.exists)) {
      return;
    }
    unawaited(
      ref.read(expenseListControllerProvider.notifier).refresh()
      // Fire-and-forget: un fallo de la lista no debe escapar como error
      // no manejado fuera de `Result` ni pisar el estado del controller.
      .catchError((Object error, StackTrace stackTrace) {
        _log.w(
          'Expense list refresh failed',
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );
  }

  /// Saca la fila [id] de la lista paginada sin red. No-op si la vista lista
  /// nunca se montó (`exists` evita crear el provider).
  void _hideListRow(int id) {
    if (!ref.read(expenseListControllerProvider.exists)) {
      return;
    }
    ref.read(expenseListControllerProvider.notifier).hideRow(id);
  }

  /// Devuelve la fila a la lista paginada sin red (undo / commit fallido).
  void _restoreListRow(Expense expense) {
    if (!ref.read(expenseListControllerProvider.exists)) {
      return;
    }
    ref.read(expenseListControllerProvider.notifier).restoreRow(expense);
  }

  /// Flushes the outbox, refreshes state and reports.
  Future<void> retrySync() async {
    await ref.read(expenseSyncServiceProvider).flush();
    await _reloadMerge();
    _invalidateDerived();
  }

  Future<bool> createExpense({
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
    // Retiene la lista durante el submit (sin flash de skeleton).
    // ignore: invalid_use_of_internal_member — retener valor previo en AsyncLoading
    state = const AsyncLoading<List<Expense>>().copyWithPrevious(state);

    final clientId = const Uuid().v4();
    final pendingExpense = Expense.pending(
      amount: amount,
      date: date,
      householdId: householdId,
      categoryId: categoryId,
      clientId: clientId,
      description: description,
      userUuid: userUuid,
      userName: session.value?.name,
    );

    await ref.read(pendingExpenseStoreProvider).add(pendingExpense);
    if (!ref.mounted) {
      return false;
    }
    _emitExpenses([pendingExpense, ...previous]);
    // La lista se refresca preservando filtros/paginación (invalidarla los
    // borraría). El reporte se refresca en retrySync(), DESPUÉS del flush:
    // hacerlo acá dispara un refetch que compite con el insert y queda stale.
    _refreshExpenseList();
    unawaited(retrySync());
    return true;
  }

  Future<bool> discardPending(String clientId) async {
    await ref.read(pendingExpenseStoreProvider).remove(clientId);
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

  Future<bool> updateExpense({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    final previous = state.value ?? [];
    final existingIndex = previous.indexWhere((e) => e.id == id);
    if (existingIndex != -1 &&
        previous[existingIndex].syncStatus == ExpenseSyncStatus.pending) {
      // ponytail: update offline no requerido
      return false;
    }

    // Retiene la lista durante el submit (sin flash de skeleton).
    // ignore: invalid_use_of_internal_member — retener valor previo en AsyncLoading
    state = const AsyncLoading<List<Expense>>().copyWithPrevious(state);
    final repository = ref.read(expenseRepositoryProvider);
    final result = await repository.updateExpense(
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
        _emitExpenses(next);
        _invalidateDerived();
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  /// Submits a new or updated expense.
  /// Returns true on success, false on error.
  Future<bool> submitExpense({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? expenseId,
  }) async {
    // ponytail: guard controller-level + AsyncLoading habilita el disable existente del form
    if (_isSubmitting) {
      return false;
    }
    _isSubmitting = true;
    try {
      if (expenseId != null) {
        return await updateExpense(
          id: expenseId,
          amount: amount,
          date: date,
          description: description,
          categoryId: categoryId,
        );
      }
      return await createExpense(
        amount: amount,
        date: date,
        description: description,
        categoryId: categoryId,
      );
    } finally {
      _isSubmitting = false;
    }
  }

  /// Ventana de undo antes del commit real. Overridable en subclases de test.
  Duration get undoWindow => const Duration(seconds: 6);

  /// Borrado diferido: oculta la fila al instante y recién commitea cuando
  /// expira la ventana de undo. Devuelve `true` sin tocar la red.
  ///
  /// La fila puede no estar en [state]: el feed sólo tiene el mes actual y la
  /// lista paginada muestra todo el historial. Sin snapshot el commit va
  /// directo al server y el undo recupera la fila con un refresh.
  Future<bool> deleteExpense({required int id}) async {
    final current = state.value ?? const <Expense>[];
    final index = current.indexWhere((e) => e.id == id);
    final snapshot = index == -1 ? null : current[index];

    // Re-borrar el mismo id reinicia la ventana en vez de dejar dos timers.
    _pendingDeletes.remove(id)?.cancel();
    _pendingDeleteSnapshots.remove(id);
    if (snapshot != null) {
      _pendingDeleteSnapshots[id] = snapshot;
    }
    _pendingDeletes[id] = Timer(undoWindow, () => unawaited(_commitDelete(id)));

    // La lista se pinta de su propio estado: la fila sale AHORA, en el mismo
    // frame en que el `Dismissible` la descartó. Si no, el widget descartado
    // sigue en el árbol (assert en debug, fila fantasma en release).
    _emitExpenses(current);
    _hideListRow(id);
    _invalidateDerived();

    // Pending: fuera del outbox YA, para que un flush durante la ventana no lo
    // suba y lo resucite con id real. `undoDelete` lo vuelve a encolar.
    final clientId = snapshot?.clientId;
    if (snapshot?.syncStatus == ExpenseSyncStatus.pending && clientId != null) {
      unawaited(
        ref.read(pendingExpenseStoreProvider).remove(clientId).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          _log.w(
            'Pending expense remove failed',
            error: error,
            stackTrace: stackTrace,
          );
        }),
      );
    }
    return true;
  }

  /// Cancela el commit diferido de [id] y devuelve la fila al feed.
  /// No-op si la ventana ya expiró (sin red en ese caso).
  void undoDelete(int id) {
    final timer = _pendingDeletes.remove(id);
    if (timer == null) {
      return;
    }
    timer.cancel();
    final expense = _pendingDeleteSnapshots.remove(id);
    if (!ref.mounted) {
      return;
    }
    // Sin snapshot la fila nunca estuvo en [state] (mes anterior): vuelve con
    // el refresh, que ya no la filtra porque salió de [_pendingDeletes].
    if (expense == null) {
      _invalidateDerived();
      return;
    }
    // Un pendiente salió del outbox al ocultarse: vuelve a la cola o se pierde.
    final clientId = expense.clientId;
    if (expense.syncStatus == ExpenseSyncStatus.pending && clientId != null) {
      unawaited(
        ref.read(pendingExpenseStoreProvider).add(expense).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          _log.w(
            'Pending expense re-add failed',
            error: error,
            stackTrace: stackTrace,
          );
        }),
      );
    }
    // Reinserta el snapshot ordenado por fecha (mismo orden que el feed), sin
    // duplicar una versión ya sincronizada del mismo pendiente.
    final current = _withoutExpense(state.value ?? const <Expense>[], expense);
    _emitExpenses(mergeExpensesByDateDesc(current, [expense]));
    _restoreListRow(expense);
    // La lista ya la había filtrado al ocultarla: refresca para recuperarla.
    _refreshExpenseList();
  }

  /// [items] sin la fila [expense], comparando por id y por `clientId`.
  List<Expense> _withoutExpense(List<Expense> items, Expense expense) {
    final clientId = expense.clientId;
    return items
        .where(
          (e) =>
              e.id != expense.id &&
              (clientId == null || e.clientId != clientId),
        )
        .toList();
  }

  /// Commit real al expirar la ventana de undo.
  Future<void> _commitDelete(int id) async {
    final expense = _pendingDeleteSnapshots.remove(id);
    _pendingDeletes.remove(id);
    if (!ref.mounted) {
      return;
    }

    // Pending: nunca tocó el server, ya salió del outbox al iniciar el borrado.
    if (expense != null && expense.syncStatus == ExpenseSyncStatus.pending) {
      await _commitPendingDelete(expense);
      return;
    }

    await _deleteServerRow(id, restore: expense);
  }

  /// Borra [serverId] en el server. Con [restore] (fila en [state]) un fallo
  /// reinserta el snapshot sin red; sin snapshot sólo refresca — la fila
  /// reaparece desde el server, sin [AsyncError] que pise lo visible.
  Future<void> _deleteServerRow(int serverId, {Expense? restore}) async {
    final result = await ref
        .read(expenseRepositoryProvider)
        .deleteExpense(id: serverId);
    if (!ref.mounted) {
      return;
    }
    if (result.when((_) => true, (_) => false)) {
      _invalidateDerived();
      return;
    }
    if (restore == null) {
      _log.w('Expense delete failed for id $serverId');
      _refreshExpenseList();
      return;
    }
    await _restoreAfterFailedCommit(restore);
  }

  /// Commit de un gasto que nunca llegó al server.
  ///
  /// Si un flush de la ventana de undo alcanzó a subirlo, hay una fila real en
  /// el server con ese `clientId`: también hay que borrarla o queda viva.
  Future<void> _commitPendingDelete(Expense expense) async {
    final clientId = expense.clientId;
    final serverId = clientId == null ? null : _serverIdForClientId(clientId);
    if (serverId == null) {
      _invalidateDerived();
      return;
    }
    final result = await ref
        .read(expenseRepositoryProvider)
        .deleteExpense(id: serverId);
    if (!ref.mounted) {
      return;
    }
    result.when(
      (_) {
        _emitExpenses(
          (state.value ?? const <Expense>[])
              .where((e) => e.id != serverId)
              .toList(),
        );
        _invalidateDerived();
      },
      // Falló: la fila sigue en el server; reconcilia sin pisar los datos.
      (_) => unawaited(_reloadMerge(keepDataOnFailure: true)),
    );
  }

  /// Id real del server para [clientId] en el estado actual, si el flush ya lo
  /// subió (id local de un pendiente es negativo).
  int? _serverIdForClientId(String clientId) {
    for (final expense in state.value ?? const <Expense>[]) {
      if (expense.clientId == clientId && expense.id > 0) {
        return expense.id;
      }
    }
    return null;
  }

  Future<void> _restoreAfterFailedCommit(Expense expense) async {
    if (!ref.mounted) {
      return;
    }
    // El snapshot vuelve al feed y a la lista sin red: offline no hay reload
    // que lo recupere (y el borrado nunca llegó al server).
    _emitExpenses(mergeExpensesByDateDesc(state.value ?? const [], [expense]));
    _restoreListRow(expense);
    // Best-effort: reconcilia con el server sin pisar lo reinsertado.
    await _reloadMerge(keepDataOnFailure: true);
    _invalidateDerived();
  }
}
