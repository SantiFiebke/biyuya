import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/core/presentation/widgets/color_picker_row.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart'
    show CategoryKind;
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a modal bottom sheet for creating a new category.
///
/// [defaultKind] sets the initial kind for the category; defaults to expense.
/// Returns the new category's ID if created, null otherwise.
Future<int?> showCreateCategorySheet({
  required BuildContext context,
  required WidgetRef ref,
  CategoryKind defaultKind = CategoryKind.expense,
}) async {
  int? newCategoryId;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _CreateCategorySheet(
      ref: ref,
      defaultKind: defaultKind,
      onCreateId: (id) => newCategoryId = id,
    ),
  );

  return newCategoryId;
}

class _CreateCategorySheet extends StatefulWidget {
  const _CreateCategorySheet({
    required this.ref,
    required this.defaultKind,
    required this.onCreateId,
  });

  final WidgetRef ref;
  final CategoryKind defaultKind;
  final void Function(int id) onCreateId;

  @override
  State<_CreateCategorySheet> createState() => _CreateCategorySheetState();
}

class _CreateCategorySheetState extends State<_CreateCategorySheet> {
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _selectedColor;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _onSelectedColor(Color color) {
    final hex = presetCategoryColors.firstWhere(
      (h) => parseCategoryColor(h) == color,
    );
    setState(() => _selectedColor = hex);
  }

  Future<void> _onCreate() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final success = await widget.ref
        .read(categoryControllerProvider.notifier)
        .createCategory(
          name: _nameController.text.trim(),
          color: _selectedColor,
          kind: widget.defaultKind,
        );

    if (!success || !mounted) {
      return;
    }

    Navigator.of(context).pop();
    final categories = widget.ref.read(categoryControllerProvider).value ?? [];
    if (categories.isNotEmpty) {
      widget.onCreateId(categories.last.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        16,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Nueva categoría',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Nombre',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
              maxLength: FormValidators.categoryNameMaxLength,
              validator: FormValidators.categoryName,
            ),
            const SizedBox(height: 16),
            ColorPickerRow(
              colors: presetCategoryColors
                  .map(parseCategoryColor)
                  .whereType<Color>()
                  .toList(),
              selectedColor: parseCategoryColor(_selectedColor),
              onSelected: _onSelectedColor,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => unawaited(
                _onCreate().catchError((Object e) {
                  // Creation failure surfaced by the notifier.
                }),
              ),
              child: const Text('Crear'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
