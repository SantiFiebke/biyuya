import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'income_by_id_provider.g.dart';

/// Provider that loads a single income by its ID. Auto-dispose per-id cache.
@riverpod
class IncomeById extends _$IncomeById {
  @override
  Future<Income?> build({required int id}) {
    final repository = ref.watch(incomeRepositoryProvider);
    // Unwrap Result via .when<T>. Using named fn to anchor ErrorCallback type.
    return repository
        .getIncomeById(id: id)
        .then((r) => r.when((d) => d, handleError));
  }
}

Income? handleError(IncomeFailure fail, [StackTrace? _]) =>
    throw StateError(fail.toString());
