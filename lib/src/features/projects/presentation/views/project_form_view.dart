import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/category_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/core/presentation/widgets/color_picker_row.dart';
import 'package:biyuya/src/core/presentation/widgets/icon_picker_grid.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/project_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Paleta preseleccionable, derivada una sola vez (no se recalcula por build).
final List<Color> _presetColors = presetCategoryColors
    .map(parseCategoryColor)
    .whereType<Color>()
    .toList();

/// Fecha límite con año: una meta puede vencer más allá del año en curso.
String _formatDeadline(DateTime date) =>
    DateFormat("d 'de' MMMM y", 'es').format(date);

/// Monto objetivo opcional: vacío no es error; si hay valor, aplica
/// [FormValidators.amount] (que ya rechaza 0 y negativos).
String? _optionalAmountValidator(String? value) {
  if (value == null || value.trim().isEmpty) {
    return null;
  }
  return FormValidators.amount(value);
}

/// Form de creación/edición de una meta (`project == null` ⇒ creación).
class ProjectFormView extends ConsumerStatefulWidget {
  const new({super.key, this.project});

  final Project? project;

  @override
  ConsumerState<ProjectFormView> createState() => _ProjectFormViewState();
}

class _ProjectFormViewState extends ConsumerState<ProjectFormView> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _targetController;
  late final TextEditingController _deadlineController;
  late final TextEditingController _descriptionController;
  DateTime? _deadline;
  String? _selectedColor;
  IconData? _selectedIcon;

  bool get isEditing => widget.project != null;

  bool get _saving => ref.watch(projectControllerProvider).isLoading;

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    _nameController = TextEditingController(text: project?.name ?? '');

    final target = project?.targetAmount;
    _targetController = TextEditingController(
      text: target != null && target > 0
          ? FormValidators.formatAmountInput(target)
          : '',
    );

    _deadline = project?.deadline;
    final deadline = _deadline;
    _deadlineController = TextEditingController(
      text: deadline == null ? '' : _formatDeadline(deadline),
    );

    _descriptionController = TextEditingController(
      text: project?.description ?? '',
    );

    _selectedColor = project?.color;

    final icon = project?.icon;
    _selectedIcon = icon == null
        ? null
        : presetIconChoices.firstWhere(
            (choice) => choice.codePoint.toString() == icon,
            orElse: () => iconFromCodePoint(icon),
          );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    _deadlineController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final today = DateTime.now();
    final current = _deadline;
    // Una meta ya vencida se puede re-agendar: el rango baja hasta su fecha.
    final firstDate = current != null && current.isBefore(today)
        ? current
        : today;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? today,
      firstDate: firstDate,
      lastDate: DateTime(today.year + 20, today.month, today.day),
      locale: const Locale('es', 'AR'),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _deadline = picked;
      _deadlineController.text = _formatDeadline(picked);
    });
  }

  void _clearDeadline() {
    setState(() {
      _deadline = null;
      _deadlineController.text = '';
    });
  }

  void _onColorSelected(Color color) {
    final hex = presetCategoryColors.firstWhere(
      (candidate) => parseCategoryColor(candidate) == color,
    );
    // Re-tap del mismo color lo limpia (mismo comportamiento que categorías).
    setState(
      () => _selectedColor = parseCategoryColor(_selectedColor) == color
          ? null
          : hex,
    );
  }

  void _onIconSelected(IconData? icon) => setState(() => _selectedIcon = icon);

  Future<void> _submit() async {
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    double? targetAmount;
    if (_targetController.text.trim().isNotEmpty) {
      targetAmount = FormValidators.parseAmount(_targetController.text);
      // Guard: el validator ya rechaza 0, pero nunca se persiste un 0.
      if (targetAmount == null || targetAmount <= 0) {
        context.showErrorSnackBar('Ingresá un monto válido');
        return;
      }
    }

    final name = _nameController.text.trim();
    final description = _descriptionController.text.trim();
    final icon = _selectedIcon?.codePoint.toString();
    final controller = ref.read(projectControllerProvider.notifier);
    final project = widget.project;

    final success = project == null
        ? await controller.createProject(
            name: name,
            icon: icon,
            color: _selectedColor,
            targetAmount: targetAmount,
            deadline: _deadline,
            description: description.isEmpty ? null : description,
          )
        : await controller.updateProject(
            id: project.id,
            name: name,
            status: project.status,
            icon: icon,
            color: _selectedColor,
            targetAmount: targetAmount,
            deadline: _deadline,
            description: description.isEmpty ? null : description,
          );

    if (!mounted) {
      return;
    }

    if (success) {
      context
        ..showSuccessSnackBar(isEditing ? 'Meta actualizada' : 'Meta creada')
        ..pop();
    } else {
      final error = ref.read(projectControllerProvider).error;
      context.showErrorSnackBar(
        error == null ? 'No se pudo guardar la meta' : friendlyError(error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Editar meta' : 'Nueva meta')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NameCard(controller: _nameController, enabled: !_saving),
              const SizedBox(height: 12),
              _TargetAmountCard(
                controller: _targetController,
                enabled: !_saving,
              ),
              const SizedBox(height: 12),
              _DeadlineCard(
                controller: _deadlineController,
                enabled: !_saving,
                onPick: _pickDeadline,
                onClear: _deadline == null ? null : _clearDeadline,
              ),
              const SizedBox(height: 12),
              _DescriptionCard(
                controller: _descriptionController,
                enabled: !_saving,
              ),
              const SizedBox(height: 24),
              _ColorSection(
                selectedColor: parseCategoryColor(_selectedColor),
                onSelected: _onColorSelected,
              ),
              const SizedBox(height: 24),
              _IconSection(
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
// Sub-widgets extraídos (dumb, StatelessWidget)
// ---------------------------------------------------------------------------

class _NameCard extends StatelessWidget {
  const new({required this.controller, required this.enabled});

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: TextFormField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            prefixIcon: Icon(Icons.label_outline),
          ),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: FormValidators.nameMaxLength,
          enabled: enabled,
          validator: FormValidators.name,
        ),
      ),
    );
  }
}

