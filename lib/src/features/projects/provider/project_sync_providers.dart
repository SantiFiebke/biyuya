import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/data/sync/contribution_sync_service.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'project_sync_providers.g.dart';

// keepAlive: una sola instancia por sesión, así el guard `_isSyncing` del
// servicio es global y dos pantallas no flushean el outbox en paralelo.
@Riverpod(keepAlive: true)
PendingContributionStore pendingContributionStore(Ref ref) =>
    const PendingContributionStore();

@Riverpod(keepAlive: true)
ContributionSyncService contributionSyncService(Ref ref) =>
    ContributionSyncService(
      ref.watch(projectRepositoryProvider),
      ref.watch(pendingContributionStoreProvider),
    );
