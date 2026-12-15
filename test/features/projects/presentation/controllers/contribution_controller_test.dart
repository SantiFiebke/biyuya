import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/contribution_controller.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../../helpers/test_helpers.dart';

class MockProjectRepository extends Mock implements ProjectRepositoryBase {}

/// Session with no signed-in user — household and uuid resolve to null.
class FakeNullAuthSessionController extends AuthSessionController {
  @override
  FutureOr<UserProfile?> build() => null;
}

/// In-memory [PendingContributionStore] — never touches SharedPreferences.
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

ProjectContribution makeContribution({
  int id = 1,
  int projectId = 1,
  double amount = 100,
  DateTime? date,
  String? description,
  String? clientId,
  String? userUuid,
  String? userName,
  ContributionSyncStatus syncStatus = ContributionSyncStatus.synced,
}) {
  return ProjectContribution(
    id: id,
    householdId: 1,
    projectId: projectId,
    amount: amount,
    date: date ?? DateTime(2026, 9, 10),
    createdAt: DateTime(2026, 9, 10),
    description: description,
    clientId: clientId,
    userUuid: userUuid,
    userName: userName,
    syncStatus: syncStatus,
  );
}

ProjectContribution pendingContribution({
  int id = -5,
  int projectId = 1,
  String clientId = 'client-1',
  double amount = 100,
  DateTime? date,
}) {
  return makeContribution(
    id: id,
    projectId: projectId,
    amount: amount,
    date: date ?? DateTime(2026, 9, 15),
    clientId: clientId,
    userUuid: 'test-user-id',
    syncStatus: ContributionSyncStatus.pending,
  );
}

/// Outbox whose `load()` throws (e.g. a corrupt blob the real store would
/// re-throw): the controller's `_kick` seam must surface it as AsyncError.
class ThrowingPendingContributionStore extends PendingContributionStore {
  const ThrowingPendingContributionStore();

  @override
  Future<List<ProjectContribution>> load() async =>
      throw const FormatException('corrupto');
}

/// Records whether the controller was already disposed when the outbox write
/// completed — i.e. whether `createContribution` would hit its `!ref.mounted`
/// guard on resuming (the pre-fix bug returned false there).
class ObservingPendingContributionStore extends FakePendingContributionStore {
  ObservingPendingContributionStore(this.isControllerAlive);

  final bool Function() isControllerAlive;
  bool? aliveAfterAdd;

