import 'dart:async';

import 'package:biyuya/src/core/presentation/dialogs/confirm_action_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/sheet_header.dart';
import 'package:biyuya/src/features/incomes/provider/incomes_by_month_provider.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/contribution_controller.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Dirección de un movimiento del historial de una meta.
enum _EntryDirection { contribution, withdrawal }

/// Hoja modal de alta/edición de un movimiento de una meta.
///
/// Tres modos:
/// * create desde el detalle: proyecto fijo, vínculo a ingreso opcional.
/// * create desde un ingreso: ingreso y monto fijos, meta elegible.
/// * edit: la entrada prellena todo y habilita el borrado.
abstract final class ProjectEntrySheet {
  static Future<void> show(
    BuildContext context, {
    int? projectId,
    String? projectName,
    int? incomeId,
    double? incomeAmount,
    ProjectContribution? entry,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ProjectEntrySheetBody(
        projectId: projectId,
        projectName: projectName,
        incomeId: incomeId,
        incomeAmount: incomeAmount,
        entry: entry,
      ),
    );
  }
}

class _ProjectEntrySheetBody extends ConsumerStatefulWidget {
  const new({
    this.projectId,
    this.projectName,
    this.incomeId,
    this.incomeAmount,
    this.entry,
  });

  final int? projectId;
  final String? projectName;
  final int? incomeId;
  final double? incomeAmount;
  final ProjectContribution? entry;

  @override
  ConsumerState<_ProjectEntrySheetBody> createState() =>
      _ProjectEntrySheetBodyState();
}

