import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/presentation/widgets/category_dropdown.dart';
import 'package:biyuya/src/features/expenses/presentation/widgets/create_category_bottom_sheet.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ExpenseFormView extends ConsumerStatefulWidget {
  const new({super.key, this.expense, this.initialCategoryId});

  final Expense? expense;

  /// Categoría a prefillear cuando se llega por deep link (`?categoryId=`).
  final int? initialCategoryId;

  @override
  ConsumerState<ExpenseFormView> createState() => _ExpenseFormViewState();
}

class _ExpenseFormViewState extends ConsumerState<ExpenseFormView> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _dateController;
  DateTime _selectedDate = DateTime.now();
  int? _selectedCategoryId;
  bool _isSubmitting = false;

  bool get isEditing => widget.expense != null;

  bool get _saving => _isSubmitting;

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;

    _amountController = TextEditingController(
      text: expense == null
          ? ''
          : FormValidators.formatAmountInput(expense.amount),
    );
    _descriptionController = TextEditingController(
      text: expense?.description ?? '',
    );
    _selectedCategoryId = expense?.categoryId ?? widget.initialCategoryId;
    _selectedDate = expense?.date ?? DateTime.now();
    _dateController = TextEditingController(
      text: formatHumanDate(_selectedDate),
    );
  }

  void _onCategoryIdChanged(int? id) {
    if (id == -1 || id == null) {
      // Async bottom-sheet creation handled in a separate fire-and-forget call.
      unawaited(_handleCreateCategory(context, ref));
      return;
    }
    setState(() => _selectedCategoryId = id);
  }

  Future<void> _handleCreateCategory(BuildContext ctx, WidgetRef r) async {
    final newId = await showCreateCategorySheet(context: ctx, ref: r);
    if (mounted) {
      setState(() => _selectedCategoryId = newId);
    }
  }

  @override
  void didUpdateWidget(covariant ExpenseFormView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCategoryId != oldWidget.initialCategoryId) {
      setState(() {
        _selectedCategoryId =
            widget.expense?.categoryId ?? widget.initialCategoryId;
      });
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    _dateController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('es', 'AR'),
    );
    if (picked != null && mounted) {
      _dateController.text = formatHumanDate(picked);
      setState(() => _selectedDate = picked);
    }
  }

  /// Cierra el form: `pop` si hay ruta empujada en el branch de Expenses
  /// (evita que `go(home)` deje el form en el stack del shell branch).
  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      ref.read(navigatorProvider).go(AppRoute.home.path);
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_selectedCategoryId == null) {
      context.showErrorSnackBar('Elegí una categoría');
      return;
    }

    final amount = FormValidators.parseAmount(_amountController.text);
    if (amount == null) {
      context.showErrorSnackBar('Ingresá un monto válido');
      return;
    }

    final description = _descriptionController.text.trim();
    final categoryId = _selectedCategoryId!; // non-null: checked above
    final expenseId = widget.expense?.id;
    setState(() => _isSubmitting = true);
    try {
      final success = await ref
          .read(expenseControllerProvider.notifier)
          .submitExpense(
            amount: amount,
            description: description.isEmpty ? null : description,
            categoryId: categoryId,
            date: _selectedDate,
            expenseId: expenseId,
          );

      if (!mounted) {
        return;
      }

      if (success) {
        context.showSuccessSnackBar(
          isEditing ? 'Gasto actualizado' : 'Gasto creado',
        );
        _close();
      } else {
        // El controller deja el failure en su estado; traducido a un mensaje
        // accionable en vez de un texto técnico.
        final error = ref.read(expenseControllerProvider).error;
        context.showErrorSnackBar(
          error == null ? 'Error al guardar el gasto' : friendlyError(error),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  /// Envoltorio para slots `VoidCallback`: `_submit` nunca deja escapar el
  /// Future (future-drop hole).
  void _submitGuarded() {
    unawaited(
      _submit().catchError((Object e, StackTrace st) {
        debugPrint('Expense submit error: $e\n$st');
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Clear a stale selection (e.g. deep-link categoryId that no longer
    // exists) once categories finish loading. Registered in build, not
    // initState, so the first frame is not lost.
    ref.listen<AsyncValue<List<Category>>>(categoryControllerProvider, (
      previous,
      next,
    ) {
      final categories = next.value;
      final selected = _selectedCategoryId;
      if (categories == null || selected == null) {
        return;
      }
      if (categories.any((category) => category.id == selected)) {
        return;
      }
      setState(() => _selectedCategoryId = null);
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Editar gasto' : 'Nuevo gasto'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver',
          onPressed: _close,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Hero: monto centrado ──
              _AmountHero(controller: _amountController, saving: _saving),
              const SizedBox(height: 12),

              // ── Categoría ──
              _CategoryCard(
                selectedCategoryId: _selectedCategoryId,
                enabled: !_saving,
                onChanged: _onCategoryIdChanged,
              ),
              const SizedBox(height: 12),

              // ── Fecha ──
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 4,
                  ),
                  child: _DateField(
                    controller: _dateController,
                    enabled: !_saving,
                    onTap: _pickDate,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // ── Descripción ──
              _DescriptionCard(
                controller: _descriptionController,
                enabled: !_saving,
                onSubmitted: _saving ? null : _submitGuarded,
              ),
              const SizedBox(height: 32),

              // ── CTA ──
              ElevatedButton(
                onPressed: _saving ? null : _submitGuarded,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Guardar gasto'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _saving ? null : _close,
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sub-widgets extraídos (dumb, StatelessWidget)
// ---------------------------------------------------------------------------

/// Tarjeta de selección de categoría con botón para crear nueva.
class _CategoryCard extends StatelessWidget {
  const new({
    required this.selectedCategoryId,
    required this.enabled,
    required this.onChanged,
  });

  final int? selectedCategoryId;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: CategoryDropdown(
          selectedCategoryId: selectedCategoryId,
          enabled: enabled,
          onChanged: onChanged,
          kindFilter: const {CategoryKind.expense},
        ),
      ),
    );
  }
}

/// Tarjeta de campo de texto para la descripción opcional.
class _DescriptionCard extends StatelessWidget {
  const new({
    required this.controller,
    required this.enabled,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: TextFormField(
          controller: controller,
          decoration: InputDecoration(
            labelText: 'Descripción (opcional)',
            hintText: 'Ej: Compra en el supermercado, etc.',
            hintStyle: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          maxLines: 3,
          maxLength: FormValidators.descriptionMaxLength,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => onSubmitted?.call(),
          enabled: enabled,
          validator: FormValidators.description,
        ),
      ),
    );
  }
}

/// Sección hero: monto grande centrado con prefijo `$`.
class _AmountHero extends StatelessWidget {
  const new({required this.controller, required this.saving});

  final TextEditingController controller;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Text(
              'Monto',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: controller,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.attach_money),
                hintText: '0,00',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                filled: false,
                errorMaxLines: 2,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [CurrencyTextInputFormatter()],
              textInputAction: TextInputAction.next,
              autofocus: true,
              enabled: !saving,
              validator: FormValidators.amount,
            ),
          ],
        ),
      ),
    );
  }
}

/// Campo de fecha con display humanizado.
class _DateField extends StatelessWidget {
  const new({
    required this.controller,
    required this.enabled,
    required this.onTap,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      readOnly: true,
      decoration: const InputDecoration(
        labelText: 'Fecha',
        prefixIcon: Icon(Icons.calendar_today),
      ),
      enabled: enabled,
      onTap: enabled ? onTap : null,
    );
  }
}