class _TargetAmountCard extends StatelessWidget {
  const new({required this.controller, required this.enabled});

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: TextFormField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Monto objetivo (opcional)',
            prefixIcon: Icon(Icons.flag_outlined),
            helperText: 'Dejalo vacío si es un fondo libre',
            helperMaxLines: 2,
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          inputFormatters: [CurrencyTextInputFormatter()],
          enabled: enabled,
          validator: _optionalAmountValidator,
        ),
      ),
    );
  }
}

class _DeadlineCard extends StatelessWidget {
  const new({
    required this.controller,
    required this.enabled,
    required this.onPick,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onPick;

  /// `null` oculta el botón de quitar fecha.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final clear = onClear;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: TextFormField(
          controller: controller,
          readOnly: true,
          decoration: InputDecoration(
            labelText: 'Fecha límite (opcional)',
            prefixIcon: const Icon(Icons.event),
            suffixIcon: clear == null
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: 'Quitar fecha',
                    onPressed: enabled ? clear : null,
                  ),
          ),
          enabled: enabled,
          onTap: enabled ? onPick : null,
        ),
      ),
    );
  }
}

class _DescriptionCard extends StatelessWidget {
  const new({required this.controller, required this.enabled});

  final TextEditingController controller;
  final bool enabled;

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
            hintText: 'Ej: Vacaciones, fondo de emergencia, etc.',
            hintStyle: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          maxLines: 3,
          maxLength: FormValidators.descriptionMaxLength,
          textCapitalization: TextCapitalization.sentences,
          enabled: enabled,
          validator: FormValidators.description,
        ),
      ),
    );
  }
}

class _ColorSection extends StatelessWidget {
  const new({required this.selectedColor, required this.onSelected});

  final Color? selectedColor;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Color', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        ColorPickerRow(
          colors: _presetColors,
          selectedColor: selectedColor,
          onSelected: onSelected,
        ),
      ],
    );
  }
}

class _IconSection extends StatelessWidget {
  const new({required this.selectedIcon, required this.onIconSelected});

  final IconData? selectedIcon;
  final ValueChanged<IconData?> onIconSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Ícono', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        IconPickerGrid(
          selectedIcon: selectedIcon,
          onIconSelected: onIconSelected,
        ),
      ],
    );
  }
}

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
                  debugPrint('Project submit error: $e\n$st');
                }),
              );
            },
      child: saving
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(isEditing ? 'Guardar cambios' : 'Crear meta'),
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
