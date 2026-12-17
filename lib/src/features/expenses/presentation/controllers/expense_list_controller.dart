import 'dart:async';

import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_merge.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:biyuya/src/features/expenses/provider/expense_sync_providers.dart';
import 'package:equatable/equatable.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'expense_list_controller.g.dart';

/// Estado de la lista paginada de gastos.
class ExpenseListState extends Equatable {
  const new({
    this.items = const <Expense>[],
    this.hasMore = false,
    this.isLoadingMore = false,
    this.error,
    this.categoryId,
    this.startDate,
    this.endDate,
    this.userUuid,
    this.offset = 0,
    this.hasLoadedOnce = false,
  });

  /// Gastos cargados: pendientes del outbox primero, luego las páginas.
  final List<Expense> items;

  /// true mientras el servidor pueda tener otra página (fila completa leída).
  final bool hasMore;

  /// true mientras se busca la siguiente página (spinner de fin de lista).
  final bool isLoadingMore;

  /// Último fallo de carga; null cuando no hay error.
  final Object? error;

  /// Filtro server-side: categoría (null = sin filtro).
  final int? categoryId;

  /// Filtro server-side: inicio del rango de fechas (null = sin filtro).
  final DateTime? startDate;

  /// Filtro server-side: fin del rango de fechas, inclusivo (null = sin filtro).
  final DateTime? endDate;

  /// Filtro server-side: uuid del miembro (null = sin filtro).
  final String? userUuid;

  /// Offset de la siguiente página a pedir al servidor.
  final int offset;

  /// true cuando la primera carga del controller terminó (éxito o error).
  /// La vista lo usa para distinguir "cargando" de "lista vacía".
  final bool hasLoadedOnce;

  ExpenseListState copyWith({
    List<Expense>? items,
    bool? hasMore,
    bool? isLoadingMore,
    Object? error,
    bool clearError = false,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
    int? offset,
    bool? hasLoadedOnce,
    bool clearCategory = false,
    bool clearDates = false,
    bool clearUser = false,
  }) {
    return ExpenseListState(
      items: items ?? this.items,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      // `clear*` gana sobre el valor: así se puede quitar un filtro.
      error: clearError ? null : (error ?? this.error),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      startDate: clearDates ? null : (startDate ?? this.startDate),
      endDate: clearDates ? null : (endDate ?? this.endDate),
      userUuid: clearUser ? null : (userUuid ?? this.userUuid),
      offset: offset ?? this.offset,
      hasLoadedOnce: hasLoadedOnce ?? this.hasLoadedOnce,
    );
  }

  @override
  List<Object?> get props => [
    items,
    hasMore,
    isLoadingMore,
    error,
    categoryId,
    startDate,
    endDate,
    userUuid,
    offset,
    hasLoadedOnce,
  ];
}

/// Lista de gastos con paginación server-side.
///
/// La primera carga (o la posterior a [refresh]/[setFilters]) trae la página 0
/// y antepone los gastos pendientes del outbox, para que lo capturado offline
/// se vea aunque todavía no esté en el servidor. [loadMore] anexa la página
/// siguiente hasta que `hasMore` queda en false.
@Riverpod()
class ExpenseListController extends _$ExpenseListController with RequestGuard {
  /// Filas por página (server-side).
  static const pageSize = 30;

  bool _loading = false;

  @override
  ExpenseListState build() {
    // Estado nuevo en cada build: invalidate resetea filtros y paginación.
    // Solo `_loading` vive fuera del estado (guard de carga en vuelo).
    _loading = false;

    // Sesión que llega después del arranque en frío (o cambio de household):
    // recién ahí hay householdId con el cual cargar.
    ref.listen(authSessionControllerProvider, (previous, next) {
      if (next.value?.householdId != previous?.value?.householdId) {
        unawaited(refresh());
      }
    });
    unawaited(Future.microtask(refresh));
    return const ExpenseListState();
  }

  /// Reinicia la paginación (offset 0, `hasMore` false) y carga la primera
  /// página con los filtros actuales. Sin household en la sesión => estado
  /// vacío.
  Future<void> refresh() async {
    final token = startRequest();
    state = state.copyWith(offset: 0, hasMore: false, isLoadingMore: false);

    final householdId = _householdId();
    if (householdId == null) {
      _loading = false;
      state = state.copyWith(
        items: const <Expense>[],
        clearError: true,
        hasLoadedOnce: true,
      );
      return;
    }

    _loading = true;
    state = state.copyWith(clearError: true);

    final pending = await ref.read(pendingExpenseStoreProvider).load();
    if (!ref.mounted || isStale(token)) {
      return;
    }

    final result = await _fetchPage(householdId: householdId, offset: 0);
    if (!ref.mounted || isStale(token)) {
      return;
    }
    _loading = false;

    result.when(
      (page) {
        state = state.copyWith(
          items: _withoutPendingDeletes(_mergePending(pending, page)),
          hasMore: page.length == pageSize,
          offset: page.length,
          isLoadingMore: false,
          clearError: true,
          hasLoadedOnce: true,
        );
      },
      (failure) {
        state = state.copyWith(
          error: failure,
          isLoadingMore: false,
          hasLoadedOnce: true,
        );
      },
    );
  }

