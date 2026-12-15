import 'dart:async';

import 'package:biyuya/src/core/presentation/dialogs/confirm_action_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/categories/data/default_categories.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

class CategoryListView extends ConsumerWidget {
  const CategoryListView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCategories = ref.watch(categoryControllerProvider);

    ref.listen<AsyncValue<List<Category>>>(categoryControllerProvider, (
      _,
      state,
    ) {
      state.whenOrNull(
        error: (error, _) => context.showErrorSnackBar(error.toString()),
      );
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Categorías')),
      body: asyncCategories.when(
        loading: () => const _CategorySkeleton(),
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

                // Sección: Gastos
                if (expenses.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      top: 16,
                    ),
                    child: Text(
                      'Gastos',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: expenses.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final cat = expenses[index];
                      return Dismissible(
                        key: ValueKey(cat.id),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: AlignmentDirectional.centerEnd,
                          padding: const EdgeInsetsDirectional.only(end: 20),
                          color: Theme.of(context).colorScheme.error,
                          child: Icon(
                            Icons.delete,
                            color: Theme.of(context).colorScheme.onError,
                          ),
                        ),
                        confirmDismiss: (_) async {
                          unawaited(_confirmDelete(context, ref, cat));
                          return false;
                        },
                        child: CategoryTile(
                          category: cat,
                          onEdit: () => context.push(
                            AppRoute.categoryEdit(cat.id.toString()),
                            extra: cat,
                          ),
                          onDelete: () => _confirmDelete(context, ref, cat),
                        ),
                      );
                    },
                  ),
                ],

                // Sección: Ingresos
                if (incomes.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      top: 16,
                    ),
                    child: Text(
                      'Ingresos',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: incomes.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final cat = incomes[index];
                      return CategoryTile(
                        category: cat,
                        onEdit: () => context.push(
                          AppRoute.categoryEdit(cat.id.toString()),
                          extra: cat,
                        ),
                        onDelete: () => _confirmDelete(context, ref, cat),
                      );
                    },
                  ),
                ],

                // Padding final para FAB
                const SizedBox(height: 72),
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

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Category category,
  ) async {
    final confirmed = await showConfirmActionDialog(
      context: context,
      title: 'Eliminar categoría',
      content: '¿Estás segura de que querés eliminar "${category.name}"?',
      confirmLabel: 'Eliminar',
      isDestructive: true,
    );
    if (confirmed) {
      await ref
          .read(categoryControllerProvider.notifier)
          .deleteCategory(id: category.id);
    }
  }
}

// ---------------------------------------------------------------------------
// Tile widgets
// ---------------------------------------------------------------------------

class CategoryTile extends StatelessWidget {
  const CategoryTile({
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
          IconButton(icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
          if (onDelete != null)
            IconButton(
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
  const _SuggestedIncomeBanner({required this.missingCount});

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
    final messenger = ScaffoldMessenger.of(context);
    final added = await ref
        .read(categoryControllerProvider.notifier)
        .addSuggestedIncomeCategories();
    if (added > 0) {
      messenger.showSnackBar(
        SnackBar(content: Text('$added categorías agregadas')),
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Skeleton
// ---------------------------------------------------------------------------

class _CategorySkeleton extends StatelessWidget {
  const _CategorySkeleton();

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        itemCount: 6,
        itemBuilder: (context, index) => ListTile(
          leading: const CircleAvatar(radius: 20),
          title: Container(
            height: 16,
            width: 120,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          trailing: const Icon(Icons.edit_outlined),
        ),
      ),
    );
  }
}
