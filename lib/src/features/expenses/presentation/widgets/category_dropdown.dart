import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart'
    show Category;
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class CategoryDropdown extends ConsumerWidget {
  const CategoryDropdown({
    required this.selectedCategoryId,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final int? selectedCategoryId;
  final bool enabled;
  final ValueChanged<int?> onChanged;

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
        onChanged: null,
      ),
      error: (_, _) => DropdownButtonFormField<int>(
        decoration: const InputDecoration(
          labelText: 'Categoría',
          prefixIcon: Icon(Icons.category_outlined),
        ),
        items: const [],
        disabledHint: const Text('Error al cargar categorías'),
        onChanged: null,
      ),
      data: (categories) {
        // Guard: un categoryId de deep link puede no existir (categoría
        // borrada) y DropdownButtonFormField crashea si el value no está
        // entre los items. Se resuelve acá (no en ExpenseFormView) porque el
        // controller arranca en AsyncData([]) y el id crashearía en el primer
        // frame, antes de que cualquier ref.listen dispare. También cubre el
        // modo edición con categoría eliminada.
        final ids = categories.map((c) => c.id).toSet();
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
            ...categories.map(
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
