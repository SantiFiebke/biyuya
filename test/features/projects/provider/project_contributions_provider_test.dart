import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../helpers/test_helpers.dart';

void main() {
  late MockProjectRepository repository;

  setUp(() {
    repository = MockProjectRepository();
  });

  /// AutoDispose family: `listen` keeps the instance alive for the read.
  ProviderContainer createContainer({
    int projectId = 1,
    List<ProjectContribution> pending = const [],
    AuthSessionController Function() authSession =
        FakeAuthSessionController.new,
  }) {
    final container = ProviderContainer(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repository),
        pendingContributionStoreProvider.overrideWithValue(
          FakePendingContributionStore(pending),
        ),
        authSessionControllerProvider.overrideWith(authSession),
      ],
    );
    addTearDown(container.dispose);
    container.listen(
      projectContributionsProvider(projectId: projectId),
      (_, _) {},
    );
    return container;
  }

  group('mergeContributions', () {
    test('a pending with the same clientId replaces the synced row', () {
      final merged = mergeContributions(
        [makeContribution(clientId: 'c1', amount: 300)],
        [
          makeContribution(
            id: -1,
            amount: 300,
            clientId: 'c1',
            syncStatus: ContributionSyncStatus.pending,
          ),
        ],
      );

      expect(merged, hasLength(1));
      expect(merged.single.id, -1);
      expect(merged.single.syncStatus, ContributionSyncStatus.pending);
    });

    test('different clientIds keep both rows', () {
      final merged = mergeContributions(
        [
          makeContribution(clientId: 'c1'),
          makeContribution(id: 2, clientId: 'c2'),
        ],
        [
          makeContribution(
            id: -1,
            clientId: 'c3',
            syncStatus: ContributionSyncStatus.pending,
          ),
        ],
      );

      expect(merged.map((contribution) => contribution.id), [1, 2, -1]);
    });

    test('null clientIds never dedupe', () {
      final merged = mergeContributions(
        [makeContribution()],
        [makeContribution(id: -1, syncStatus: ContributionSyncStatus.pending)],
      );

      expect(merged, hasLength(2));
    });

    test('mergeContributionsByDateDesc dedupes and sorts by date desc', () {
      final merged = mergeContributionsByDateDesc(
        [
          makeContribution(date: DateTime(2026, 1, 10)),
          makeContribution(id: 2, date: DateTime(2026, 1, 20), clientId: 'c1'),
        ],
        [
          makeContribution(
            id: -1,
            date: DateTime(2026, 1, 20),
            clientId: 'c1',
            syncStatus: ContributionSyncStatus.pending,
          ),
          makeContribution(
            id: -2,
            date: DateTime(2026, 1, 15),
            clientId: 'c2',
            syncStatus: ContributionSyncStatus.pending,
          ),
        ],
      );

      expect(merged.map((contribution) => contribution.id), [-1, -2, 1]);
    });
  });

  group('projectContributions', () {
    test('returns remote contributions ordered by date descending', () async {
      when(() => repository.getContributions(householdId: 1, projectId: 1))
          .thenAnswer(
            (_) async => Success([
              makeContribution(date: DateTime(2026, 1, 5)),
              makeContribution(id: 2, date: DateTime(2026, 1, 10)),
            ]),
          );

      final container = createContainer();
      final contributions = await container.read(
        projectContributionsProvider(projectId: 1).future,
      );

      expect(contributions.map((contribution) => contribution.id), [2, 1]);
    });

    test(
      'merges pending contributions of this project only, date desc',
      () async {
        when(() => repository.getContributions(householdId: 1, projectId: 1))
            .thenAnswer(
              (_) async => Success([
                makeContribution(date: DateTime(2026, 1, 10)),
                makeContribution(id: 2, date: DateTime(2026, 1, 5)),
              ]),
            );

        final container = createContainer(
          pending: [
            makeContribution(
              id: -1,
              date: DateTime(2026, 1, 7),
              syncStatus: ContributionSyncStatus.pending,
            ),
            // Other project: must not leak into this project's history.
            makeContribution(
              id: -2,
              projectId: 2,
              date: DateTime(2026, 1, 20),
              syncStatus: ContributionSyncStatus.pending,
            ),
          ],
        );
        final contributions = await container.read(
          projectContributionsProvider(projectId: 1).future,
        );

        expect(contributions.map((contribution) => contribution.id), [
          1,
          -1,
          2,
        ]);
      },
    );

    test('a pending already synced (same clientId) is listed once', () async {
      when(() => repository.getContributions(householdId: 1, projectId: 1))
          .thenAnswer(
            (_) async => Success([
              makeContribution(
                id: 7,
                amount: 300,
                date: DateTime(2026, 1, 10),
                clientId: 'c1',
              ),
            ]),
          );

      final container = createContainer(
        pending: [
          makeContribution(
            id: -1,
            amount: 300,
            date: DateTime(2026, 1, 10),
            clientId: 'c1',
            syncStatus: ContributionSyncStatus.pending,
          ),
        ],
      );
      final contributions = await container.read(
        projectContributionsProvider(projectId: 1).future,
      );

      expect(contributions, hasLength(1));
      expect(contributions.single.id, -1);
    });

    test('remote failure with pending shows only the pending ones', () async {
      when(() => repository.getContributions(householdId: 1, projectId: 1))
          .thenAnswer((_) async => const Error(ProjectFailure('offline')));

      final container = createContainer(
        pending: [
          makeContribution(
            id: -1,
            date: DateTime(2026, 1, 7),
            syncStatus: ContributionSyncStatus.pending,
          ),
          makeContribution(
            id: -2,
            projectId: 2,
            date: DateTime(2026, 1, 20),
            syncStatus: ContributionSyncStatus.pending,
          ),
        ],
      );
      final contributions = await container.read(
        projectContributionsProvider(projectId: 1).future,
      );

      expect(contributions, hasLength(1));
      expect(contributions.single.id, -1);
    });

    // Contract: without pendings to show, a failed remote read is re-thrown so
    // the detail view can render ErrorView + retry.
    test(
      'remote failure without pending surfaces AsyncError(StateError)',
      () async {
        when(() => repository.getContributions(householdId: 1, projectId: 1))
            .thenAnswer((_) async => const Error(ProjectFailure('offline')));

        final container = createContainer();
        final future = container.read(
          projectContributionsProvider(projectId: 1).future,
        );

        await expectLater(future, throwsA(isA<StateError>()));

        final state = container.read(
          projectContributionsProvider(projectId: 1),
        );
        expect(state, isA<AsyncError<List<ProjectContribution>>>());
        expect(state.error, isA<StateError>());
        expect((state.error! as StateError).message, 'offline');
      },
    );

    test(
      'without household returns empty and never queries the repository',
      () async {
        final container = createContainer(
          authSession: FakeNoHouseholdAuthSession.new,
        );

        expect(
          await container.read(
            projectContributionsProvider(projectId: 1).future,
          ),
          isEmpty,
        );
        verifyNever(
          () => repository.getContributions(
            householdId: any(named: 'householdId'),
            projectId: any(named: 'projectId'),
          ),
        );
      },
    );
  });
}
