import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/income_merge.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'incomes_by_month_provider.g.dart';

@riverpod
Future<List<Income>> incomesByMonth(
  Ref ref, {
  required int year,
  required int month,
}) async {
  final householdId = ref
      .watch(authSessionControllerProvider)
      .value
      ?.householdIdValue;
  if (householdId == null) {
    return const <Income>[];
  }

  final pendingStore = ref.watch(pendingIncomeStoreProvider);
  final repository = ref.watch(incomeRepositoryProvider);

  final pending = await pendingStore.load();
  final pendingForMonth = incomesForMonth(pending, year, month);

  final result = await repository.getIncomesByMonth(
    householdId: householdId,
    year: year,
    month: month,
  );

  return result.when<List<Income>>(
    (synced) => mergeIncomesByDateDesc(synced, pendingForMonth),
    // Offline: keep month-scoped outbox entries visible instead of erroring.
    (_) => pendingForMonth,
  );
}
