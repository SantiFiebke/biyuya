import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';

/// Result of a single [IncomeSyncService.flush] run.
class SyncSummary {
  const SyncSummary({this.synced = 0, this.failed = 0, this.errors = const []});

  final int synced;
  final int failed;
  final List<String> errors;
}

/// Flushes the pending-income outbox to the backend.
///
/// ponytail: no attempt tracking/backoff — every trigger retries the whole
/// queue. Add per-item attempts + exponential backoff if a poison item ever
/// blocks the queue in practice.
class IncomeSyncService {
  IncomeSyncService(this._repository, this._store);

  final IncomeRepositoryBase _repository;
  final PendingIncomeStore _store;

  bool _isSyncing = false;

  bool get isSyncing => _isSyncing;

  Future<SyncSummary> flush() async {
    if (_isSyncing) {
      return const SyncSummary();
    }
    _isSyncing = true;
    try {
      final pending = await _store.load();
      var synced = 0;
      final errors = <String>[];

      for (final income in pending) {
        final clientId = income.clientId;
        final userUuid = income.userUuid;
        if (clientId == null || userUuid == null) {
          errors.add('Ingreso sin clientId/userUuid, se mantiene en cola');
          continue;
        }

        final result = await _repository.createIncome(
          amount: income.amount,
          date: income.date,
          householdId: income.householdId,
          categoryId: income.categoryId,
          userUuid: userUuid,
          description: income.description,
          clientId: clientId,
        );

        switch (result) {
          case Success():
            await _store.remove(clientId);
            synced++;
          case Error(:final error):
            errors.add(error.message);
        }
      }

      return SyncSummary(synced: synced, failed: errors.length, errors: errors);
    } finally {
      _isSyncing = false;
    }
  }
}
