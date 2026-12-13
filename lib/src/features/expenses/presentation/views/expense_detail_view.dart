import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_by_id_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class ExpenseDetailView extends ConsumerWidget {
  const ExpenseDetailView({required this.expenseId, super.key});

  /// Nullable because a deep link may target a non-existent or yet-to-load expense.
  final int? expenseId;

  static final _amountFormat = NumberFormat.currency(
    locale: 'es_AR',
    symbol: r'$',
    decimalDigits: 2,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Lazy load: trigger when view mounts and re-subscribes on expenseId change.
    if (expenseId != null) {
      unawaited(
        ref.read(expenseByIdProvider(id: expenseId!).future).catchError((
          Object e,
          StackTrace st,
        ) {
          debugPrint('Expense load error: $e\n$st');
          return null;
        }),
      );
    }

    final expenseAsync = expenseId != null
        ? ref.watch(expenseByIdProvider(id: expenseId!))
        : const AsyncValue<Expense?>.loading();

    return expenseAsync.when(
      data: (expense) {
        if (expense == null) {
          return const Scaffold(
            body: Center(child: Text('Gasto no encontrado')),
          );
        }
        return _DetailViewContent(expense: expense);
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => const Scaffold(
        body: Center(child: Text('No se pudo cargar el gasto')),
      ),
    );
  }
}

class _DetailViewContent extends ConsumerWidget {
  const _DetailViewContent({required this.expense});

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
                  child: Text(
                    ExpenseDetailView._amountFormat.format(expense.amount),
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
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
  const _EditButton({required this.expense});

  final Expense expense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(Icons.edit_outlined),
      tooltip: 'Editar',
      onPressed: () {
        final future = context.push(
          AppRoute.expenseEdit(expense.id.toString()),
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
  const _DiscardPendingButton({required this.expense});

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
