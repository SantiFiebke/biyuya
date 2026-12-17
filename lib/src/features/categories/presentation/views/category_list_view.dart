import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/core/presentation/widgets/list_skeleton.dart';
import 'package:biyuya/src/core/presentation/widgets/section_header.dart';
import 'package:biyuya/src/features/categories/data/default_categories.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

class CategoryListView extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCategories = ref.watch(categoryControllerProvider);

    ref.listen<AsyncValue<List<Category>>>(categoryControllerProvider, (
      _,
      state,
    ) {
      state.whenOrNull(
        error: (error, _) => context.showErrorSnackBar(friendlyError(error)),
      );
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Categorías')),
      body: asyncCategories.when(
        loading: () => const Skeletonizer(child: ListSkeleton(itemCount: 6)),
        error: (_, _) => ErrorView(
          message: 'No se pudieron cargar las categorías',
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(categoryControllerProvider),
        ),
        data: (categories) {
          if (categories.isEmpty) {
            return EmptyView(
              title: 'Sin categorías',
              message: 'Creá una categoría para clasificar tus gastos',
              actionLabel: 'Crear categoría',
              onAction: () => context.push(AppRoute.categoryNew.path),
            );
          }

          // Agrupar por kind
          final expenses = categories
              .where((c) => c.kind == null || c.kind == CategoryKind.expense)
              .toList();
          final incomes = categories
              .where((c) => c.kind == CategoryKind.income)
              .toList();

          // Verificar si faltan sugeridas
          final existingNames = categories.map((c) => c.name).toSet();
          final missingSuggestions = defaultCategories
              .where(
                (d) => d.kind == 'income' && !existingNames.contains(d.name),
              )
              .map((d) => d.name)
              .toList();

          void onDelete(Category category) =>
              _deleteCategory(context, ref, category);
          void onEdit(Category category) => context.push(
            AppRoute.categoryEdit(category.id.toString()),
            extra: category,
          );

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // --- Sugeridas (si faltan ≥1) ---
                if (missingSuggestions.isNotEmpty) ...[
                  _SuggestedIncomeBanner(
                    missingCount: missingSuggestions.length,
                  ),
                  const SizedBox(height: 8),
                ],

                _CategorySection(
                  title: 'Gastos',
                  categories: expenses,
                  onEdit: onEdit,
                  onDelete: onDelete,
                ),
                _CategorySection(
                  title: 'Ingresos',
                  categories: incomes,
                  onEdit: onEdit,
                  onDelete: onDelete,
                ),

                // Padding final para FAB
                const SizedBox(height: 96),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        onPressed: () => context.push(AppRoute.categoryNew.path),
        child: const Icon(Icons.add),
      ),
    );
  }

  /// Borrado directo con undo: oculta la fila ya y ofrece "Deshacer" 6s.
  void _deleteCategory(BuildContext context, WidgetRef ref, Category category) {
    final id = category.id;
    unawaited(
      ref
          .read(categoryControllerProvider.notifier)
          .deleteCategory(id: id)
          .catchError((Object error) {
            if (context.mounted) {
              context.showErrorSnackBar(friendlyError(error));
            }
            return false;
          }),
    );
    context.showUndoSnackBar(
      'Categoría eliminada',
      () => unawaited(
        ref.read(categoryControllerProvider.notifier).undoDelete(id),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sección por tipo (Gastos | Ingresos)
// ---------------------------------------------------------------------------

class _CategorySection extends StatelessWidget {
  const new({
    required this.title,
    required this.categories,
    required this.onEdit,
    required this.onDelete,
  });

  final String title;
  final List<Category> categories;
  final ValueChanged<Category> onEdit;
  final ValueChanged<Category> onDelete;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: title,
          padding: const EdgeInsetsDirectional.only(start: 16, top: 16),
        ),
        const SizedBox(height: 4),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: categories.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final category = categories[index];
            return _CategoryRow(
              category: category,
              onEdit: () => onEdit(category),
              onDelete: () => onDelete(category),
            );
          },
        ),
      ],
    );
  }
}

/// Fila descartable: swipe (endToStart) y botón comparten el mismo borrado.
class _CategoryRow extends StatelessWidget {
  const new({
    required this.category,
    required this.onEdit,
    required this.onDelete,
  });

  final Category category;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(category.id),
      direction: DismissDirection.endToStart,
      background: ColoredBox(
        color: colorScheme.error,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 20),
            child: Icon(Icons.delete, color: colorScheme.onError),
          ),
        ),
      ),
      onDismissed: (_) => onDelete(),
      child: CategoryTile(
        category: category,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tile widgets
// ---------------------------------------------------------------------------

class CategoryTile extends StatelessWidget {
  const new({
    required this.category,
    required this.onEdit,
    required this.onDelete,
    super.key,
  });

  final Category category;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final color =
        parseCategoryColor(category.color) ??
        Theme.of(context).colorScheme.primary;
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          shape: BoxShape.circle,
        ),
        child: Icon(iconFromCodePoint(category.icon), color: color, size: 20),
      ),
      title: Text(category.name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: onEdit,
          ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Eliminar',
              icon: const Icon(Icons.delete),
              color: Theme.of(context).colorScheme.error,
              onPressed: onDelete,
            ),
        ],
      ),
      onTap: onEdit,
    );
  }
}

// ---------------------------------------------------------------------------
// Suggested income banner
// ---------------------------------------------------------------------------

class _SuggestedIncomeBanner extends ConsumerWidget {
  const new({required this.missingCount});

  final int missingCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsetsDirectional.only(start: 16, end: 16, bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _applySuggestions(context, ref),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Row(
            children: [
              Icon(
                Icons.auto_awesome_motion,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Agregar $missingCount categorías de ingreso sugeridas',
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: Theme.of(context).colorScheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Void-returning seam: un VoidCallback no puede devolver el Future.
  void _applySuggestions(BuildContext context, WidgetRef ref) {
    unawaited(
      _addSuggestions(context, ref).catchError((Object e, StackTrace s) {
        debugPrint('Failed to add suggested categories: $e\n$s');
      }),
    );
  }

  Future<void> _addSuggestions(BuildContext context, WidgetRef ref) async {
    final added = await ref
        .read(categoryControllerProvider.notifier)
        .addSuggestedIncomeCategories();
    if (!context.mounted || added <= 0) {
      return;
    }
    context.showSuccessSnackBar('$added categorías agregadas');
  }
}
