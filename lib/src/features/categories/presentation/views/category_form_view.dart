import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/core/presentation/widgets/color_picker_row.dart';
import 'package:biyuya/src/core/presentation/widgets/icon_picker_grid.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:biyuya/src/core/presentation/widgets/color_picker_row.dart'
    show ColorPickerRow;
export 'package:biyuya/src/core/presentation/widgets/icon_picker_grid.dart'
    show IconPickerGrid;

class CategoryFormView extends ConsumerStatefulWidget {
  const new({super.key, this.category});

  final Category? category;

  @override
  ConsumerState<CategoryFormView> createState() => _CategoryFormViewState();
}

class _CategoryFormViewState extends ConsumerState<CategoryFormView> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _budgetController;
  String? _selectedColor;
  IconData? _selectedIcon;
  CategoryKind? _kind;
  bool _isSubmitting = false;

  bool get _saving => _isSubmitting;
  bool get isEditing => widget.category != null;

  /// Kinds disponibles para selector: gasto e ingreso.
  List<CategoryKind> get _availableKinds => const <CategoryKind>[
    CategoryKind.expense,
    CategoryKind.income,
  ];

  @override
  void initState() {
    super.initState();
    final cat = widget.category;
    _nameController = TextEditingController(text: cat?.name ?? '');
    final catBudgetAmount = cat?.budgetAmount;
    _budgetController = TextEditingController(
      text: catBudgetAmount != null && catBudgetAmount > 0
          ? FormValidators.formatAmountInput(catBudgetAmount)
          : '',
    );
    _kind = cat?.kind ?? CategoryKind.expense;
    _selectedColor = cat?.color;
    final catIcon = cat?.icon;
    _selectedIcon = catIcon != null
        ? presetIconChoices.firstWhere(
            (e) => e.codePoint.toString() == catIcon,
            orElse: () => iconFromCodePoint(catIcon),
          )
        : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final name = _nameController.text.trim();
    final iconCode = _selectedIcon?.codePoint.toString();
    final categoryId = widget.category?.id;
    final budgetAmount = FormValidators.parseAmount(_budgetController.text);

    setState(() => _isSubmitting = true);
    try {
      final success = await ref
          .read(categoryControllerProvider.notifier)
          .submitCategory(
            name: name,
            color: _selectedColor,
            icon: iconCode,
            budgetAmount: _kind == CategoryKind.income ? null : budgetAmount,
            categoryId: categoryId,
            kind: _kind,
          );

      if (!mounted) {
        return;
      }

      if (success) {
        context
          ..showSuccessSnackBar(
            isEditing ? 'Categoría actualizada' : 'Categoría creada',
          )
          ..pop();
      } else {
        final failure = ref.read(categoryControllerProvider).error;
        context.showErrorSnackBar(
          failure == null
              ? 'Error al guardar la categoría'
              : friendlyError(failure),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _onKindChanged(CategoryKind value) => setState(() => _kind = value);

  void _onIconSelected(IconData? icon) => setState(() => _selectedIcon = icon);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Editar categoría' : 'Nueva categoría'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NameField(_nameController, !_saving),
              const SizedBox(height: 24),

              _KindSelector(
                kind: _kind ?? CategoryKind.expense,
                available: _availableKinds,
                onChanged: _onKindChanged,
              ),
              const SizedBox(height: 24),

              _BudgetField(
                controller: _budgetController,
                enabled: !_saving && _kind != CategoryKind.income,
                hidden: _kind == CategoryKind.income,
              ),
              const SizedBox(height: 24),

              // Color section
              Text('Color', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              ColorPickerRow(
                colors: presetCategoryColors
                    .map(parseCategoryColor)
                    .whereType<Color>()
                    .toList(),
                selectedColor: parseCategoryColor(_selectedColor),
                onSelected: (color) {
                  final hex = presetCategoryColors.firstWhere(
                    (h) => parseCategoryColor(h) == color,
                  );
                  setState(
                    () => _selectedColor =
                        parseCategoryColor(_selectedColor) == color
                        ? null
                        : hex,
                  );
                },
              ),
              const SizedBox(height: 24),

              // Icon section
              Text('Ícono', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              IconPickerGrid(
                selectedIcon: _selectedIcon,
                onIconSelected: _onIconSelected,
              ),
              const SizedBox(height: 32),

              _SubmitButton(
                saving: _saving,
                isEditing: isEditing,
                onSubmit: _submit,
              ),
              const SizedBox(height: 12),
              _CancelButton(saving: _saving),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Extracted form field widgets — no I/O, pure build
// ---------------------------------------------------------------------------

class _NameField extends StatelessWidget {
  const new(this.controller, this.enabled);

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: const InputDecoration(
        labelText: 'Nombre',
        prefixIcon: Icon(Icons.label_outline),
      ),
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      enabled: enabled,
      maxLength: FormValidators.categoryNameMaxLength,
      validator: FormValidators.categoryName,
    );
  }
}

class _BudgetField extends StatelessWidget {
  const new({
    required this.controller,
    required this.enabled,
    this.hidden = false,
  });

  final TextEditingController controller;
  final bool enabled;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    if (hidden) {
      return const SizedBox.shrink();
    }

    return TextFormField(
      controller: controller,
      decoration: const InputDecoration(
        labelText: 'Límite mensual (ARS)',
        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      inputFormatters: [CurrencyTextInputFormatter()],
      enabled: enabled,
      validator: (value) {
        if (value == null || value.trim().isEmpty) {
          return null;
        }
        final parsed = FormValidators.parseAmount(value);
        if (parsed == null) {
          return 'Ingresá un monto válido';
        }
        if (parsed <= 0) {
          return 'El monto debe ser mayor a 0';
        }
        return null;
      },
    );
  }
}

/// Selector de tipo de categoría (Gasto | Ingreso) estilo segmented button.
class _KindSelector extends StatelessWidget {
  const new({
    required this.kind,
    required this.available,
    required this.onChanged,
  });

  final CategoryKind kind;
  final List<CategoryKind> available;
  final ValueChanged<CategoryKind> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Tipo',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        SegmentedButton<CategoryKind>(
          segments: available.map((k) {
            return ButtonSegment<CategoryKind>(
              value: k,
              label: Text(_label(k)),
              icon: Icon(_icon(k)),
              tooltip: _tooltip(k),
            );
          }).toList(),
          selected: {kind},
          onSelectionChanged: (selected) {
            final v = selected.isNotEmpty ? selected.first : null;
            if (v != null) {
              onChanged(v);
            }
          },
        ),
      ],
    );
  }

  String _label(CategoryKind k) => switch (k) {
    CategoryKind.expense => 'Gasto',
    CategoryKind.income => 'Ingreso',
  };

  IconData _icon(CategoryKind k) => switch (k) {
    CategoryKind.expense => Icons.receipt_long,
    CategoryKind.income => Icons.attach_money,
  };

  String _tooltip(CategoryKind k) => switch (k) {
    CategoryKind.expense => 'Tipo: Gasto',
    CategoryKind.income => 'Tipo: Ingreso',
  };
}

// ---------------------------------------------------------------------------
// Action buttons
// ---------------------------------------------------------------------------

class _SubmitButton extends StatelessWidget {
  const new({
    required this.saving,
    required this.isEditing,
    required this.onSubmit,
  });

  final bool saving;
  final bool isEditing;
  final Future<void> Function() onSubmit;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: saving
          ? null
          : () {
              final future = onSubmit();
              unawaited(
                future.catchError((Object e, StackTrace st) {
                  debugPrint('Category submit error: $e\n$st');
                }),
              );
            },
      child: saving
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(isEditing ? 'Guardar' : 'Crear'),
    );
  }
}

class _CancelButton extends StatelessWidget {
  const new({required this.saving});

  final bool saving;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: saving ? null : () => context.pop(),
      child: const Text('Cancelar'),
    );
  }
}