class _ProjectEntrySheetBodyState
    extends ConsumerState<_ProjectEntrySheetBody> {
  final _formKey = GlobalKey<FormState>();

  /// Una sola lectura del reloj para fechas y selector de ingresos del mes.
  final DateTime _now = DateTime.now();

  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _dateController;
  DateTime? _selectedDate;
  _EntryDirection _direction = _EntryDirection.contribution;
  int? _incomeId;
  int? _projectId;
  bool _saving = false;

  bool get _isEditing => widget.entry != null;

  /// Desde un ingreso el vínculo no se puede cambiar.
  bool get _incomeLocked => widget.incomeId != null;

  /// Desde un ingreso sin meta fija: hay que elegir la meta destino.
  bool get _needsProjectPick => widget.incomeId != null && widget.entry == null;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _projectId = widget.projectId ?? entry?.projectId;
    _incomeId = entry?.incomeId ?? widget.incomeId;
    _direction = entry != null && entry.amount < 0
        ? _EntryDirection.withdrawal
        : _EntryDirection.contribution;
    final amount = entry?.amount.abs() ?? widget.incomeAmount;
    _amountController = TextEditingController(
      text: amount == null ? '' : FormValidators.formatAmountInput(amount),
    );
    _descriptionController = TextEditingController(
      text: entry?.description ?? '',
    );
    _selectedDate = entry?.date ?? _now;
    _dateController = TextEditingController(
      text: formatHumanDate(_selectedDate ?? _now),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    _dateController.dispose();
    super.dispose();
  }

  void _onDirectionChanged(_EntryDirection direction) =>
      setState(() => _direction = direction);

  void _onIncomeChanged(int? incomeId) => setState(() => _incomeId = incomeId);

  void _onProjectChanged(int? projectId) =>
      setState(() => _projectId = projectId);

  Future<void> _pickDate() async {
    final selected = _selectedDate;
    // Una fecha futura server-side violaría el assert de lastDate; clampeamos
    // solo el initialDate del picker, no la fecha guardada.
    final initialDate = selected != null && selected.isAfter(_now)
        ? _now
        : selected ?? _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: _now,
      locale: const Locale('es', 'AR'),
    );
    if (picked == null || !mounted) {
      return;
    }
    _dateController.text = formatHumanDate(picked);
    setState(() => _selectedDate = picked);
  }

  void _onSubmit() {
    unawaited(
      _submit().catchError((Object e, StackTrace st) {
        debugPrint('Contribution save error: $e\n$st');
      }),
    );
  }

  void _onDelete() {
    unawaited(
      _delete().catchError((Object e, StackTrace st) {
        debugPrint('Contribution delete error: $e\n$st');
      }),
    );
  }

  Future<void> _submit() async {
    if (_saving) {
      return;
    }
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    final parsed = FormValidators.parseAmount(_amountController.text);
    if (parsed == null) {
      context.showErrorSnackBar('Ingresá un monto válido');
      return;
    }
    final projectId = _projectId;
    if (projectId == null) {
      context.showErrorSnackBar('Elegí una meta');
      return;
    }

    final description = _descriptionController.text.trim();
    // Retiro → monto negativo al persistir; aporte → positivo.
    final amount = _direction == _EntryDirection.withdrawal ? -parsed : parsed;
    final date = _selectedDate ?? _now;
    final entry = widget.entry;

    setState(() => _saving = true);
    final notifier = ref.read(
      contributionControllerProvider(projectId: projectId).notifier,
    );
    try {
      final ok = entry == null
          ? await notifier.createContribution(
              amount: amount,
              date: date,
              description: description.isEmpty ? null : description,
              incomeId: _incomeId,
            )
          : await notifier.updateContribution(
              id: entry.id,
              amount: amount,
              date: date,
              description: description.isEmpty ? null : description,
              incomeId: _incomeId,
            );
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);

      if (!ok) {
        final error = ref
            .read(contributionControllerProvider(projectId: projectId))
            .error;
        context.showErrorSnackBar(
          error == null
              ? 'No se pudo guardar el movimiento'
              : friendlyError(error),
        );
        return;
      }
      context.showSuccessSnackBar(
        entry == null ? 'Movimiento agregado' : 'Movimiento actualizado',
      );
      Navigator.of(context).pop();
    } finally {
      // El await pudo lanzar: el spinner no puede quedar trabado.
      if (mounted && _saving) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _delete() async {
    final entry = widget.entry;
    if (entry == null) {
      return;
    }

    final confirmed = await showConfirmActionDialog(
      context: context,
      title: 'Eliminar movimiento',
      content: '¿Querés eliminar este movimiento del historial de la meta?',
      confirmLabel: 'Eliminar',
      isDestructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }

    setState(() => _saving = true);
    try {
      final ok = await ref
          .read(
            contributionControllerProvider(projectId: entry.projectId).notifier,
          )
          .deleteContribution(id: entry.id);
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);

      if (!ok) {
        final error = ref
            .read(contributionControllerProvider(projectId: entry.projectId))
            .error;
        context.showErrorSnackBar(
          error == null
              ? 'No se pudo eliminar el movimiento'
              : friendlyError(error),
        );
        return;
      }
      context.showSuccessSnackBar('Movimiento eliminado');
      Navigator.of(context).pop();
    } finally {
      // El await pudo lanzar: el spinner no puede quedar trabado.
      if (mounted && _saving) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final projectName = widget.projectName;

    // Mantiene vivo el controller mientras el sheet está abierto: más abajo
    // solo se lee con `ref.read(...notifier)`, y un autoDispose a mitad del
    // await devolvía false aunque el aporte ya estaba en el outbox (mismo
    // criterio que los forms, que sí watchean su controller).
    final controllerProjectId = _projectId;
    if (controllerProjectId != null) {
      ref.watch(contributionControllerProvider(projectId: controllerProjectId));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetHeader(
          title: _isEditing ? 'Editar movimiento' : 'Nuevo movimiento',
          onClose: () => Navigator.of(context).pop(),
        ),
        Flexible(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              16,
              8,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (projectName != null) ...[
                      Text(
                        projectName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    _DirectionSelector(
                      direction: _direction,
                      enabled: !_saving,
                      onChanged: _onDirectionChanged,
                    ),
                    const SizedBox(height: 16),
                    _AmountHero(
                      controller: _amountController,
                      direction: _direction,
                      enabled: !_saving,
                    ),
                    const SizedBox(height: 12),
                    _DateField(
                      controller: _dateController,
                      enabled: !_saving,
                      onTap: _pickDate,
                    ),
                    const SizedBox(height: 12),
                    _DescriptionField(
                      controller: _descriptionController,
                      enabled: !_saving,
                    ),
                    const SizedBox(height: 12),
                    if (_incomeLocked)
                      const _LinkedIncomeCard(label: 'Vinculado a este ingreso')
                    else if (widget.entry?.incomeId != null)
                      const _LinkedIncomeCard(label: 'Vinculado a un ingreso')
                    else
                      _IncomeLinkField(
                        now: _now,
                        selectedIncomeId: _incomeId,
                        enabled: !_saving,
                        onChanged: _onIncomeChanged,
                      ),
                    if (_needsProjectPick) ...[
                      const SizedBox(height: 12),
                      _ProjectSelector(
                        selectedProjectId: _projectId,
                        enabled: !_saving,
                        onChanged: _onProjectChanged,
                      ),
                    ],
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: _saving ? null : _onSubmit,
                      child: _saving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_ctaLabel),
                    ),
                    if (_isEditing) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _saving ? null : _onDelete,
                        child: Text(
                          'Eliminar este movimiento',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String get _ctaLabel {
    if (_isEditing) {
      return 'Guardar cambios';
    }
    return _direction == _EntryDirection.withdrawal
        ? 'Confirmar retiro'
        : 'Confirmar aporte';
  }
}

/// Selector Aporte | Retiro (48dp, accesible).
class _DirectionSelector extends StatelessWidget {
  const new({
    required this.direction,
    required this.enabled,
    required this.onChanged,
  });

  final _EntryDirection direction;
  final bool enabled;
  final ValueChanged<_EntryDirection> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tipo de movimiento',
      container: true,
      child: SegmentedButton<_EntryDirection>(
        style: const ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
        ),
        segments: const [
          ButtonSegment(
            value: _EntryDirection.contribution,
            label: Text('Aporte'),
            icon: Icon(Icons.arrow_downward),
          ),
          ButtonSegment(
            value: _EntryDirection.withdrawal,
            label: Text('Retiro'),
            icon: Icon(Icons.arrow_upward),
          ),
        ],
        selected: {direction},
        onSelectionChanged: enabled
            ? (selection) {
                if (selection.isEmpty) {
                  return;
                }
                onChanged(selection.first);
              }
            : null,
      ),
    );
  }
}

/// Monto grande centrado con preview de la acción.
class _AmountHero extends StatelessWidget {
  const new({
    required this.controller,
    required this.direction,
    required this.enabled,
  });

  final TextEditingController controller;
  final _EntryDirection direction;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verb = direction == _EntryDirection.withdrawal
        ? 'Retirás'
        : 'Aportás';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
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
              autofocus: true,
              textInputAction: TextInputAction.next,
              enabled: enabled,
              validator: FormValidators.amount,
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (_, value, _) {
                final parsed = FormValidators.parseAmount(value.text);
                if (parsed == null) {
                  return const SizedBox(height: 20);
                }
                return Text(
                  '$verb \$${AmountText.formatAmount(parsed)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Campo de fecha read-only con display humanizado.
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
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: TextFormField(
          controller: controller,
          readOnly: true,
          decoration: const InputDecoration(
            labelText: 'Fecha',
            prefixIcon: Icon(Icons.calendar_today),
          ),
          enabled: enabled,
          onTap: enabled ? onTap : null,
        ),
      ),
    );
  }
}

