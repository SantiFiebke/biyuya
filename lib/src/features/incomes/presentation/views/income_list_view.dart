import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/core/presentation/widgets/list_skeleton.dart';
import 'package:biyuya/src/core/presentation/widgets/retry_sync_bar.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_list_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/widgets/income_category_filter_sheet.dart';
import 'package:biyuya/src/features/incomes/presentation/widgets/income_list_tile.dart';
import 'package:biyuya/src/navigation/domain/service/navigator_service.dart';
import 'package:biyuya/src/navigation/presentation/widgets/movimientos_segmented.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

class IncomeListView extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<IncomeListView> createState() => _IncomeListViewState();
}

class _IncomeListViewState extends ConsumerState<IncomeListView> {
  final ScrollController _scrollController = ScrollController();

  /// El controller auto-refresca al construirse y no expone flag de loading,
  /// así que el view re-emite refresh() (en un microtask posterior al del
  /// controller) y lo espera para saber cuándo llegó la primera página.
  bool _initialLoadStarted = false;
  bool _initialLoadDone = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_loadMoreNearBottom);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_loadMoreNearBottom)
      ..dispose();
    super.dispose();
  }

  /// Pide la siguiente página a ~300px del final. `loadMore` es no-op sin
  /// `hasMore` o con una carga en vuelo, así que llamar de más es seguro.
  void _loadMoreNearBottom() {
    if (!_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels < position.maxScrollExtent - 300) {
      return;
    }
    unawaited(ref.read(incomeListControllerProvider.notifier).loadMore());
  }

  Future<void> _refresh() {
    return ref.read(incomeListControllerProvider.notifier).refresh();
  }

  void _startInitialLoad() {
    if (_initialLoadStarted) {
      return;
    }
    _initialLoadStarted = true;
    // Vuelta a la pantalla con página ya cargada: no recargar.
    if (ref.read(incomeListControllerProvider).items.isNotEmpty) {
      _initialLoadDone = true;
      return;
    }
    unawaited(Future.microtask(_settleInitialLoad));
  }

  Future<void> _settleInitialLoad() async {
    if (!mounted) {
      return;
    }
    await _refresh();
    if (!mounted || _initialLoadDone) {
      return;
    }
    setState(() => _initialLoadDone = true);
  }

  void _clearFilters() {
    unawaited(ref.read(incomeListControllerProvider.notifier).clearFilters());
  }

  void _onCategorySelected(int? id) {
    if (id == ref.read(incomeListControllerProvider).categoryId) {
      return;
    }
    final notifier = ref.read(incomeListControllerProvider.notifier);
    if (id == null) {
      unawaited(notifier.setFilters(clearCategory: true));
    } else {
      unawaited(notifier.setFilters(categoryId: id));
    }
  }

  // Void-returning seam: un VoidCallback no puede devolver el Future.
  void _openCategoryFilter() {
    unawaited(
      _showCategoryFilter().catchError((Object e, StackTrace s) {
        debugPrint('Failed to open category filter: $e\n$s');
      }),
    );
  }

  Future<void> _showCategoryFilter() {
    return showIncomeCategoryFilterSheet(
      context,
      ref,
      selectedCategoryId: ref.read(incomeListControllerProvider).categoryId,
      onSelected: _onCategorySelected,
    );
  }

  // Mismo seam void para el date range picker.
  void _openDateFilter() {
    unawaited(
      _showDateRangePicker().catchError((Object e, StackTrace s) {
        debugPrint('Failed to open date range picker: $e\n$s');
      }),
    );
  }

  Future<void> _showDateRangePicker() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('es', 'AR'),
    );
    if (picked == null || !mounted) {
      return;
    }
    // `lte` es inclusivo: cerrar el rango al final del día elegido.
    final endDate = DateTime(
      picked.end.year,
      picked.end.month,
      picked.end.day,
      23,
      59,
      59,
    );
    await ref
        .read(incomeListControllerProvider.notifier)
        .setFilters(startDate: picked.start, endDate: endDate);
  }

  Future<void> _retrySync() async {
    await ref.read(incomeControllerProvider.notifier).retrySync();
    if (!mounted) {
      return;
    }
    await _refresh();
  }

  /// Borrado diferido: la fila se oculta ya y el commit real ocurre a los 6s;
  /// el snackbar ofrece deshacer mientras tanto.
  void _deleteIncome(Income income) {
    unawaited(_runDelete(income));
  }

  Future<void> _runDelete(Income income) async {
    final ok = await ref
        .read(incomeControllerProvider.notifier)
        .deleteIncome(id: income.id);
    if (!ok || !mounted) {
      return;
    }
    context.showUndoSnackBar(
      'Ingreso eliminado',
      // Relee el provider al tocar Deshacer: el notifier capturado antes del
      // snackbar puede pertenecer a un elemento ya descartado (autoDispose) y
      // `undoDelete` tiraría UnmountedRefException.
      () {
        if (!mounted) {
          return;
        }
        unawaited(
          ref.read(incomeControllerProvider.notifier).undoDelete(income.id),
        );
      },
    );
  }

  void _openDetail(Income income) {
    ref
        .read(navigatorProvider)
        .push(AppRoute.incomeDetail(income.id.toString()), extra: income);
  }

  @override
  Widget build(BuildContext context) {
    final listState = ref.watch(incomeListControllerProvider);
    _startInitialLoad();

    final categories = ref.watch(categoryControllerProvider).value ?? [];

    ref.listen(incomeListControllerProvider, (previous, next) {
      final error = next.error;
      if (error != null && error != previous?.error) {
        context.showErrorSnackBar(friendlyError(error));
      }
    });

    final hasActiveFilters =
        listState.categoryId != null || listState.startDate != null;
    final hasPending = listState.items.any(
      (income) => income.syncStatus != IncomeSyncStatus.synced,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Ingresos')),
      body: Column(
        children: [
          // 0. Segmented Gastos | Ingresos (Movimientos)
          const MovimientosSegmented(),

          // 1. Filter bar (chips espejo de los filtros server-side)
          _IncomeFilterBar(
            hasCategoryFilter: listState.categoryId != null,
            hasDateFilter: listState.startDate != null,
            hasActiveFilters: hasActiveFilters,
            onCategoryTap: _openCategoryFilter,
            onDateTap: _openDateFilter,
            onClear: _clearFilters,
          ),

          // 2. Retry sync (only when there is something pending)
          if (hasPending) RetrySyncBar(onRetry: () => unawaited(_retrySync())),

          // 3. List / empty / error, con pull-to-refresh
          _IncomeListArea(
            scrollController: _scrollController,
            onRefresh: _refresh,
            error: listState.error,
            itemCount: listState.items.length,
            initialLoadDone: _initialLoadDone,
            incomes: listState.items,
            categories: categories,
            isLoadingMore: listState.isLoadingMore,
            navigator: ref.read(navigatorProvider),
            onTap: _openDetail,
            onDelete: _deleteIncome,
          ),
        ],
      ),
      floatingActionButton: _FABView(navigator: ref.read(navigatorProvider)),
    );
  }
}