  /// Carga la siguiente página y la anexa al final.
  /// No-op si hay una carga en vuelo o no quedan páginas.
  Future<void> loadMore() async {
    if (_loading || !state.hasMore) {
      return;
    }
    final token = currentRequest;
    _loading = true;
    state = state.copyWith(isLoadingMore: true);

    final householdId = _householdId();
    if (householdId == null) {
      _loading = false;
      state = state.copyWith(isLoadingMore: false);
      return;
    }

    final result = await _fetchPage(
      householdId: householdId,
      offset: state.offset,
    );
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      // refresh()/setFilters() reiniciaron la lista: esta página ya no aplica.
      return;
    }
    _loading = false;

    result.when(
      (page) {
        state = state.copyWith(
          items: [...state.items, ..._withoutPendingDeletes(page)],
          hasMore: page.length == pageSize,
          offset: state.offset + page.length,
          isLoadingMore: false,
        );
      },
      (failure) {
        state = state.copyWith(isLoadingMore: false, error: failure);
      },
    );
  }

  /// Actualiza los filtros server-side y recarga desde la página 0.
  ///
  /// Un valor no-nulo reemplaza el filtro; `null` lo deja intacto. Para quitar
  /// un filtro hay que indicarlo con su flag `clear*`:
  ///
  /// - `setFilters(categoryId: 5)` solo cambia la categoría.
  /// - `setFilters(startDate: a, endDate: b)` cambia el rango de fechas.
  /// - `setFilters(clearDates: true)` quita el rango de fechas.
  /// - `setFilters(clearCategory: true, userUuid: u)` quita categoría y pone
  ///   el filtro de usuario.
  Future<void> setFilters({
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
    bool clearCategory = false,
    bool clearDates = false,
    bool clearUser = false,
  }) async {
    state = state.copyWith(
      categoryId: categoryId,
      startDate: startDate,
      endDate: endDate,
      userUuid: userUuid,
      clearCategory: clearCategory,
      clearDates: clearDates,
      clearUser: clearUser,
    );
    await refresh();
  }

  /// Quita todos los filtros y recarga la primera página.
  Future<void> clearFilters() {
    return setFilters(clearCategory: true, clearDates: true, clearUser: true);
  }

  /// Saca la fila [id] del estado ya mismo, sin red.
  ///
  /// El borrado diferido la invoca desde el `onDismissed` del `Dismissible`:
  /// si la fila sigue acá hasta que termina el `refresh()`, el widget
  /// descartado sigue en el árbol ("A dismissed Dismissible widget is still
  /// part of the tree" en debug) y la fila fantasma queda visible en release.
  void hideRow(int id) {
    final remaining = state.items.where((e) => e.id != id).toList();
    if (remaining.length == state.items.length) {
      return;
    }
    state = state.copyWith(items: remaining);
  }

  /// Reinserta [expense] ordenado por fecha, sin red: el undo y el commit
  /// fallido offline no pueden depender del `refresh()` para recuperar la fila.
  void restoreRow(Expense expense) {
    final withoutRow = state.items.where((e) => e.id != expense.id).toList();
    state = state.copyWith(
      items: mergeExpensesByDateDesc(withoutRow, [expense]),
    );
  }

  /// householdId de la sesión; null si no hay sesión/household (lista vacía).
  int? _householdId() =>
      ref.read(authSessionControllerProvider).value?.householdIdValue;

  /// Una página del servidor con los filtros vigentes en el estado.
  Future<Result<List<Expense>, ExpenseFailure>> _fetchPage({
    required int householdId,
    required int offset,
  }) {
    return ref
        .read(expenseRepositoryProvider)
        .getExpensesPage(
          householdId: householdId,
          limit: pageSize,
          offset: offset,
          categoryId: state.categoryId,
          startDate: state.startDate,
          endDate: state.endDate,
          userUuid: state.userUuid,
        );
  }

  /// Quita las filas cuyo borrado diferido sigue abierto en
  /// [ExpenseController]: el refresh traería la fila de vuelta desde el
  /// servidor mientras la ventana de undo corre.
  ///
  /// Solo filtra `items`: `offset`/`hasMore` siguen contando filas del
  /// servidor, así que la paginación no se corta por las filas ocultas.
  List<Expense> _withoutPendingDeletes(List<Expense> items) {
    if (!ref.read(expenseControllerProvider.exists)) {
      return items;
    }
    final pending = ref
        .read(expenseControllerProvider.notifier)
        .pendingDeleteIds;
    if (pending.isEmpty) {
      return items;
    }
    return items.where((e) => !pending.contains(e.id)).toList();
  }

  /// Pendientes (outbox) primero + página del servidor, sin duplicar filas que
  /// ya están en el outbox por `clientId`.
  /// ponytail: los pendientes no pasan por los filtros — mismo criterio que
  /// `ExpenseController._merge`, para que lo offline nunca desaparezca.
  List<Expense> _mergePending(List<Expense> pending, List<Expense> page) {
    final pendingClientIds = pending
        .map((e) => e.clientId)
        .whereType<String>()
        .toSet();
    final synced = page
        .where((e) => !pendingClientIds.contains(e.clientId))
        .toList();
    return [...pending, ...synced];
  }
}
