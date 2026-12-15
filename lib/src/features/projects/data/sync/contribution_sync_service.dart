import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';

/// Result of a single [ContributionSyncService.flush] run.
class SyncSummary {
  const SyncSummary({this.synced = 0, this.failed = 0, this.errors = const []});

  final int synced;
  final int failed;
  final List<String> errors;
}

/// Flushes the pending-contribution outbox to the backend.
///
/// ponytail: no attempt tracking/backoff — every trigger retries the whole
/// queue. Add per-item attempts + exponential backoff if a poison item ever
/// blocks the queue in practice.
class ContributionSyncService {
  ContributionSyncService(this._repository, this._store);

  final ProjectRepositoryBase _repository;
  final PendingContributionStore _store;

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

      for (final contribution in pending) {
        final clientId = contribution.clientId;
        final userUuid = contribution.userUuid;
        if (clientId == null || userUuid == null) {
          errors.add('Aporte sin clientId/userUuid, se mantiene en cola');
          continue;
        }

        final result = await _repository.createContribution(
          householdId: contribution.householdId,
          projectId: contribution.projectId,
          amount: contribution.amount,
          date: contribution.date,
          userUuid: userUuid,
          description: contribution.description,
          incomeId: contribution.incomeId,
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
