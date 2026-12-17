import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/expense_merge.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:biyuya/src/features/expenses/provider/expense_sync_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'expenses_by_month_provider.g.dart';

@riverpod
Future<List<Expense>> expensesByMonth(
  Ref ref, {
  required int year,
  required int month,
}) async {
  final householdId = ref
      .watch(authSessionControllerProvider)
      .value
      ?.householdIdValue;
  if (householdId == null) {
    return const <Expense>[];
  }

  final pendingStore = ref.watch(pendingExpenseStoreProvider);
  final repository = ref.watch(expenseRepositoryProvider);

  final pending = await pendingStore.load();
  final pendingForMonth = expensesForMonth(pending, year, month);

  final result = await repository.getExpensesByMonth(
    householdId: householdId,
    year: year,
    month: month,
  );

  return _withoutPendingDeletes(
    ref,
    result.when<List<Expense>>(
      (synced) => mergeExpensesByDateDesc(synced, pendingForMonth),
      // Offline: keep month-scoped outbox entries visible instead of erroring.
      (_) => pendingForMonth,
    ),
  );
}

/// Quita las filas con borrado diferido abierto en [ExpenseController]: sin
/// esto el mes las re-emitiría mientras corre la ventana de undo.
List<Expense> _withoutPendingDeletes(Ref ref, List<Expense> expenses) {
  if (!ref.read(expenseControllerProvider.exists)) {
    return expenses;
  }
  final pending = ref.read(expenseControllerProvider.notifier).pendingDeleteIds;
  if (pending.isEmpty) {
    return expenses;
  }
  return expenses.where((e) => !pending.contains(e.id)).toList();
}
