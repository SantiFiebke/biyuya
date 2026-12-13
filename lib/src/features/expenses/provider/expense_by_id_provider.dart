import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'expense_by_id_provider.g.dart';

/// Provider that loads a single expense by its ID. Auto-dispose per-id cache.
@riverpod
class ExpenseById extends _$ExpenseById {
  @override
  Future<Expense?> build({required int id}) {
    final repository = ref.watch(expenseRepositoryProvider);
    // Unwrap Result via .when<T>. Using named fn to anchor ErrorCallback type.
    return repository
        .getExpenseById(id: id)
        .then((r) => r.when((d) => d, handleError));
  }
}

Expense? handleError(ExpenseFailure fail, [StackTrace? _]) =>
    throw StateError(fail.toString());
