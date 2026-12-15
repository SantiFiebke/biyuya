import 'dart:async';

import 'package:biyuya/src/core/presentation/dialogs/confirm_action_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_list_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/widgets/assign_to_goal_button.dart';
import 'package:biyuya/src/features/incomes/provider/income_by_id_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class IncomeDetailView extends ConsumerWidget {
  const IncomeDetailView({required this.incomeId, super.key});

  /// Nullable because a deep link may target a non-existent or yet-to-load
  /// income.
  final int? incomeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = incomeId;
    if (id == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    // Lazy load: trigger when view mounts and re-subscribes on id change.
    unawaited(
      ref.read(incomeByIdProvider(id: id).future).catchError((
        Object e,
        StackTrace st,
      ) {
        debugPrint('Income load error: $e\n$st');
        return null;
      }),
    );

    final incomeAsync = ref.watch(incomeByIdProvider(id: id));

    return incomeAsync.when(
      data: (income) {
        if (income == null) {
          return const Scaffold(
            body: Center(child: Text('Ingreso no encontrado')),
          );
        }
        return _DetailViewContent(income: income);
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => Scaffold(
        body: ErrorView(
          title: 'No se pudo cargar el ingreso',
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(incomeByIdProvider(id: id)),
        ),
      ),
    );
  }
}

class _DetailViewContent extends ConsumerWidget {
  const _DetailViewContent({required this.income});

  final Income income;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories =
        ref.watch(categoryControllerProvider).value ?? const <Category>[];
    Category? category;
    for (final candidate in categories) {
      if (candidate.id == income.categoryId) {
        category = candidate;
      }
    }
    final incomeColor = Theme.of(context).extension<AppColors>()?.income;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle del ingreso'),
        actions: [
          // A pending (offline) income cannot be edited — the controller's
          // update path returns false for it; only synced rows offer Editar.
          if (income.syncStatus == IncomeSyncStatus.synced)
            _EditButton(income: income),
          _DeleteButton(income: income),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Amount card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: AmountText(
                    amount: income.amount,
                    color: incomeColor,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Details
            _DetailRow(
              label: 'Descripción',
              value: income.description ?? 'Sin descripción',
            ),
            const Divider(height: 32),
            _DetailRow(
              label: 'Categoría',
              value: category?.name ?? 'Sin categoría',
            ),
            const Divider(height: 32),
            _DetailRow(label: 'Fecha', value: formatHumanDate(income.date)),
            const Divider(height: 32),
            _DetailRow(label: 'Registrado por', value: income.userName ?? '-'),

            // Solo los ingresos sincronizados pueden vincularse: los pending
            // offline tienen id local negativo (aún no existe la fila remota).
            if (income.syncStatus == IncomeSyncStatus.synced)
              AssignToGoalButton(
                incomeId: income.id,
                incomeAmount: income.amount,
              ),
          ],
        ),
      ),
    );
  }
}

class _EditButton extends StatelessWidget {
  const _EditButton({required this.income});

  final Income income;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.edit_outlined),
      tooltip: 'Editar',
      onPressed: () {
        final future = context.push(
          AppRoute.incomeEdit(income.id.toString()),
          extra: income,
        );
        unawaited(
          future.catchError((Object e, StackTrace st) {
            debugPrint('Edit navigation error: $e\n$st');
            return null;
          }),
        );
      },
    );
  }
}

class _DeleteButton extends ConsumerWidget {
  const _DeleteButton({required this.income});

  final Income income;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(Icons.delete_outline),
      tooltip: 'Eliminar',
      onPressed: () async {
        final confirmed = await showConfirmActionDialog(
          context: context,
          title: 'Eliminar ingreso',
          content:
              '¿Estás segura de que querés eliminar este ingreso de \$${income.amount.toStringAsFixed(2)}?',
          confirmLabel: 'Eliminar',
          isDestructive: true,
        );
        if (!confirmed || !context.mounted) {
          return;
        }
        final ok = await ref
            .read(incomeControllerProvider.notifier)
            .deleteIncome(id: income.id);
        if (!ok || !context.mounted) {
          return;
        }
        unawaited(ref.read(incomeListControllerProvider.notifier).refresh());
        context
          ..showSuccessSnackBar('Ingreso eliminado')
          ..pop();
      },
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text(value, style: Theme.of(context).textTheme.bodyLarge),
      ],
    );
  }
}
