import 'dart:async';

import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../helpers/test_helpers.dart';

class _GatedPendingStore extends FakePendingContributionStore {
  _GatedPendingStore(this.completer);

  final Completer<List<ProjectContribution>> completer;
  bool loadStarted = false;

  @override
  Future<List<ProjectContribution>> load() {
    loadStarted = true;
    return completer.future;
  }
}

void main() {
  late MockProjectRepository repository;

  setUp(() {
    repository = MockProjectRepository();
  });

  /// The provider is autoDispose: the `listen` keeps it alive while the test
  /// awaits its future. Repository stubs must be set before calling this.
  ProviderContainer createContainer({
    List<ProjectContribution> pending = const [],
    PendingContributionStore? pendingStore,
    AuthSessionController Function() authSession =
        FakeAuthSessionController.new,
  }) {
    final container = ProviderContainer(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repository),
        pendingContributionStoreProvider.overrideWithValue(
          pendingStore ?? FakePendingContributionStore(pending),
        ),
        authSessionControllerProvider.overrideWith(authSession),
      ],
    );
    addTearDown(container.dispose);
    container.listen(projectsOverviewProvider, (_, _) {});
    return container;
  }

  group('projectsOverview', () {
    test('sums remote and pending contributions of each project', () async {
      final project = makeProject(targetAmount: 1000);
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success([project]));
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          makeContribution(amount: 300, date: DateTime(2026, 1, 10)),
          makeContribution(id: 2, amount: 200, date: DateTime(2026, 2, 10)),
        ]),
      );

      final container = createContainer(
        pending: [
          makeContribution(
            id: -1,
            amount: 500,
            date: DateTime(2026, 3, 10),
            syncStatus: ContributionSyncStatus.pending,
          ),
        ],
      );
      final overviews = await container.read(projectsOverviewProvider.future);

      expect(overviews, hasLength(1));
      expect(overviews.single.progressUnavailable, isFalse);
      expect(overviews.single.progress.total, 1000);
      expect(overviews.single.progress.progressPct, 100);
      expect(overviews.single.progress.isCompleted, isTrue);
    });

    test(
      'a pending already synced (same clientId) is not summed twice',
      () async {
        when(
          () => repository.getProjects(householdId: 1),
        ).thenAnswer((_) async => Success([makeProject(targetAmount: 1000)]));
        when(() => repository.getContributions(householdId: 1)).thenAnswer(
          (_) async => Success([makeContribution(amount: 300, clientId: 'c1')]),
        );

        final container = createContainer(
          pending: [
            makeContribution(
              id: -1,
              amount: 300,
              clientId: 'c1',
              syncStatus: ContributionSyncStatus.pending,
            ),
          ],
        );
        final overviews = await container.read(projectsOverviewProvider.future);

        expect(overviews.single.progress.total, 300);
        expect(overviews.single.progress.progressPct, 30);
      },
    );

    test('orders active by progressPct desc (funds last), then completed, '
        'then archived', () async {
      final projects = [
        makeProject(id: 5, status: ProjectStatus.archived, targetAmount: 100),
        // Fund without target: no progressPct, sorts last among actives.
        makeProject(id: 3),
        makeProject(id: 2, targetAmount: 100),
        makeProject(id: 4, status: ProjectStatus.completed, targetAmount: 100),
        makeProject(targetAmount: 100),
      ];
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success(projects));
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          makeContribution(id: 11, amount: 80),
          makeContribution(id: 12, projectId: 2, amount: 50),
          makeContribution(id: 13, projectId: 4, amount: 10),
          // 90% but archived: status rank wins over progressPct.
          makeContribution(id: 14, projectId: 5, amount: 90),
        ]),
      );

      final container = createContainer();
      final overviews = await container.read(projectsOverviewProvider.future);

      expect(overviews.map((overview) => overview.project.id), [1, 2, 3, 4, 5]);
      expect(overviews[2].progress.progressPct, isNull);
      expect(overviews[4].project.status, ProjectStatus.archived);
    });

    test(
      'remote contributions failure flags progressUnavailable, no throw',
      () async {
        when(
          () => repository.getProjects(householdId: 1),
        ).thenAnswer((_) async => Success([makeProject(targetAmount: 1000)]));
        when(
          () => repository.getContributions(householdId: 1),
        ).thenAnswer((_) async => const Error(ProjectFailure('db error')));

        final container = createContainer();
        final overviews = await container.read(projectsOverviewProvider.future);

        // Offline: the overview still renders, with no fabricated progress.
        expect(overviews, hasLength(1));
        expect(overviews.single.progressUnavailable, isTrue);
        expect(overviews.single.progress.total, 0);
        expect(overviews.single.progress.isCompleted, isFalse);
      },
    );

    test(
      'ignores pending contributions of projects that do not exist',
      () async {
        when(
          () => repository.getProjects(householdId: 1),
        ).thenAnswer((_) async => Success([makeProject(targetAmount: 1000)]));
        when(
          () => repository.getContributions(householdId: 1),
        ).thenAnswer((_) async => const Success([]));

        final container = createContainer(
          pending: [
            makeContribution(
              id: -1,
              amount: 500,
              projectId: 99,
              syncStatus: ContributionSyncStatus.pending,
            ),
          ],
        );
        final overviews = await container.read(projectsOverviewProvider.future);

        expect(overviews, hasLength(1));
        expect(overviews.single.project.id, 1);
        expect(overviews.single.progress.total, 0);
      },
    );

    test(
      'without household returns empty and never queries the repository',
      () async {
        final container = createContainer(
          authSession: FakeNoHouseholdAuthSession.new,
        );

        expect(await container.read(projectsOverviewProvider.future), isEmpty);
        verifyNever(
          () => repository.getProjects(householdId: any(named: 'householdId')),
        );
      },
    );

    test('projects failure surfaces as StateError after both fetches settle, '
        'without loading pending', () async {
      final contributionsCompleter =
          Completer<Result<List<ProjectContribution>, ProjectFailure>>();
      final pendingStore = _GatedPendingStore(
        Completer<List<ProjectContribution>>(),
      );
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => const Error(ProjectFailure('db error')));
      when(
        () => repository.getContributions(householdId: 1),
      ).thenAnswer((_) => contributionsCompleter.future);

      final container = createContainer(pendingStore: pendingStore);
      final future = container.read(projectsOverviewProvider.future);
      await waitForLoad();

      // Both queries start in parallel before either settles.
      verify(() => repository.getProjects(householdId: 1)).called(1);
      verify(() => repository.getContributions(householdId: 1)).called(1);
      expect(pendingStore.loadStarted, isFalse);

      var settled = false;
      unawaited(
        future.then<void>(
          (_) => settled = true,
          onError: (Object _) => settled = true,
        ),
      );
      await waitForLoad();
      expect(settled, isFalse);

      // .wait only surfaces the projects error once contributions settle too.
      contributionsCompleter.complete(
        const Error(ProjectFailure('contributions db error')),
      );

      await expectLater(future, throwsA(isA<StateError>()));
      expect(pendingStore.loadStarted, isFalse);
    });

    test('starts projects and contributions before awaiting either, '
        'then loads pending', () async {
      final projectsCompleter =
          Completer<Result<List<Project>, ProjectFailure>>();
      final contributionsCompleter =
          Completer<Result<List<ProjectContribution>, ProjectFailure>>();
      final pendingCompleter = Completer<List<ProjectContribution>>();
      final pendingStore = _GatedPendingStore(pendingCompleter);

      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) => projectsCompleter.future);
      when(
        () => repository.getContributions(householdId: 1),
      ).thenAnswer((_) => contributionsCompleter.future);

      final container = createContainer(pendingStore: pendingStore);
      final future = container.read(projectsOverviewProvider.future);
      await waitForLoad();

      verify(() => repository.getProjects(householdId: 1)).called(1);
      verify(() => repository.getContributions(householdId: 1)).called(1);
      expect(pendingStore.loadStarted, isFalse);

      // Contributions resolve first; pending still waits for projects.
      contributionsCompleter.complete(Success([makeContribution(amount: 300)]));
      await waitForLoad();
      expect(pendingStore.loadStarted, isFalse);

      projectsCompleter.complete(Success([makeProject(targetAmount: 1000)]));
      await waitForLoad();
      expect(pendingStore.loadStarted, isTrue);

      pendingCompleter.complete([
        makeContribution(
          id: -1,
          amount: 500,
          syncStatus: ContributionSyncStatus.pending,
        ),
      ]);

      final overviews = await future;
      expect(overviews, hasLength(1));
      expect(overviews.single.progressUnavailable, isFalse);
      expect(overviews.single.progress.total, 800);
    });
  });
}
