import 'dart:async';

import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/data/sync/contribution_sync_service.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multiple_result/multiple_result.dart';

/// In-memory [PendingContributionStore] — no SharedPreferences.
class FakePendingContributionStore extends PendingContributionStore {
  FakePendingContributionStore([List<ProjectContribution> initial = const []])
    : _items = [...initial];

  final List<ProjectContribution> _items;

  List<ProjectContribution> get items => List.unmodifiable(_items);

  @override
  Future<List<ProjectContribution>> load() async => List.of(_items);

  @override
  Future<void> save(List<ProjectContribution> pending) async {
    _items
      ..clear()
      ..addAll(pending);
  }

  @override
  Future<void> add(ProjectContribution contribution) async =>
      _items.add(contribution);

  @override
  Future<void> remove(String clientId) async =>
      _items.removeWhere((e) => e.clientId == clientId);

  @override
  Future<void> clear() async => _items.clear();
}

/// Fake repo with a pluggable [onCreate] handler and a clientId call log.
class FakeProjectRepository implements ProjectRepositoryBase {
  final List<String?> createdClientIds = [];

  Result<ProjectContribution, ProjectFailure> defaultResult = const Error(
    ProjectFailure('unexpected call'),
  );

  Future<Result<ProjectContribution, ProjectFailure>> Function(String clientId)?
  onCreate;

  @override
  Future<Result<ProjectContribution, ProjectFailure>> createContribution({
    required int householdId,
    required int projectId,
    required double amount,
    required DateTime date,
    required String userUuid,
    String? description,
    int? incomeId,
    String? clientId,
  }) {
    createdClientIds.add(clientId);
    final handler = onCreate;
    if (handler != null) {
      return handler(clientId!);
    }
    return Future<Result<ProjectContribution, ProjectFailure>>.syncValue(
      defaultResult,
    );
  }

  @override
  Future<Result<List<Project>, ProjectFailure>> getProjects({
    required int householdId,
  }) async => const Success([]);

  @override
  Future<Result<Project?, ProjectFailure>> getProjectById({
    required int id,
  }) async => const Success(null);

