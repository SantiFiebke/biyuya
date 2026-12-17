import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_by_id_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ExpenseDetailView extends ConsumerWidget {
  const new({required this.expenseId, super.key});

  /// Nullable because a deep link may target a non-existent or yet-to-load expense.
  final int? expenseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = expenseId;

    // Lazy load: trigger when view mounts and re-subscribes on expenseId change.
    if (id != null) {
      unawaited(
        ref.read(expenseByIdProvider(id: id).future).catchError((
          Object e,
          StackTrace st,
        ) {
          debugPrint('Expense load error: $e\n$st');
          return null;
        }),
      );
    }

    final expenseAsync = id != null
        ? ref.watch(expenseByIdProvider(id: id))
        : const AsyncValue<Expense?>.loading();

    // Los tres estados comparten AppBar: la pantalla nunca pierde el back.
    return expenseAsync.when(
      data: (expense) {
        if (expense == null) {
          return const _DetailScaffold(
            child: EmptyView(
              title: 'Gasto no encontrado',
              message: 'Puede que se haya eliminado',
            ),
          );
        }
        return _DetailViewContent(expense: expense);
      },
      loading: () => const _DetailScaffold(
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => _DetailScaffold(
        child: ErrorView(
          title: 'No se pudo cargar el gasto',
          message: friendlyError(error),
          retryLabel: id == null ? null : 'Reintentar',
          onRetry: id == null
              ? null
              : () => ref.invalidate(expenseByIdProvider(id: id)),
        ),
      ),
    );
  }
}

/// AppBar + body shell shared by the loading/error/not-found states.
class _DetailScaffold extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detalle del gasto')),
      body: child,
    );
  }
}

class _DetailViewContent extends ConsumerWidget {
  const new({required this.expense});

  final Expense expense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref
        .watch(categoryControllerProvider)
        .value
        ?.where((c) => c.id == expense.categoryId)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle del gasto'),
        actions: [
          // A pending (offline) expense cannot be edited — the controller's
          // update path returns false for it; only synced rows offer Editar.
          if (expense.syncStatus == ExpenseSyncStatus.synced)
            _EditButton(expense: expense),
          if (expense.syncStatus != ExpenseSyncStatus.synced)
            _DiscardPendingButton(expense: expense),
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
                    amount: expense.amount,
                    style: Theme.of(context).textTheme.headlineLarge,
                    color: Theme.of(context).extension<AppColors>()?.expense,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Details
            _DetailRow(
              label: 'Descripción',
              value: expense.description ?? 'Sin descripción',
            ),
            const Divider(height: 32),
            _DetailRow(
              label: 'Categoría',
              value: category?.name ?? 'Sin categoría',
            ),
            const Divider(height: 32),
            _DetailRow(label: 'Fecha', value: formatHumanDate(expense.date)),
            const Divider(height: 32),
            _DetailRow(
              label: 'Registrado por',
              value: expense.userName ?? 'Desconocido',
            ),
          ],
        ),
      ),
    );
  }
}

class _EditButton extends ConsumerWidget {
  const new({required this.expense});

  final Expense expense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(Icons.edit_outlined),
      tooltip: 'Editar',
      onPressed: () {
        final future = context.push(
          AppRoute.expenseEdit(expense.id.toString()),
          extra: expense,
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

class _DiscardPendingButton extends ConsumerWidget {
  const new({required this.expense});

  final Expense expense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(Icons.delete_outline),
      tooltip: 'Descartar',
      onPressed: () async {
        final clientId = expense.clientId;
        if (clientId == null) {
          return;
        }
        await ref
            .read(expenseControllerProvider.notifier)
            .discardPending(clientId);
        if (context.mounted) {
          context.pop();
        }
      },
    );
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
