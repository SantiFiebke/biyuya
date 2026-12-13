import 'dart:async';

import 'package:biyuya/src/core/presentation/dialogs/info_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/core/presentation/widgets/color_picker_row.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:biyuya/src/core/presentation/widgets/color_picker_row.dart'
    show ColorPickerRow;

const _presetIcons = <IconData>[
  Icons.shopping_cart, // supermercado
  Icons.shopping_bag, // compras
  Icons.restaurant, // salidas / delivery
  Icons.directions_bus, // transporte
  Icons.directions_car, // auto
  Icons.local_gas_station, // combustible
  Icons.home, // casa
  Icons.build, // arreglos / reparaciones
  Icons.medical_services, // salud
  Icons.school, // educación
  Icons.fitness_center, // gym
  Icons.spa, // cuidado personal
  Icons.pets, // mascotas
  Icons.child_friendly, // bebé
  Icons.volunteer_activism, // ayudas
  Icons.card_giftcard, // regalos
  Icons.checkroom, // ropa / calzado
  Icons.credit_card, // tarjetas / préstamos
  Icons.receipt_long, // servicios
  Icons.bolt, // servicios (utilities)
  Icons.phone_android, // telefonía
  Icons.wifi, // internet
  Icons.music_note, // ocio
  Icons.sports_esports, // juegos
  Icons.movie, // entretenimiento
  Icons.flight, // viajes
  Icons.savings, // ahorro
  Icons.work, // trabajo
  Icons.category, // otros
];

class CategoryFormView extends ConsumerStatefulWidget {
  const CategoryFormView({super.key, this.category});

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
  bool _isExpense = false;

  bool get _saving => ref.watch(categoryControllerProvider).isLoading;

  bool get isEditing => widget.category != null;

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
    _isExpense = cat?.isExpense ?? true;
    _selectedColor = cat?.color;
    final catIcon = cat?.icon;
    _selectedIcon = catIcon != null
        ? _presetIcons.firstWhere(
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
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final name = _nameController.text.trim();
    final iconCode = _selectedIcon?.codePoint.toString();
    final categoryId = widget.category?.id;
    final budgetAmount = FormValidators.parseAmount(_budgetController.text);

    final success = await ref
        .read(categoryControllerProvider.notifier)
        .submitCategory(
          name: name,
          color: _selectedColor,
          icon: iconCode,
          budgetAmount: budgetAmount,
          categoryId: categoryId,
          isExpense: _isExpense,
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
      context.showErrorSnackBar('Error al guardar la categoría');
    }
  }

  void _onExpenseChanged(bool value) => setState(() => _isExpense = value);

  void _onIconSelected(IconData? icon) => setState(() => _selectedIcon = icon);

  @override
  Widget build(BuildContext context) {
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
              _BudgetField(_budgetController, !_saving),
              const SizedBox(height: 24),
              _ExpenseSwitch(_isExpense, _onExpenseChanged),
              const SizedBox(height: 24),
              // Color section: kept inline — ColorPickerRow.onSelected
              // closes over setState + _selectedColor from this state.
              Text('Color', style: Theme.of(context).textTheme.titleMedium),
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
              // Icon section: kept inline — IconPickerGrid.onIconSelected
              // closes over setState + _selectedIcon from this state.
              Text('Ícono', style: Theme.of(context).textTheme.titleMedium),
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
  const _NameField(this.controller, this.enabled);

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
      enabled: enabled,
      maxLength: FormValidators.categoryNameMaxLength,
      validator: FormValidators.categoryName,
    );
  }
}

class _BudgetField extends StatelessWidget {
  const _BudgetField(this.controller, this.enabled);

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: const InputDecoration(
        labelText: 'Límite mensual (ARS)',
        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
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

class _ExpenseSwitch extends StatelessWidget {
  const _ExpenseSwitch(this.value, this.onChanged);

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: const Icon(Icons.receipt_long_outlined),
      title: Row(
        children: [
          const Expanded(child: Text('Cuenta como gasto')),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.info_outline),
            onPressed: () => showInfoDialog(
              context: context,
              title: '¿Qué significa "Cuenta como gasto"?',
              content:
                  'Si lo desactivás, los gastos de esta categoría no se suman a los totales ni a los reportes (por ejemplo, Ahorro). Seguís viendo los movimientos en la lista de gastos.',
            ),
          ),
        ],
      ),
      subtitle: const Text('Se suma a los totales y reportes'),
      value: value,
      onChanged: onChanged,
    );
  }
}

// ---------------------------------------------------------------------------
// Action buttons
// ---------------------------------------------------------------------------

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({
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
  const _CancelButton({required this.saving});

  final bool saving;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: saving ? null : () => context.pop(),
      child: const Text('Cancelar'),
    );
  }
}

// ---------------------------------------------------------------------------
// Icon picker (external component)
// ---------------------------------------------------------------------------

class IconPickerGrid extends StatefulWidget {
  const IconPickerGrid({
    required this.selectedIcon,
    required this.onIconSelected,
    super.key,
  });

  final IconData? selectedIcon;
  final ValueChanged<IconData?> onIconSelected;

  @override
  State<IconPickerGrid> createState() => _IconPickerGridState();
}

class _IconPickerGridState extends State<IconPickerGrid> {
  static const int _perPage = 8; // 2 filas × 4 columnas
  static const double _spacing = 8;

  late final PageController _pageController;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    final selected = widget.selectedIcon;
    final index = selected == null ? -1 : _icons.indexOf(selected);
    _page = index >= 0 ? index ~/ _perPage : 0;
    _pageController = PageController(initialPage: _page);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<IconData> get _icons => <IconData>[
    ..._presetIcons,
    if (widget.selectedIcon != null &&
        !_presetIcons.contains(widget.selectedIcon))
      widget.selectedIcon!,
  ];

  @override
  Widget build(BuildContext context) {
    final icons = _icons;
    final pages = (icons.length / _perPage).ceil();
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final tile = (constraints.maxWidth - 3 * _spacing) / 4;
            final pageHeight = tile * 2 + _spacing;
            return SizedBox(
              height: pageHeight,
              child: PageView.builder(
                controller: _pageController,
                itemCount: pages,
                onPageChanged: (page) => setState(() => _page = page),
                itemBuilder: (context, page) {
                  final start = page * _perPage;
                  final end = (start + _perPage).clamp(0, icons.length);
                  final pageIcons = icons.sublist(start, end);
                  return GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: _spacing,
                          crossAxisSpacing: _spacing,
                        ),
                    itemCount: pageIcons.length,
                    itemBuilder: (context, index) {
                      final icon = pageIcons[index];
                      final isSelected = widget.selectedIcon == icon;
                      return _IconTile(
                        icon: icon,
                        isSelected: isSelected,
                        onTap: () =>
                            widget.onIconSelected(isSelected ? null : icon),
                      );
                    },
                  );
                },
              ),
            );
          },
        ),
        if (pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(pages, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 10 : 8,
                  height: active ? 10 : 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? colorScheme.primary
                        : colorScheme.outlineVariant,
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'ícono',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: isSelected
                  ? Border.all(color: colorScheme.primary, width: 2)
                  : null,
            ),
            child: Icon(
              icon,
              color: isSelected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