// ---------------------------------------------------------------------------
// Dumb widgets
// ---------------------------------------------------------------------------

/// Pull-to-refresh wrapper around the list or empty/error state.
class _IncomeListArea extends StatelessWidget {
  const new({
    required this.scrollController,
    required this.onRefresh,
    required this.error,
    required this.itemCount,
    required this.initialLoadDone,
    required this.incomes,
    required this.categories,
    required this.isLoadingMore,
    required this.navigator,
    required this.onTap,
    required this.onDelete,
  });

  final ScrollController scrollController;
  final Future<void> Function() onRefresh;
  final Object? error;
  final int itemCount;
  final bool initialLoadDone;
  final List<Income> incomes;
  final List<Category> categories;
  final bool isLoadingMore;
  final NavigatorBase navigator;
  final ValueChanged<Income> onTap;
  final ValueChanged<Income> onDelete;

  @override
  Widget build(BuildContext context) {
    final hasError = error != null && itemCount == 0;
    final isEmpty = !hasError && itemCount == 0 && initialLoadDone;
    final isLoading = !hasError && itemCount == 0 && !initialLoadDone;

    return Expanded(
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: hasError
            ? ErrorView(
                message: 'No se pudieron cargar los ingresos',
                retryLabel: 'Reintentar',
                onRetry: () => unawaited(onRefresh()),
              )
            : isEmpty
            ? EmptyView(
                title: 'Todavía no hay ingresos',
                message: 'Registrá tu primer ingreso para empezar',
                actionLabel: 'Registrar ingreso',
                onAction: () => navigator.push(AppRoute.incomeNew.path),
              )
            : isLoading
            ? const Skeletonizer(child: ListSkeleton(itemCount: 6))
            : _IncomeListBody(
                incomes: incomes,
                categories: categories,
                isLoadingMore: isLoadingMore,
                scrollController: scrollController,
                onTap: onTap,
                onDelete: onDelete,
              ),
      ),
    );
  }
}

