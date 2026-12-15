import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/data/sync/income_sync_service.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'income_sync_providers.g.dart';

@riverpod
PendingIncomeStore pendingIncomeStore(Ref ref) => const PendingIncomeStore();

@riverpod
IncomeSyncService incomeSyncService(Ref ref) => IncomeSyncService(
  ref.watch(incomeRepositoryProvider),
  ref.watch(pendingIncomeStoreProvider),
);
