import 'dart:async';

import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/data/sync/contribution_sync_service.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/project_controller.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../../helpers/test_helpers.dart';

class MockProjectRepository extends Mock implements ProjectRepositoryBase {}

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

/// [ContributionSyncService] that logs `'flush'` before running the real flush.
class OrderRecordingSyncService extends ContributionSyncService {
  OrderRecordingSyncService(super._repository, super._store, this.log);

  final List<String> log;

  @override
  Future<SyncSummary> flush() {
    log.add('flush');
    return super.flush();
  }
}

Project makeProject({
  int id = 1,
  String name = 'Vacaciones',
  int householdId = 1,
  ProjectStatus status = ProjectStatus.active,
  String? icon,
  String? color,
  double? targetAmount,
  DateTime? deadline,
  String? description,
}) {
  return Project(
    id: id,
    householdId: householdId,
    name: name,
    status: status,
    createdAt: DateTime(2026),
    icon: icon,
    color: color,
    targetAmount: targetAmount,
    deadline: deadline,
    description: description,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockProjectRepository mockRepo;
  late FakePendingContributionStore store;
  late ProviderContainer container;
  late List<String> orderLog;

  setUpAll(() {
    registerFallbackValue(ProjectStatus.active);
  });

  ProviderContainer createContainer({
    Stream<bool>? online,
    AuthSessionController Function() authSessionController =
        FakeAuthSessionController.new,
  }) {
    return ProviderContainer(
      overrides: [
        projectRepositoryProvider.overrideWithValue(mockRepo),
        authSessionControllerProvider.overrideWith(authSessionController),
        pendingContributionStoreProvider.overrideWithValue(store),
        isOnlineProvider.overrideWith(
          // Never emits: connectivity-triggered flushes stay out of the way.
          (ref) => online ?? const Stream<bool>.empty(),
        ),
        // retrySync() flushes the outbox; keep it recording without per-item
        // repo calls (the outbox is empty in these tests).
        contributionSyncServiceProvider.overrideWithValue(
          OrderRecordingSyncService(mockRepo, store, orderLog),
        ),
      ],
    );
  }

  void recreateContainer({
    Stream<bool>? online,
    AuthSessionController Function() authSessionController =
        FakeAuthSessionController.new,
  }) {
    container.dispose();
    container = createContainer(
      online: online,
      authSessionController: authSessionController,
    );
  }

  /// Drain the event loop so the unawaited reload/flush work completes.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> startController() async {
    container.listen(projectControllerProvider, (_, _) {});
    await settle();
  }

  setUp(() {
    mockRepo = MockProjectRepository();
    store = FakePendingContributionStore();
    orderLog = <String>[];

    when(
      () => mockRepo.getProjects(householdId: any(named: 'householdId')),
    ).thenAnswer((_) async => const Success([]));
    when(
      () => mockRepo.createProject(
        householdId: any(named: 'householdId'),
        name: any(named: 'name'),
        icon: any(named: 'icon'),
        color: any(named: 'color'),
        targetAmount: any(named: 'targetAmount'),
        deadline: any(named: 'deadline'),
        description: any(named: 'description'),
      ),
    ).thenAnswer((_) async => Success(makeProject(id: 99, name: 'Nuevo')));
    when(
      () => mockRepo.updateProject(
        id: any(named: 'id'),
        name: any(named: 'name'),
        status: any(named: 'status'),
        icon: any(named: 'icon'),
        color: any(named: 'color'),
        targetAmount: any(named: 'targetAmount'),
        deadline: any(named: 'deadline'),
        description: any(named: 'description'),
      ),
    ).thenAnswer((_) async => Success(makeProject(name: 'Actualizado')));

    container = createContainer();
  });

  tearDown(() {
    container.dispose();
  });

  group('ProjectController build', () {
    test(
      'starts as AsyncData([]) and auto-loads from the repository',
      () async {
        when(
          () => mockRepo.getProjects(householdId: 1),
        ).thenAnswer((_) async => Success([makeProject(id: 3)]));

        container.listen(projectControllerProvider, (_, _) {});
        expect(container.read(projectControllerProvider).value, isEmpty);
        await settle();

        final state = container.read(projectControllerProvider);
        expect(state.hasError, isFalse);
        expect(state.value, hasLength(1));
        expect(state.value!.single.id, 3);
        verify(() => mockRepo.getProjects(householdId: 1)).called(1);
      },
    );

    test('sets AsyncError when the remote load fails', () async {
      when(
        () => mockRepo.getProjects(householdId: any(named: 'householdId')),
      ).thenAnswer((_) async => const Error(ProjectFailure('db error')));

      await startController();

      expect(container.read(projectControllerProvider).hasError, isTrue);
    });

    test('without household: empty list, no repository call', () async {
      recreateContainer(authSessionController: FakeNoHouseholdAuthSession.new);

      await startController();

      expect(container.read(projectControllerProvider).value, isEmpty);
      verifyNever(
        () => mockRepo.getProjects(householdId: any(named: 'householdId')),
      );
    });
  });

  group('ProjectController.createProject', () {
    test('prepends the created project and returns true', () async {
      await startController();

      final result = await container
          .read(projectControllerProvider.notifier)
          .createProject(name: 'Nuevo', targetAmount: 500);

      expect(result, isTrue);
      final projects = container.read(projectControllerProvider).value!;
      expect(projects, hasLength(1));
      expect(projects.single.id, 99);
      verify(
        () => mockRepo.createProject(
          householdId: 1,
          name: 'Nuevo',
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: 500,
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      ).called(1);
    });

    test('returns false and sets AsyncError on failure', () async {
      await startController();
      when(
        () => mockRepo.createProject(
          householdId: any(named: 'householdId'),
          name: any(named: 'name'),
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: any(named: 'targetAmount'),
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('nope')));

      final result = await container
          .read(projectControllerProvider.notifier)
          .createProject(name: 'X');

      expect(result, isFalse);
      expect(container.read(projectControllerProvider).hasError, isTrue);
    });

    test('without household returns false, no repository call', () async {
      recreateContainer(authSessionController: FakeNoHouseholdAuthSession.new);
      await startController();

      final result = await container
          .read(projectControllerProvider.notifier)
          .createProject(name: 'X');

      expect(result, isFalse);
      verifyNever(
        () => mockRepo.createProject(
          householdId: any(named: 'householdId'),
          name: any(named: 'name'),
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: any(named: 'targetAmount'),
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      );
    });
  });

  group('ProjectController.updateProject', () {
    test('replaces the matching project in state and returns true', () async {
      await startController();
      final notifier = container.read(projectControllerProvider.notifier)
        ..state = AsyncData([makeProject(), makeProject(id: 2)]);
      when(
        () => mockRepo.updateProject(
          id: any(named: 'id'),
          name: any(named: 'name'),
          status: any(named: 'status'),
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: any(named: 'targetAmount'),
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => Success(
          makeProject(name: 'Actualizado', status: ProjectStatus.completed),
        ),
      );
      final result = await notifier.updateProject(
        id: 1,
        name: 'Actualizado',
        status: ProjectStatus.completed,
      );

      expect(result, isTrue);
      final projects = container.read(projectControllerProvider).value!;
      expect(projects, hasLength(2));
      expect(projects.first.name, 'Actualizado');
      expect(projects.first.status, ProjectStatus.completed);
      verify(
        () => mockRepo.updateProject(
          id: 1,
          name: 'Actualizado',
          status: ProjectStatus.completed,
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: any(named: 'targetAmount'),
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      ).called(1);
    });

    test('returns false and sets AsyncError on failure', () async {
      await startController();
      when(
        () => mockRepo.updateProject(
          id: any(named: 'id'),
          name: any(named: 'name'),
          status: any(named: 'status'),
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: any(named: 'targetAmount'),
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      ).thenAnswer((_) async => const Error(ProjectFailure('nope')));

      final result = await container
          .read(projectControllerProvider.notifier)
          .updateProject(id: 1, name: 'X', status: ProjectStatus.active);

      expect(result, isFalse);
      expect(container.read(projectControllerProvider).hasError, isTrue);
    });
  });

  group('ProjectController.changeStatus', () {
    test('sends the new status keeping every other field', () async {
      await startController();
      final notifier = container.read(projectControllerProvider.notifier);
      final deadline = DateTime(2026, 12, 31);
      notifier.state = AsyncData([
        makeProject(
          id: 5,
          name: 'Auto',
          icon: 'car',
          color: '#abcdef',
          targetAmount: 3000,
          deadline: deadline,
          description: 'Cambio',
        ),
      ]);

      final result = await notifier.changeStatus(
        id: 5,
        status: ProjectStatus.archived,
      );

      expect(result, isTrue);
      verify(
        () => mockRepo.updateProject(
          id: 5,
          name: 'Auto',
          status: ProjectStatus.archived,
          icon: 'car',
          color: '#abcdef',
          targetAmount: 3000,
          deadline: deadline,
          description: 'Cambio',
        ),
      ).called(1);
    });

    test('unknown id returns false without touching the repository', () async {
      await startController();
      final notifier = container.read(projectControllerProvider.notifier)
        ..state = AsyncData([makeProject()]);

      final result = await notifier.changeStatus(
        id: 404,
        status: ProjectStatus.completed,
      );

      expect(result, isFalse);
      verifyNever(
        () => mockRepo.updateProject(
          id: any(named: 'id'),
          name: any(named: 'name'),
          status: any(named: 'status'),
          icon: any(named: 'icon'),
          color: any(named: 'color'),
          targetAmount: any(named: 'targetAmount'),
          deadline: any(named: 'deadline'),
          description: any(named: 'description'),
        ),
      );
    });
  });

  group('ProjectController connectivity', () {
    test('back online flushes the outbox and reloads the list', () async {
      final online = StreamController<bool>.broadcast();
      recreateContainer(online: online.stream);
      final onlineSub = container.listen(isOnlineProvider, (_, _) {});

      await startController();
      expect(container.read(projectControllerProvider).hasError, isFalse);

      online.add(false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      online.add(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await settle();

      expect(orderLog, ['flush']);
      verify(() => mockRepo.getProjects(householdId: 1)).called(2);

      onlineSub.close();
      unawaited(online.close());
    });

    test('retrySync flushes and reloads when called directly', () async {
      await startController();

      await container.read(projectControllerProvider.notifier).retrySync();

      expect(orderLog, ['flush']);
      verify(() => mockRepo.getProjects(householdId: 1)).called(2);
    });
  });
}
