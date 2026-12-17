import 'dart:async';

import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/widgets/assign_to_goal_button.dart';
import 'package:biyuya/src/features/incomes/provider/income_by_id_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class IncomeDetailView extends ConsumerWidget {
  const new({required this.incomeId, super.key});

  /// Nullable because a deep link may target a non-existent or yet-to-load
  /// income.
  final int? incomeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = incomeId;
    if (id == null) {
      return const _DetailScaffold(
        child: Center(child: CircularProgressIndicator()),
      );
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
          return _DetailScaffold(
            child: EmptyView(
              title: 'Ingreso no encontrado',
              message: 'Puede que ya no exista o se haya eliminado',
              actionLabel: 'Volver',
              onAction: () => context.pop(),
            ),
          );
        }
        return _DetailViewContent(income: income);
      },
      loading: () => const _DetailScaffold(
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => _DetailScaffold(
        child: ErrorView(
          title: 'No se pudo cargar el ingreso',
          message: friendlyError(error),
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(incomeByIdProvider(id: id)),
        ),
      ),
    );
  }
}

/// AppBar + body shell shared by the loading, not-found and error states.
class _DetailScaffold extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detalle del ingreso')),
      body: child,
    );
  }
}

class _DetailViewContent extends ConsumerWidget {
  const new({required this.income});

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
  const new({required this.income});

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
  const new({required this.income});

  final Income income;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(Icons.delete_outline),
      tooltip: 'Eliminar',
      onPressed: () => unawaited(_delete(context, ref)),
    );
  }

  /// Borrado diferido sin diálogo: la fila desaparece ya y el commit real
  /// ocurre al vencer la ventana de undo.
  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await ref
        .read(incomeControllerProvider.notifier)
        .deleteIncome(id: income.id);
    if (!context.mounted) {
      return;
    }
    if (!ok) {
      context.showErrorSnackBar(
        'No se pudo eliminar el ingreso. Intentá de nuevo.',
      );
      return;
    }
    // El snackbar se muestra antes del pop: ScaffoldMessenger.of devuelve el
    // messenger raíz, así que sobrevive al cierre de la ruta. El WidgetRef de
    // esta ruta no: el container es lo que queda vivo para releer el provider
    // al tocar Deshacer (el notifier capturado puede estar ya descartado).
    final container = ProviderScope.containerOf(context, listen: false);
    context
      ..showUndoSnackBar(
        'Ingreso eliminado',
        () => unawaited(
          container
              .read(incomeControllerProvider.notifier)
              .undoDelete(income.id),
        ),
      )
      ..pop();
  }
}

class _DetailRow extends StatelessWidget {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Text(value, style: Theme.of(context).textTheme.bodyLarge),
      ],
    );
  }
}