  @override
  Future<void> add(ProjectContribution contribution) async {
    await super.add(contribution);
    await Future<void>.delayed(Duration.zero);
    aliveAfterAdd = isControllerAlive();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockProjectRepository mockRepo;
  late FakePendingContributionStore store;
  late ProviderContainer container;

  setUp(() {
    mockRepo = MockProjectRepository();
    store = FakePendingContributionStore();

    when(
      () => mockRepo.getContributions(
        householdId: any(named: 'householdId'),
        projectId: any(named: 'projectId'),
      ),
    ).thenAnswer((_) async => const Success([]));
    when(
      () => mockRepo.createContribution(
        householdId: any(named: 'householdId'),
        projectId: any(named: 'projectId'),
        amount: any(named: 'amount'),
        date: any(named: 'date'),
        userUuid: any(named: 'userUuid'),
        description: any(named: 'description'),
        incomeId: any(named: 'incomeId'),
        clientId: any(named: 'clientId'),
      ),
    ).thenAnswer((_) async => Success(makeContribution(id: 42)));
    when(
      () => mockRepo.updateContribution(
        id: any(named: 'id'),
        amount: any(named: 'amount'),
        date: any(named: 'date'),
        description: any(named: 'description'),
        incomeId: any(named: 'incomeId'),
      ),
    ).thenAnswer((_) async => Success(makeContribution(amount: 200)));
    when(
      () => mockRepo.deleteContribution(id: any(named: 'id')),
    ).thenAnswer((_) async => const Success(null));

    container = ProviderContainer(
      overrides: [
        projectRepositoryProvider.overrideWithValue(mockRepo),
        authSessionControllerProvider.overrideWith(
          FakeAuthSessionController.new,
        ),
        pendingContributionStoreProvider.overrideWithValue(store),
        isOnlineProvider.overrideWith((ref) => const Stream<bool>.empty()),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  /// Drain the event loop so unawaited reload/flush work completes.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Makes the sync flush fail so pendings seeded in the outbox are NOT
  /// drained by `build()`, which now flushes before reloading.
  void stubOfflineCreate() {
    when(
      () => mockRepo.createContribution(
        householdId: any(named: 'householdId'),
        projectId: any(named: 'projectId'),
        amount: any(named: 'amount'),
        date: any(named: 'date'),
        userUuid: any(named: 'userUuid'),
        description: any(named: 'description'),
        incomeId: any(named: 'incomeId'),
        clientId: any(named: 'clientId'),
      ),
    ).thenAnswer((_) async => const Error(ProjectFailure('offline')));
  }

  Future<ContributionController> startController({int projectId = 1}) async {
    final provider = contributionControllerProvider(projectId: projectId);
    container.listen(provider, (_, _) {});
    await settle();
    final notifier = container.read(provider.notifier);
    return notifier;
  }

  group('ContributionController build', () {
    test('auto-loads the remote contributions of the project', () async {
      when(
        () => mockRepo.getContributions(householdId: 1, projectId: 1),
      ).thenAnswer((_) async => Success([makeContribution(id: 3)]));

      await startController();

      final state = container.read(
        contributionControllerProvider(projectId: 1),
      );
      expect(state.hasError, isFalse);
      expect(state.value, hasLength(1));
      expect(state.value!.single.id, 3);
      verify(
        () => mockRepo.getContributions(householdId: 1, projectId: 1),
      ).called(1);
    });

    test('merges the outbox of this project sorted by date desc', () async {
      await store.add(pendingContribution(date: DateTime(2026, 9, 15)));
      // Another project's pending must not leak in.
      await store.add(
        pendingContribution(
          id: -6,
          projectId: 2,
          clientId: 'other',
          date: DateTime(2026, 9, 16),
        ),
      );
      // The flush must not drain the pendings being asserted.
      stubOfflineCreate();
      when(
        () => mockRepo.getContributions(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer(
        (_) async => Success([
          makeContribution(date: DateTime(2026, 9, 10)),
          makeContribution(id: 2, date: DateTime(2026, 9, 20)),
        ]),
      );

      await startController();

      final state = container.read(
        contributionControllerProvider(projectId: 1),
      );
      expect(state.value, hasLength(3));
      expect(state.value!.map((e) => e.id), [2, -5, 1]);
      expect(state.value!.map((e) => e.projectId), [1, 1, 1]);
    });

    test(
      'remote failure with pending: keeps the outbox, no AsyncError',
      () async {
        await store.add(pendingContribution(clientId: 'c1'));
        stubOfflineCreate();
        when(
          () => mockRepo.getContributions(
            householdId: any(named: 'householdId'),
            projectId: any(named: 'projectId'),
          ),
        ).thenAnswer((_) async => const Error(ProjectFailure('offline')));

        await startController();

        final state = container.read(
          contributionControllerProvider(projectId: 1),
        );
        expect(state.hasError, isFalse);
        expect(state.value, hasLength(1));
        expect(state.value!.single.clientId, 'c1');
      },
    );

    test('remote failure without pending: AsyncError', () async {
      when(
        () => mockRepo.getContributions(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('offline')));

      await startController();

      expect(
        container.read(contributionControllerProvider(projectId: 1)).hasError,
        isTrue,
      );
    });

    test('without household: pending only, no remote call', () async {
      container.dispose();
      container = ProviderContainer(
        overrides: [
          projectRepositoryProvider.overrideWithValue(mockRepo),
          authSessionControllerProvider.overrideWith(
            FakeNoHouseholdAuthSession.new,
          ),
          pendingContributionStoreProvider.overrideWithValue(store),
          isOnlineProvider.overrideWith((ref) => const Stream<bool>.empty()),
        ],
      );
      await store.add(pendingContribution());
      stubOfflineCreate();

      await startController();

      final state = container.read(
        contributionControllerProvider(projectId: 1),
      );
      expect(state.value, hasLength(1));
      verifyNever(
        () => mockRepo.getContributions(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
        ),
      );
    });

    test(
      'a throwing outbox surfaces as AsyncError, not a silent AsyncData',
      () async {
        container.dispose();
        container = ProviderContainer(
          overrides: [
            projectRepositoryProvider.overrideWithValue(mockRepo),
            authSessionControllerProvider.overrideWith(
              FakeAuthSessionController.new,
            ),
            pendingContributionStoreProvider.overrideWithValue(
              const ThrowingPendingContributionStore(),
            ),
            isOnlineProvider.overrideWith((ref) => const Stream<bool>.empty()),
          ],
        )..listen(contributionControllerProvider(projectId: 1), (_, _) {});
        await settle();

        final state = container.read(
          contributionControllerProvider(projectId: 1),
        );
        expect(state.hasError, isTrue);
        expect(state.error, isA<FormatException>());
      },
    );
  });

  group('ContributionController.createContribution', () {
    test('offline: keeps the optimistic pending in state and outbox', () async {
      when(
        () => mockRepo.getContributions(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('offline')));
      when(
        () => mockRepo.createContribution(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          userUuid: any(named: 'userUuid'),
          description: any(named: 'description'),
          incomeId: any(named: 'incomeId'),
          clientId: any(named: 'clientId'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('offline')));

      final notifier = await startController();
      final result = await notifier.createContribution(
        amount: 250,
        date: DateTime(2026, 9, 15),
        description: 'Aporte offline',
      );
      await settle();

      expect(result, isTrue);
      final state = container.read(
        contributionControllerProvider(projectId: 1),
      );
      expect(state.value, hasLength(1));
      final pending = state.value!.single;
      expect(pending.amount, 250);
      expect(pending.description, 'Aporte offline');
      expect(pending.projectId, 1);
      expect(pending.householdId, 1);
      expect(pending.userUuid, 'test-user-id');
      expect(pending.userName, 'Test');
      expect(pending.syncStatus, ContributionSyncStatus.pending);
      expect(pending.id, lessThan(0));
      expect(store.items, hasLength(1));
      expect(store.items.single.clientId, pending.clientId);
      // The flush attempted the server call with the outbox payload.
      verify(
        () => mockRepo.createContribution(
          householdId: 1,
          projectId: 1,
          amount: 250,
          date: DateTime(2026, 9, 15),
          userUuid: 'test-user-id',
          description: 'Aporte offline',
          clientId: pending.clientId,
        ),
      ).called(1);
    });

    test(
      'online: the flush replaces the pending with the server row',
      () async {
        final notifier = await startController();
        final server = makeContribution(id: 42, amount: 250);
        when(
          () => mockRepo.createContribution(
            householdId: any(named: 'householdId'),
            projectId: any(named: 'projectId'),
            amount: any(named: 'amount'),
            date: any(named: 'date'),
            userUuid: any(named: 'userUuid'),
            description: any(named: 'description'),
            incomeId: any(named: 'incomeId'),
            clientId: any(named: 'clientId'),
          ),
        ).thenAnswer((_) async => Success(server));
        when(
          () => mockRepo.getContributions(householdId: 1, projectId: 1),
        ).thenAnswer((_) async => Success([server]));

        final result = await notifier.createContribution(
          amount: 250,
          date: DateTime(2026, 9, 15),
        );
        await settle();

        expect(result, isTrue);
        final state = container.read(
          contributionControllerProvider(projectId: 1),
        );
        expect(state.value, hasLength(1));
        expect(state.value!.single.id, 42);
        expect(state.value!.single.syncStatus, ContributionSyncStatus.synced);
        expect(store.items, isEmpty);
      },
    );

    test('without a session returns false and stores nothing', () async {
      container.dispose();
      container = ProviderContainer(
        overrides: [
          projectRepositoryProvider.overrideWithValue(mockRepo),
          authSessionControllerProvider.overrideWith(
            FakeNullAuthSessionController.new,
          ),
          pendingContributionStoreProvider.overrideWithValue(store),
          isOnlineProvider.overrideWith((ref) => const Stream<bool>.empty()),
        ],
      );

      final notifier = await startController();
      final result = await notifier.createContribution(
        amount: 10,
        date: DateTime(2026, 9, 15),
      );

      expect(result, isFalse);
      expect(store.items, isEmpty);
    });
  });

  group('ContributionController.updateContribution', () {
    test('a pending contribution returns false without network', () async {
      await store.add(pendingContribution(id: -7, clientId: 'c1'));
      stubOfflineCreate();

      final notifier = await startController();
      expect(
        container
            .read(contributionControllerProvider(projectId: 1))
            .value!
            .single
            .syncStatus,
        ContributionSyncStatus.pending,
      );

      final result = await notifier.updateContribution(
        id: -7,
        amount: 999,
        date: DateTime(2026, 9, 15),
      );

      expect(result, isFalse);
      verifyNever(
        () => mockRepo.updateContribution(
          id: any(named: 'id'),
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          description: any(named: 'description'),
          incomeId: any(named: 'incomeId'),
        ),
      );
      expect(store.items, hasLength(1));
    });

    test('a synced contribution is replaced in state', () async {
      final notifier = await startController();
      notifier.state = AsyncData([makeContribution(id: 5)]);
      when(
        () => mockRepo.updateContribution(
          id: 5,
          amount: 200,
          date: any(named: 'date'),
          description: any(named: 'description'),
          incomeId: any(named: 'incomeId'),
        ),
      ).thenAnswer((_) async => Success(makeContribution(id: 5, amount: 200)));

      final result = await notifier.updateContribution(
        id: 5,
        amount: 200,
        date: DateTime(2026, 9, 10),
      );

      expect(result, isTrue);
      expect(
        container
            .read(contributionControllerProvider(projectId: 1))
            .value!
            .single
            .amount,
        200,
      );
    });

    test('failure returns false and sets AsyncError', () async {
      final notifier = await startController();
      notifier.state = AsyncData([makeContribution(id: 5)]);
      when(
        () => mockRepo.updateContribution(
          id: 5,
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          description: any(named: 'description'),
          incomeId: any(named: 'incomeId'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('nope')));

      final result = await notifier.updateContribution(
        id: 5,
        amount: 1,
        date: DateTime(2026, 9, 10),
      );

      expect(result, isFalse);
      expect(
        container.read(contributionControllerProvider(projectId: 1)).hasError,
        isTrue,
      );
    });
  });

  group('ContributionController.deleteContribution', () {
    test(
      'a synced contribution is deleted remotely and removed from state',
      () async {
        final notifier = await startController();
        notifier.state = AsyncData([
          makeContribution(),
          makeContribution(id: 2),
        ]);

        final result = await notifier.deleteContribution(id: 1);

        expect(result, isTrue);
        final state = container.read(
          contributionControllerProvider(projectId: 1),
        );
        expect(state.value, hasLength(1));
        expect(state.value!.single.id, 2);
        verify(() => mockRepo.deleteContribution(id: 1)).called(1);
      },
    );

    test('remote failure returns false and sets AsyncError', () async {
      when(
        () => mockRepo.deleteContribution(id: any(named: 'id')),
      ).thenAnswer((_) async => const Error(ProjectFailure('nope')));

      final notifier = await startController();
      notifier.state = AsyncData([makeContribution()]);

      final result = await notifier.deleteContribution(id: 1);

      expect(result, isFalse);
      expect(
        container.read(contributionControllerProvider(projectId: 1)).hasError,
        isTrue,
      );
    });

    test(
      'a pending contribution is discarded from the outbox, no network',
      () async {
        await store.add(pendingContribution(clientId: 'c1'));
        stubOfflineCreate();

        final notifier = await startController();
        final result = await notifier.deleteContribution(id: -5);
        await settle();

        expect(result, isTrue);
        expect(
          container.read(contributionControllerProvider(projectId: 1)).value,
          isEmpty,
        );
        expect(store.items, isEmpty);
        verifyNever(() => mockRepo.deleteContribution(id: any(named: 'id')));
      },
    );

    test(
      'a pending contribution without clientId is dropped from state only',
      () async {
        final notifier = await startController();
        notifier.state = AsyncData([
          makeContribution(id: -9, syncStatus: ContributionSyncStatus.pending),
        ]);

        final result = await notifier.deleteContribution(id: -9);

        expect(result, isTrue);
        expect(
          container.read(contributionControllerProvider(projectId: 1)).value,
          isEmpty,
        );
        verifyNever(() => mockRepo.deleteContribution(id: any(named: 'id')));
      },
    );
  });

  group('ContributionController.retrySync', () {
    test('flushes the outbox and merges the server rows', () async {
      await store.add(pendingContribution(clientId: 'c1'));
      // Keep the pending in the outbox until `retrySync` is the one flushing.
      stubOfflineCreate();
      when(
        () => mockRepo.getContributions(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('offline')));

      final notifier = await startController();
      expect(
        container
            .read(contributionControllerProvider(projectId: 1))
            .value!
            .single
            .syncStatus,
        ContributionSyncStatus.pending,
      );

      final server = makeContribution(id: 42, clientId: 'c1');
      when(
        () => mockRepo.createContribution(
          householdId: any(named: 'householdId'),
          projectId: any(named: 'projectId'),
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          userUuid: any(named: 'userUuid'),
          description: any(named: 'description'),
          incomeId: any(named: 'incomeId'),
          clientId: any(named: 'clientId'),
        ),
      ).thenAnswer((_) async => Success(server));
      when(
        () => mockRepo.getContributions(householdId: 1, projectId: 1),
      ).thenAnswer((_) async => Success([server]));

      await notifier.retrySync();
      await settle();

      final state = container.read(
        contributionControllerProvider(projectId: 1),
      );
      expect(state.value, hasLength(1));
      expect(state.value!.single.id, 42);
      expect(state.value!.single.syncStatus, ContributionSyncStatus.synced);
      expect(store.items, isEmpty);
    });
  });

  group('ContributionController autoDispose (F2 regression)', () {
    test(
      'createContribution returns true when the controller dies mid-submit',
      () async {
        // Every sync attempt fails: the aporte must stay in the outbox, which
        // is where the pre-fix bug left it while reporting failure.
        stubOfflineCreate();
        final provider = contributionControllerProvider(projectId: 1);
        container.dispose();
        final observingStore = ObservingPendingContributionStore(
          // Riverpod 3 has no non-deprecated container-side existence check;
          // the deprecated one still behaves correctly from a test.
          // ignore: deprecated_member_use
          () => container.exists(provider),
        );
        container = ProviderContainer(
          overrides: [
            projectRepositoryProvider.overrideWithValue(mockRepo),
            authSessionControllerProvider.overrideWith(
              FakeAuthSessionController.new,
            ),
            pendingContributionStoreProvider.overrideWithValue(observingStore),
            isOnlineProvider.overrideWith((ref) => const Stream<bool>.empty()),
          ],
        );
        // NO `container.listen`: reading only the notifier is what the sheet
        // did before the fix, so nothing keeps the autoDispose alive.
        final notifier = container.read(provider.notifier);

        final result = await notifier.createContribution(
          amount: 250,
          date: DateTime(2026, 9, 15),
          description: 'Aporte sin listener',
        );
        await settle();

        // Pre-fix, the `!ref.mounted` branch returned false here and the sheet
        // showed "No se pudo guardar el movimiento" with the aporte persisted.
        expect(result, isTrue);
        expect(store.items, isEmpty); // this test uses its own store
        expect(observingStore.items, hasLength(1));
        expect(observingStore.items.single.amount, 250);
        expect(observingStore.items.single.description, 'Aporte sin listener');
        expect(observingStore.items.single.clientId, isNotNull);
        // The bug's precondition really happened: the controller was already
        // disposed when `add` finished, so the old guard ran.
        expect(observingStore.aliveAfterAdd, isFalse);
        // Riverpod 3 has no non-deprecated container-side existence check.
        // ignore: deprecated_member_use
        expect(container.exists(provider), isFalse);
      },
    );

    test(
      'build flushes pendings left by a controller that died mid-submit',
      () async {
        // Simulates a previous controller dying between `add` and the flush.
        await store.add(pendingContribution(clientId: 'c1'));
        final server = makeContribution(id: 42, clientId: 'c1');
        when(
          () => mockRepo.createContribution(
            householdId: any(named: 'householdId'),
            projectId: any(named: 'projectId'),
            amount: any(named: 'amount'),
            date: any(named: 'date'),
            userUuid: any(named: 'userUuid'),
            description: any(named: 'description'),
            incomeId: any(named: 'incomeId'),
            clientId: any(named: 'clientId'),
          ),
        ).thenAnswer((_) async => Success(server));
        when(
          () => mockRepo.getContributions(householdId: 1, projectId: 1),
        ).thenAnswer((_) async => Success([server]));

        await startController();
        await settle();

        verify(
          () => mockRepo.createContribution(
            householdId: 1,
            projectId: 1,
            amount: 100,
            date: DateTime(2026, 9, 15),
            userUuid: 'test-user-id',
            description: any(named: 'description'),
            incomeId: any(named: 'incomeId'),
            clientId: 'c1',
          ),
        ).called(1);
        expect(store.items, isEmpty);
        expect(
          container
              .read(contributionControllerProvider(projectId: 1))
              .value!
              .single
              .id,
          42,
        );
      },
    );
  });
}