  @override
  Future<Result<Project, ProjectFailure>> createProject({
    required int householdId,
    required String name,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async => throw UnimplementedError();

  @override
  Future<Result<Project, ProjectFailure>> updateProject({
    required int id,
    required String name,
    required ProjectStatus status,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async => throw UnimplementedError();

  @override
  Future<Result<List<ProjectContribution>, ProjectFailure>> getContributions({
    required int householdId,
    int? projectId,
  }) async => const Success([]);

  @override
  Future<Result<ProjectContribution, ProjectFailure>> updateContribution({
    required int id,
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async => throw UnimplementedError();

  @override
  Future<Result<void, ProjectFailure>> deleteContribution({
    required int id,
  }) async => throw UnimplementedError();
}

ProjectContribution makePending({
  String? clientId = 'client-1',
  String? userUuid = 'user-1',
  double amount = 100,
}) {
  return ProjectContribution(
    id: -1,
    householdId: 1,
    projectId: 2,
    amount: amount,
    date: DateTime(2026, 9, 15),
    createdAt: DateTime(2026, 9, 15),
    clientId: clientId,
    userUuid: userUuid,
    syncStatus: ContributionSyncStatus.pending,
  );
}

void main() {
  late FakePendingContributionStore store;
  late FakeProjectRepository repo;
  late ContributionSyncService service;

  setUp(() {
    store = FakePendingContributionStore();
    repo = FakeProjectRepository()
      ..defaultResult = Success(makePending(clientId: 'ok'));
    service = ContributionSyncService(repo, store);
  });

  group('ContributionSyncService.flush', () {
    test('success: syncs all pending and empties the outbox', () async {
      store = FakePendingContributionStore([
        makePending(clientId: 'c1'),
        makePending(clientId: 'c2'),
      ]);
      service = ContributionSyncService(repo, store);

      final summary = await service.flush();

      expect(summary.synced, 2);
      expect(summary.failed, 0);
      expect(summary.errors, isEmpty);
      expect(store.items, isEmpty);
      expect(repo.createdClientIds, containsAll(['c1', 'c2']));
    });

    test('partial: keeps the failed item, removes the synced one', () async {
      store = FakePendingContributionStore([
        makePending(clientId: 'ok-1'),
        makePending(clientId: 'broken'),
      ]);
      service = ContributionSyncService(repo, store);
      repo.onCreate = (clientId) async => clientId == 'broken'
          ? const Error(ProjectFailure('network down'))
          : Success(makePending(clientId: clientId));

      final summary = await service.flush();

      expect(summary.synced, 1);
      expect(summary.failed, 1);
      expect(summary.errors, ['network down']);
      expect(store.items.map((e) => e.clientId), ['broken']);
    });

    test('failure: item remains in the outbox, error recorded', () async {
      store = FakePendingContributionStore([makePending(clientId: 'c1')]);
      service = ContributionSyncService(repo, store);
      repo.defaultResult = const Error(ProjectFailure('network down'));

      final summary = await service.flush();

      expect(summary.synced, 0);
      expect(summary.failed, 1);
      expect(summary.errors, ['network down']);
      expect(store.items, hasLength(1));
      expect(store.items.single.clientId, 'c1');
    });

    test('accumulates every error message', () async {
      store = FakePendingContributionStore([
        makePending(clientId: 'c1'),
        makePending(clientId: 'c2'),
      ]);
      service = ContributionSyncService(repo, store);
      repo.defaultResult = const Error(ProjectFailure('boom'));

      final summary = await service.flush();

      expect(summary.failed, 2);
      expect(summary.errors, ['boom', 'boom']);
      expect(store.items, hasLength(2));
    });

    test(
      'missing clientId/userUuid: skipped, remains, error recorded',
      () async {
        store = FakePendingContributionStore([
          makePending(clientId: null),
          makePending(userUuid: null),
        ]);
        service = ContributionSyncService(repo, store);

        final summary = await service.flush();

        expect(summary.synced, 0);
        expect(summary.failed, 2);
        expect(summary.errors, everyElement(contains('sin clientId/userUuid')));
        expect(store.items, hasLength(2));
        expect(repo.createdClientIds, isEmpty);
      },
    );

    test('removes by clientId, not by array position', () async {
      store = FakePendingContributionStore([
        makePending(clientId: 'c1'),
        makePending(clientId: 'c2'),
      ]);
      service = ContributionSyncService(repo, store);
      repo.onCreate = (clientId) async => clientId == 'c1'
          ? const Error(ProjectFailure('only c1 fails'))
          : Success(makePending(clientId: clientId));

      final summary = await service.flush();

      expect(summary.synced, 1);
      expect(store.items.single.clientId, 'c1');
    });

    test(
      're-entrancy: concurrent flush returns empty, no double-process',
      () async {
        store = FakePendingContributionStore([makePending(clientId: 'c1')]);
        service = ContributionSyncService(repo, store);

        final completer =
            Completer<Result<ProjectContribution, ProjectFailure>>();
        repo.onCreate = (_) => completer.future;

        final first = service.flush();
        // Give the first flush a chance to reach createContribution.
        await Future<void>.delayed(Duration.zero);

        expect(service.isSyncing, isTrue);
        final second = await service.flush();
        expect(second.synced, 0);
        expect(second.failed, 0);
        expect(second.errors, isEmpty);

        completer.complete(Success(makePending(clientId: 'c1')));
        final firstSummary = await first;

        expect(firstSummary.synced, 1);
        expect(repo.createdClientIds, ['c1']);
        expect(store.items, isEmpty);
        expect(service.isSyncing, isFalse);
      },
    );

    test('empty outbox: no repo calls, empty summary', () async {
      final summary = await service.flush();

      expect(summary.synced, 0);
      expect(summary.failed, 0);
      expect(summary.errors, isEmpty);
      expect(repo.createdClientIds, isEmpty);
    });
  });
}