/// Floating action button for adding new incomes.
class _FABView extends StatelessWidget {
  const new({required this.navigator});

  final NavigatorBase navigator;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: null,
      onPressed: () async {
        await HapticFeedback.lightImpact();
        if (context.mounted) {
          navigator.push(AppRoute.incomeNew.path);
        }
      },
      child: const Icon(Icons.add),
    );
  }
}

/// Chips de filtro: categoría + rango de fechas + limpiar (sin miembro).
class _IncomeFilterBar extends StatelessWidget {
  const new({
    required this.hasCategoryFilter,
    required this.hasDateFilter,
    required this.hasActiveFilters,
    required this.onCategoryTap,
    required this.onDateTap,
    required this.onClear,
  });

  final bool hasCategoryFilter;
  final bool hasDateFilter;
  final bool hasActiveFilters;
  final VoidCallback onCategoryTap;
  final VoidCallback onDateTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        spacing: 8,
        children: [
          _FilterChipItem(
            label: 'Categoría',
            icon: Icons.category_outlined,
            selected: hasCategoryFilter,
            onTap: () async {
              await HapticFeedback.selectionClick();
              onCategoryTap();
            },
          ),
          _FilterChipItem(
            label: 'Fecha',
            icon: Icons.date_range_outlined,
            selected: hasDateFilter,
            onTap: () async {
              await HapticFeedback.selectionClick();
              onDateTap();
            },
          ),
          if (hasActiveFilters)
            ActionChip(
              avatar: Icon(Icons.close, size: 16, color: scheme.error),
              label: Text(
                'Limpiar',
                style: TextStyle(
                  color: scheme.error,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: scheme.error.withValues(alpha: 0.4)),
              ),
              onPressed: () async {
                await HapticFeedback.selectionClick();
                onClear();
              },
            ),
        ],
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return FilterChip(
      avatar: Icon(
        icon,
        size: 18,
        color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          fontSize: 13,
        ),
      ),
      selected: selected,
      selectedColor: scheme.primaryContainer,
      checkmarkColor: scheme.onPrimaryContainer,
      side: BorderSide(
        color: selected ? scheme.primaryContainer : scheme.outlineVariant,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: (_) => onTap(),
    );
  }
}

/// Lista paginada: tiles + footer con spinner mientras `isLoadingMore`.
class _IncomeListBody extends StatelessWidget {
  const new({
    required this.incomes,
    required this.categories,
    required this.isLoadingMore,
    required this.scrollController,
    required this.onTap,
    required this.onDelete,
  });

  final List<Income> incomes;
  final List<Category> categories;
  final bool isLoadingMore;
  final ScrollController scrollController;
  final ValueChanged<Income> onTap;
  final ValueChanged<Income> onDelete;

  @override
  Widget build(BuildContext context) {
    final categoryMap = {for (final c in categories) c.id: c};

    return ListView.separated(
      controller: scrollController,
      // Siempre scrolleable: pull-to-refresh aunque quepa en pantalla.
      physics: const AlwaysScrollableScrollPhysics(),
      // 96 de padding inferior: el FAB no tapa el último tile.
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 96),
      itemCount: incomes.length + (isLoadingMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (context, index) {
        if (index >= incomes.length) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final income = incomes[index];
        return IncomeListTile(
          income: income,
          category: categoryMap[income.categoryId],
          onTap: () => onTap(income),
          onDelete: () => onDelete(income),
        );
      },
    );
  }
}
