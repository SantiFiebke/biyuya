import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart'
    show Category, CategoryKind;
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Dropdown de categorías con filtro opcional por tipo de categoría.
///
/// La lógica de filtrado normaliza `kind == null` a [CategoryKind.expense].
/// El caller define qué kinds mostrar; el dropdown nunca modifica esa lista.
class CategoryDropdown extends ConsumerWidget {
  const CategoryDropdown({
    required this.selectedCategoryId,
    required this.enabled,
    required this.onChanged,
    this.kindFilter,
    super.key,
  });

  final int? selectedCategoryId;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  /// Conjunto de kinds que deben mostrarse. Se normaliza `null → expense`
  /// antes del match; si es null se muestran todas las categorías.
  final Set<CategoryKind>? kindFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCategories = ref.watch(categoryControllerProvider);

    return asyncCategories.when(
      loading: () => DropdownButtonFormField<int>(
        decoration: const InputDecoration(
          labelText: 'Categoría',
          prefixIcon: Icon(Icons.category_outlined),
        ),
        items: const [],
        disabledHint: const Text('Cargando categorías...'),
      ),
      error: (_, _) => DropdownButtonFormField<int>(
        decoration: const InputDecoration(
          labelText: 'Categoría',
          prefixIcon: Icon(Icons.category_outlined),
        ),
        items: const [],
        disabledHint: const Text('Error al cargar categorías'),
      ),
      data: (categories) {
        // Guard: un categoryId de deep link puede no existir (categoría
        // borrada) y DropdownButtonFormField crashea si el value no está
        // entre los items. Se resuelve acá (no en ExpenseFormView) porque el
        // controller arranca en AsyncData([]) y el id crashearía en el primer
        // frame, antes de que cualquier ref.listen dispare. Se valida contra
        // `effectiveCategories` (no contra todas): un id de otro kind queda
        // fuera de `items` y crashearía igual. Cubre además el modo edición
        // con categoría eliminada.
        final effectiveCategories = kindFilter != null
            ? categories.where((c) {
                final effectiveKind = c.kind ?? CategoryKind.expense;
                return kindFilter!.contains(effectiveKind);
              }).toList()
            : categories;

        final ids = effectiveCategories.map((c) => c.id).toSet();
        final value = ids.contains(selectedCategoryId)
            ? selectedCategoryId
            : null;

        return DropdownButtonFormField<int>(
          key: ValueKey(value),
          initialValue: value,
          decoration: const InputDecoration(
            labelText: 'Categoría',
            prefixIcon: Icon(Icons.category_outlined),
            hintText: 'Seleccionar categoría',
          ),
          items: [
            ...effectiveCategories.map(
              (c) => DropdownMenuItem<int>(
                value: c.id,
                child: _CategoryDropdownItem(c),
              ),
            ),
            const DropdownMenuItem<int>(
              value: -1,
              child: Row(
                children: [
                  Icon(Icons.add_circle_outline, size: 20),
                  SizedBox(width: 8),
                  Text('Crear nueva categoría'),
                ],
              ),
            ),
          ],
          onChanged: enabled ? onChanged : null,
          validator: (value) {
            if (value == null || value == -1) {
              return 'Elegí una categoría';
            }
            return null;
          },
        );
      },
    );
  }
}

/// Widget para cada item dentro del DropdownButtonFormField de categorías.
class _CategoryDropdownItem extends StatelessWidget {
  const _CategoryDropdownItem(this.category);

  final Category category;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: (parseCategoryColor(category.color) ?? Colors.grey).withValues(
            alpha: 0.2,
          ),
          shape: BoxShape.circle,
        ),
        child: Icon(
          iconFromCodePoint(category.icon),
          size: 14,
          color: parseCategoryColor(category.color),
        ),
      ),
      const SizedBox(width: 12),
      Text(category.name),
    ],
  );
}