/// Nota opcional del movimiento.
class _DescriptionField extends StatelessWidget {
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
            labelText: 'Nota (opcional)',
            hintText: 'Ej: ahorro del aguinaldo',
            hintStyle: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          maxLines: 2,
          maxLength: FormValidators.descriptionMaxLength,
          textCapitalization: TextCapitalization.sentences,
          enabled: enabled,
          validator: FormValidators.description,
        ),
      ),
    );
  }
}

/// Card read-only para el vínculo a un ingreso ya fijado.
class _LinkedIncomeCard extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.receipt_long_outlined),
        title: Text(label, style: theme.textTheme.bodyLarge),
        subtitle: const Text('El monto ya está vinculado a ese ingreso'),
      ),
    );
  }
}

/// Selector del ingreso del mes al que se vincula el aporte.
class _IncomeLinkField extends ConsumerWidget {
  const new({
    required this.now,
    required this.selectedIncomeId,
    required this.enabled,
    required this.onChanged,
  });

  final DateTime now;
  final int? selectedIncomeId;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final incomesAsync = ref.watch(
      incomesByMonthProvider(year: now.year, month: now.month),
    );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vincular a un ingreso',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            incomesAsync.when(
              data: (incomes) => incomes.isEmpty
                  ? Text(
                      'No hay ingresos este mes',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : DropdownButton<int?>(
                      value: selectedIncomeId,
                      isExpanded: true,
                      hint: const Text('Sin vínculo'),
                      onChanged: enabled ? onChanged : null,
                      items: [
                        const DropdownMenuItem<int?>(
                          child: Text('Sin vínculo'),
                        ),
                        for (final income in incomes)
                          DropdownMenuItem<int?>(
                            value: income.id,
                            child: Text(
                              '${income.description ?? 'Ingreso'} · '
                              '\$${AmountText.formatAmount(income.amount)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
              error: (_, _) => Text(
                'No se pudieron cargar los ingresos',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Estado del selector cuando no hay metas activas: ofrece crear una.
class _NoActiveGoalsState extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'No tenés metas activas',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () {
            unawaited(
              context.push(AppRoute.projectNew.path).catchError((
                Object e,
                StackTrace st,
              ) {
                debugPrint('Goal creation navigation error: $e\n$st');
                return null;
              }),
            );
          },
          child: const Text('Crear meta'),
        ),
      ],
    );
  }
}

/// Selector de meta activa (cuando el aporte nace de un ingreso).
class _ProjectSelector extends ConsumerWidget {
  const new({
    required this.selectedProjectId,
    required this.enabled,
    required this.onChanged,
  });

  final int? selectedProjectId;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final overviewAsync = ref.watch(projectsOverviewProvider);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Meta',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            overviewAsync.when(
              data: (overviews) {
                final active = overviews
                    .where(
                      (overview) =>
                          overview.project.status == ProjectStatus.active,
                    )
                    .toList();
                if (active.isEmpty) {
                  return const _NoActiveGoalsState();
                }
                return DropdownButton<int?>(
                  value: selectedProjectId,
                  isExpanded: true,
                  hint: const Text('Elegí una meta'),
                  onChanged: enabled ? onChanged : null,
                  items: [
                    for (final overview in active)
                      DropdownMenuItem<int?>(
                        value: overview.project.id,
                        child: Text(
                          overview.project.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
              error: (_, _) => Text(
                'No se pudieron cargar las metas',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
