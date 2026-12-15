import 'dart:async';

import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'income_list_controller.g.dart';

/// Estado de la lista paginada de ingresos.
class IncomeListState extends Equatable {
  const IncomeListState({
    this.items = const <Income>[],
    this.hasMore = false,
    this.isLoadingMore = false,
    this.error,
    this.categoryId,
    this.startDate,
    this.endDate,
    this.userUuid,
    this.offset = 0,
  });

  /// Ingresos cargados: pendientes del outbox primero, luego las páginas.
  final List<Income> items;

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

  IncomeListState copyWith({
    List<Income>? items,
    bool? hasMore,
    bool? isLoadingMore,
    Object? error,
    bool clearError = false,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
    int? offset,
    bool clearCategory = false,
    bool clearDates = false,
    bool clearUser = false,
  }) {
    return IncomeListState(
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
  ];
}

/// Lista de ingresos con paginación server-side.
///
/// La primera carga (o la posterior a [refresh]/[setFilters]) trae la página 0
/// y antepone los ingresos pendientes del outbox, para que lo capturado offline
/// se vea aunque todavía no esté en el servidor. [loadMore] anexa la página
/// siguiente hasta que `hasMore` queda en false.
@Riverpod()
class IncomeListController extends _$IncomeListController with RequestGuard {
  /// Filas por página (server-side).
  static const pageSize = 30;

  bool _loading = false;

  @override
  IncomeListState build() {
    _loading = false;

    // Sesión que llega después del arranque en frío (o cambio de household):
    ref.listen(authSessionControllerProvider, (previous, next) {
      if (next.value?.householdId != previous?.value?.householdId) {
        _kick(refresh);
      }
    });
    _kick(() => Future.microtask(refresh));
    return const IncomeListState();
  }

  /// Seam: `refresh` lee el outbox (`PendingIncomeStore.load`, que puede tirar)
  /// y no se espera acá; el fallo se expone en el estado en vez de perderse.
  void _kick(Future<void> Function() work) {
    unawaited(
      work().catchError((Object e, StackTrace st) {
        debugPrint('income list controller error: $e\n$st');
        if (ref.mounted) {
          _loading = false;
          state = state.copyWith(error: e, isLoadingMore: false);
        }
      }),
    );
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
      state = state.copyWith(items: const <Income>[], clearError: true);
      return;
    }

    _loading = true;
    state = state.copyWith(clearError: true);

    final pending = await ref.read(pendingIncomeStoreProvider).load();
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }

    final result = await ref
        .read(incomeRepositoryProvider)
        .getIncomesPage(
          householdId: householdId,
          limit: pageSize,
          offset: 0,
          categoryId: state.categoryId,
          startDate: state.startDate,
          endDate: state.endDate,
          userUuid: state.userUuid,
        );
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }
    _loading = false;

    result.when(
      (page) {
        state = state.copyWith(
          items: _mergePending(pending, page),
          hasMore: page.length == pageSize,
          offset: page.length,
          isLoadingMore: false,
          clearError: true,
        );
      },
      (failure) {
        state = state.copyWith(error: failure, isLoadingMore: false);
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

    final result = await ref
        .read(incomeRepositoryProvider)
        .getIncomesPage(
          householdId: householdId,
          limit: pageSize,
          offset: state.offset,
          categoryId: state.categoryId,
          startDate: state.startDate,
          endDate: state.endDate,
          userUuid: state.userUuid,
        );
    if (!ref.mounted) {
      return;
    }
    if (isStale(token)) {
      return;
    }
    _loading = false;

    result.when(
      (page) {
        state = state.copyWith(
          items: [...state.items, ...page],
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

  /// householdId de la sesión; null si no hay sesión/household (lista vacía).
  int? _householdId() =>
      ref.read(authSessionControllerProvider).value?.householdIdValue;

  /// Pendientes (outbox) primero + página del servidor, sin duplicar filas que
  /// ya están en el outbox por `clientId`.
  List<Income> _mergePending(List<Income> pending, List<Income> page) {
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
