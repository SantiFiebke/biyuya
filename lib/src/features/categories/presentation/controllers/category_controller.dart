// ignore_for_file: async_return_with_no_await — result.when returns directly; async needed for repository await above

import 'dart:async';

import 'package:biyuya/src/core/utils/request_guard.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/data/default_categories.dart';
import 'package:biyuya/src/features/categories/data/local/category_cache.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/provider/categories_provider.dart';
import 'package:biyuya/src/features/categories/provider/category_repository_provider.dart';
import 'package:logger/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'category_controller.g.dart';

final _log = Logger(printer: PrettyPrinter(methodCount: 0));

@Riverpod()
class CategoryController extends _$CategoryController with RequestGuard {
  @override
  AsyncValue<List<Category>> build() {
    invalidateRequests();
    unawaited(
      Future.microtask(() async {
        try {
          await _loadCategories();
        } on Object catch (error, stackTrace) {
          _log.w(
            'Categories load failed',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }),
    );
    return const AsyncLoading();
  }

  Future<void> _loadCategories() async {
    if (!ref.mounted) {
      return;
    }
    final token = startRequest();
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    var hasCached = false;
    if (householdId != null) {
      final cached = await const CategoryCache().load();
      if (!ref.mounted || isStale(token)) {
        return;
      }
      if (cached != null && cached.every((c) => c.householdId == householdId)) {
        hasCached = true;
        state = AsyncData(cached);
      }
    }
    if (!hasCached) {
      state = const AsyncLoading();
    }
    try {
      final categories = await ref.read(categoriesProvider.future);
      if (!ref.mounted || isStale(token)) {
        return;
      }
      state = AsyncData(categories);
    } on Object catch (error, stackTrace) {
      if (!ref.mounted || isStale(token)) {
        return;
      }
      if (hasCached) {
        _log.w(
          'Category refresh failed; keeping cached categories',
          error: error,
          stackTrace: stackTrace,
        );
        return;
      }
      state = AsyncError(error, stackTrace);
    }
  }

  Future<bool> createCategory({
    required String name,
    String? color,
    String? icon,
    double? budgetAmount,
    CategoryKind? kind,
  }) async {
    final householdId = ref
        .read(authSessionControllerProvider)
        .value
        ?.householdIdValue;
    if (householdId == null) {
      return false;
    }

    final previous = state.value ?? [];

    final repository = ref.read(categoryRepositoryProvider);

    final result = await repository.createCategory(
      name: name,
      color: color,
      icon: icon,
      budgetAmount: budgetAmount,
      householdId: householdId,
      kind: kind,
    );

    return result.when(
      (category) {
        ref.invalidate(categoriesProvider);
        state = AsyncData([...previous, category]);
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  Future<bool> updateCategory({
    required int id,
    required String name,
    String? color,
    String? icon,
    double? budgetAmount,
    CategoryKind? kind,
  }) async {
    final previous = state.value ?? [];

    final repository = ref.read(categoryRepositoryProvider);

    final result = await repository.updateCategory(
      id: id,
      name: name,
      color: color,
      icon: icon,
      budgetAmount: budgetAmount,
      kind: kind,
    );

    return result.when(
      (updated) {
        ref.invalidate(categoriesProvider);
        final next = List.of(previous);
        final index = next.indexWhere((c) => c.id == id);
        if (index != -1) {
          next[index] = updated;
        }
        state = AsyncData(next);
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  /// Submits a new or updated category.
  /// Returns true on success, false on error.
  Future<bool> submitCategory({
    required String name,
    String? color,
    String? icon,
    double? budgetAmount,
    int? categoryId, // null = create, non-null = update
    CategoryKind? kind,
  }) {
    if (categoryId != null) {
      return updateCategory(
        id: categoryId,
        name: name,
        color: color,
        icon: icon,
        budgetAmount: budgetAmount,
        kind: kind,
      );
    }
    return createCategory(
      name: name,
      color: color,
      icon: icon,
      budgetAmount: budgetAmount,
      kind: kind,
    );
  }

  Future<bool> deleteCategory({required int id}) async {
    final previous = state.value ?? [];

    final repository = ref.read(categoryRepositoryProvider);

    final result = await repository.deleteCategory(id: id);

    return result.when(
      (_) {
        ref.invalidate(categoriesProvider);
        state = AsyncData(previous.where((c) => c.id != id).toList());
        return true;
      },
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
    );
  }

  /// Inserta las categorías de ingreso sugeridas (default) que aún no existen.
  ///
  /// Idempotente: deduplica contra [state] Y las inserciones intermedias del
  /// mismo método; además actualiza el estado tras insertar para cubrir la
  /// ventana entre llamada y reflect de invalidate().
  Future<int> addSuggestedIncomeCategories() async {
    final incomeDefaults = defaultCategories.where((d) => d.kind == 'income');

    // Set compartido: state actual + nombres recién insertados en esta llamada.
    final seenNames = <String>{
      ...(state.value ?? const <Category>[]).map((c) => c.name),
    };

    var added = 0;
    final createdCategories = <Category>[];
    for (final def in incomeDefaults) {
      if (seenNames.contains(def.name)) {
        continue;
      }

      final householdId = ref
          .read(authSessionControllerProvider)
          .value
          ?.householdIdValue;
      if (householdId == null) {
        break;
      }

      final repo = ref.read(categoryRepositoryProvider);
      final result = await repo.createCategory(
        name: def.name,
        color: def.color,
        icon: def.icon.toString(),
        householdId: householdId,
        kind: CategoryKind.income,
      );

      final created = result.when((c) => c, (_) => null);
      if (created != null) {
        seenNames.add(def.name);
        createdCategories.add(created);
        added++;
      }
    }

    if (added > 0) {
      // Actualizar el propio state con lo insertado + lo ya existente, para
      // que llamadas consecutivas a la misma instancia sean realmente
      // idempotentes (sin depender de la invalidación asíncrona).
      final existing = state.value ?? const <Category>[];
      state = AsyncData<List<Category>>([...existing, ...createdCategories]);
      ref.invalidate(categoriesProvider);
    }

    return added;
  }
}
