import 'dart:async';

import 'package:biyuya/src/features/projects/data/repositories/project_repository_impl.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _MockSupabaseClient extends Mock implements supabase.SupabaseClient;

class _MockQueryBuilder extends Mock implements supabase.SupabaseQueryBuilder;

// One builder covers select/eq/order/insert/update/upsert/delete: every
// chainable method returns this same mock, and the final `timeout` resolves.
class _MockFilterBuilder extends Mock
    implements supabase.PostgrestFilterBuilder<supabase.PostgrestList>;

// `.single()` / `.maybeSingle()` re-type the payload to a Map.
class _MockSingleBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<Map<String, dynamic>>;

class _MockMaybeSingleBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<Map<String, dynamic>?>;

Map<String, dynamic> _projectRow({
  int id = 1,
  int householdId = 42,
  String name = 'Vacaciones',
  String? icon,
  String? color,
  num? targetAmount,
  String? deadline,
  String? status = 'active',
  String? description,
  String createdAt = '2026-01-01T00:00:00.000Z',
}) {
  return <String, dynamic>{
    'id': id,
    'household_id': householdId,
    'name': name,
    'icon': icon,
    'color': color,
    'target_amount': targetAmount,
    'deadline': deadline,
    'status': status,
    'description': description,
    'created_at': createdAt,
  };
}

Map<String, dynamic> _contributionRow({
  int id = 1,
  int householdId = 42,
  int projectId = 7,
  double amount = 100,
  String date = '2026-09-10T00:00:00.000Z',
  String? description = 'Aporte',
  int? incomeId,
  String? userUuid = 'user-1',
  Map<String, dynamic>? profiles = const {'name': 'Ana'},
  String? clientId,
  String? syncStatus,
}) {
  return <String, dynamic>{
    'id': id,
    'household_id': householdId,
    'project_id': projectId,
    'amount': amount,
    'date': date,
    'description': description,
    'income_id': incomeId,
    'user_uuid': userUuid,
    'profiles': profiles,
    'created_at': date,
    'client_id': clientId,
    'sync_status': syncStatus,
  };
}

void main() {
  late _MockSupabaseClient client;
  late _MockQueryBuilder queryBuilder;
  late _MockFilterBuilder filterBuilder;
  late _MockSingleBuilder singleBuilder;
  late _MockMaybeSingleBuilder maybeSingleBuilder;
  late ProjectRepositoryImpl repository;

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
    // Postgrest builders expose `timeout(Duration)`.
    registerFallbackValue(Duration.zero);
  });

  setUp(() {
    client = _MockSupabaseClient();
    queryBuilder = _MockQueryBuilder();
    filterBuilder = _MockFilterBuilder();
    singleBuilder = _MockSingleBuilder();
    maybeSingleBuilder = _MockMaybeSingleBuilder();
    repository = ProjectRepositoryImpl(client);

    when(() => client.from('projects')).thenAnswer((_) => queryBuilder);
    when(() => client.from('project_contributions'))
        .thenAnswer((_) => queryBuilder);
    when(() => queryBuilder.select(any())).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.select(any())).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.eq(any(), any())).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.order(any(), ascending: any(named: 'ascending')))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.single()).thenAnswer((_) => singleBuilder);
    when(() => filterBuilder.maybeSingle())
        .thenAnswer((_) => maybeSingleBuilder);
    when(() => queryBuilder.insert(any<Map<String, dynamic>>()))
        .thenAnswer((_) => filterBuilder);
    when(() => queryBuilder.update(any<Map<String, dynamic>>()))
        .thenAnswer((_) => filterBuilder);
    when(
      () => queryBuilder.upsert(
        any<Map<String, dynamic>>(),
        onConflict: any(named: 'onConflict'),
      ),
    ).thenAnswer((_) => filterBuilder);
    when(() => queryBuilder.delete()).thenAnswer((_) => filterBuilder);
  });

  group('ProjectRepositoryImpl error mapping', () {
    setUp(() {
      when(() => client.from(any())).thenThrow(Exception('offline'));
    });

    test('getProjects maps exceptions to ProjectFailure', () async {
      final result = await repository.getProjects(householdId: 42);

      expect(result.isError(), isTrue);
      expect(result.tryGetError(), isA<ProjectFailure>());
    });

    test('getProjectById maps exceptions to ProjectFailure', () async {
      final result = await repository.getProjectById(id: 1);

      expect(result.isError(), isTrue);
    });

    test('createProject maps exceptions to ProjectFailure', () async {
      final result = await repository.createProject(householdId: 42, name: 'X');

      expect(result.isError(), isTrue);
    });

    test('updateProject maps exceptions to ProjectFailure', () async {
      final result = await repository.updateProject(
        id: 1,
        name: 'X',
        status: ProjectStatus.active,
      );

      expect(result.isError(), isTrue);
    });

    test('getContributions maps exceptions to ProjectFailure', () async {
      final result = await repository.getContributions(householdId: 42);

      expect(result.isError(), isTrue);
    });

    test('createContribution maps exceptions to ProjectFailure', () async {
      final result = await repository.createContribution(
        householdId: 42,
        projectId: 7,
        amount: 10,
        date: DateTime(2026, 9, 10),
        userUuid: 'user-1',
      );

      expect(result.isError(), isTrue);
    });

    test('updateContribution maps exceptions to ProjectFailure', () async {
      final result = await repository.updateContribution(
        id: 1,
        amount: 10,
        date: DateTime(2026, 9, 10),
      );

      expect(result.isError(), isTrue);
    });

    test('deleteContribution maps exceptions to ProjectFailure', () async {
      final result = await repository.deleteContribution(id: 1);

      expect(result.isError(), isTrue);
    });
  });

  group('ProjectRepositoryImpl.getProjects', () {
    test('filters by household and orders createdAt desc', () async {
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => [_projectRow(), _projectRow(id: 2)]);

      final result = await repository.getProjects(householdId: 42);

      final projects = result.tryGetSuccess()!;
      expect(projects, hasLength(2));
      expect(projects[0].name, 'Vacaciones');
      expect(projects[0].householdId, 42);
      verify(() => client.from('projects')).called(1);
      verify(() => filterBuilder.eq('household_id', 42)).called(1);
      verify(() => filterBuilder.order('created_at', ascending: false))
          .called(1);
    });

    test('empty table returns an empty list', () async {
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => const []);

      final result = await repository.getProjects(householdId: 42);

      expect(result.isSuccess(), isTrue);
      expect(result.tryGetSuccess(), isEmpty);
    });
  });

  group('ProjectRepositoryImpl.getProjectById', () {
    test('returns the parsed project when the row exists', () async {
      when(() => maybeSingleBuilder.timeout(any()))
          .thenAnswer((_) async => _projectRow(id: 3));

      final result = await repository.getProjectById(id: 3);

      expect(result.tryGetSuccess()!.id, 3);
      verify(() => filterBuilder.eq('id', 3)).called(1);
    });

    test('returns Success(null) when the row is missing', () async {
      when(() => maybeSingleBuilder.timeout(any()))
          .thenAnswer((_) async => null);

      final result = await repository.getProjectById(id: 404);

      expect(result.isSuccess(), isTrue);
      expect(result.tryGetSuccess(), isNull);
    });
  });

  group('ProjectRepositoryImpl.createProject', () {
    test('inserts the payload with active status and no sync_status', () async {
      when(() => singleBuilder.timeout(any()))
          .thenAnswer((_) async => _projectRow(id: 9));

      final deadline = DateTime(2026, 12, 31);
      final result = await repository.createProject(
        householdId: 42,
        name: 'Auto',
        icon: 'car',
        color: '#00ff00',
        targetAmount: 3000,
        deadline: deadline,
        description: 'Cambio de auto',
      );

      expect(result.tryGetSuccess()!.id, 9);

      final payload =
          verify(() => queryBuilder.insert(captureAny<Map<String, dynamic>>()))
                  .captured
                  .single
              as Map<Object?, Object?>;
      expect(payload['household_id'], 42);
      expect(payload['name'], 'Auto');
      expect(payload['icon'], 'car');
      expect(payload['color'], '#00ff00');
      expect(payload['target_amount'], 3000);
      expect(payload['deadline'], deadline.toIso8601String());
      expect(payload['status'], 'active');
      expect(payload['description'], 'Cambio de auto');
      expect(payload.containsKey('sync_status'), isFalse);
      verify(() => filterBuilder.select()).called(1);
    });
  });

  group('ProjectRepositoryImpl.updateProject', () {
    test('updates by id and sends the requested status', () async {
      when(() => singleBuilder.timeout(any()))
          .thenAnswer((_) async => _projectRow(id: 4, status: 'completed'));

      final result = await repository.updateProject(
        id: 4,
        name: 'Vacaciones',
        status: ProjectStatus.completed,
        targetAmount: 1000,
        description: 'Listo',
      );

      expect(result.tryGetSuccess()!.status, ProjectStatus.completed);

      final payload =
          verify(() => queryBuilder.update(captureAny<Map<String, dynamic>>()))
                  .captured
                  .single
              as Map<Object?, Object?>;
      expect(payload['name'], 'Vacaciones');
      expect(payload['status'], 'completed');
      expect(payload['target_amount'], 1000);
      expect(payload['description'], 'Listo');
      expect(payload.containsKey('sync_status'), isFalse);
      expect(payload.containsKey('household_id'), isFalse);
      verify(() => filterBuilder.eq('id', 4)).called(1);
    });
  });

  group('ProjectRepositoryImpl.getContributions', () {
    test('selects the profile join, filters and orders date desc', () async {
      when(() => filterBuilder.timeout(any())).thenAnswer(
        (_) async => [
          _contributionRow(),
          _contributionRow(id: 2, profiles: null),
        ],
      );

      final result = await repository.getContributions(householdId: 42);

      final contributions = result.tryGetSuccess()!;
      expect(contributions, hasLength(2));
      expect(contributions[0].userName, 'Ana');
      expect(contributions[1].userName, isNull);
      verify(() => queryBuilder.select('*, profiles(name)')).called(1);
      verify(() => filterBuilder.eq('household_id', 42)).called(1);
      verify(() => filterBuilder.order('date', ascending: false)).called(1);
    });

    test('adds the project filter only when projectId is given', () async {
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => const []);

      await repository.getContributions(householdId: 42, projectId: 7);

      verify(() => filterBuilder.eq('project_id', 7)).called(1);
    });

    test('omits the project filter when projectId is null', () async {
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => const []);

      await repository.getContributions(householdId: 42);

      verifyNever(() => filterBuilder.eq('project_id', any()));
    });
  });

  group('ProjectRepositoryImpl.createContribution', () {
    test('upserts on client_id and selects the profile join', () async {
      when(() => singleBuilder.timeout(any())).thenAnswer(
        (_) async => _contributionRow(id: 7, clientId: 'c-1', incomeId: 3),
      );

      final date = DateTime(2026, 9, 10);
      final result = await repository.createContribution(
        householdId: 42,
        projectId: 7,
        amount: 500,
        date: date,
        userUuid: 'user-1',
        description: 'Aporte',
        incomeId: 3,
        clientId: 'c-1',
      );

      final contribution = result.tryGetSuccess()!;
      expect(contribution.id, 7);
      expect(contribution.clientId, 'c-1');
      expect(contribution.incomeId, 3);

      final payload =
          verify(
                () => queryBuilder.upsert(
                  captureAny<Map<String, dynamic>>(),
                  onConflict: 'client_id',
                ),
              ).captured.single
              as Map<Object?, Object?>;
      expect(payload['household_id'], 42);
      expect(payload['project_id'], 7);
      expect(payload['amount'], 500);
      expect(payload['date'], date.toIso8601String());
      expect(payload['description'], 'Aporte');
      expect(payload['income_id'], 3);
      expect(payload['user_uuid'], 'user-1');
      expect(payload['client_id'], 'c-1');
      expect(payload.containsKey('sync_status'), isFalse);
      expect(payload.containsKey('id'), isFalse);
      verify(() => filterBuilder.select('*, profiles(name)')).called(1);
    });

    test('parses a pending sync_status echoed by the backend', () async {
      when(() => singleBuilder.timeout(any()))
          .thenAnswer((_) async => _contributionRow(syncStatus: 'pending'));

      final result = await repository.createContribution(
        householdId: 42,
        projectId: 7,
        amount: 10,
        date: DateTime(2026, 9, 10),
        userUuid: 'user-1',
      );

      expect(
        result.tryGetSuccess()!.syncStatus,
        ContributionSyncStatus.pending,
      );
    });
  });

  group('ProjectRepositoryImpl.updateContribution', () {
    test('updates by id and returns the parsed contribution', () async {
      when(() => singleBuilder.timeout(any()))
          .thenAnswer((_) async => _contributionRow(id: 7, amount: 900));

      final result = await repository.updateContribution(
        id: 7,
        amount: 900,
        date: DateTime(2026, 9, 10),
        description: 'Corregido',
      );

      expect(result.tryGetSuccess()!.amount, 900);

      final payload =
          verify(() => queryBuilder.update(captureAny<Map<String, dynamic>>()))
                  .captured
                  .single
              as Map<Object?, Object?>;
      expect(payload['amount'], 900);
      expect(payload['description'], 'Corregido');
      expect(payload.containsKey('sync_status'), isFalse);
      expect(payload.containsKey('project_id'), isFalse);
      verify(() => filterBuilder.eq('id', 7)).called(1);
      verify(() => filterBuilder.select('*, profiles(name)')).called(1);
    });
  });

  group('ProjectRepositoryImpl.deleteContribution', () {
    test('deletes by id and returns Success(null)', () async {
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => const []);

      final result = await repository.deleteContribution(id: 7);

      expect(result.isSuccess(), isTrue);
      verify(() => filterBuilder.eq('id', 7)).called(1);
    });
  });

  group('ProjectRepositoryImpl cache', () {
    test(
      'getProjects serves a second call from cache within the TTL',
      () async {
        when(() => filterBuilder.timeout(any()))
            .thenAnswer((_) async => [_projectRow()]);

        final first = await repository.getProjects(householdId: 42);
        final second = await repository.getProjects(householdId: 42);

        expect(first.tryGetSuccess(), hasLength(1));
        expect(second.tryGetSuccess(), hasLength(1));
        verify(() => filterBuilder.timeout(any())).called(1);
      },
    );

    test('mutation during in-flight getProjects does not cache old result', () async {
      final oldResponse = Completer<List<Map<String, dynamic>>>();
      final oldGetQuery = _MockQueryBuilder();
      final oldGetFilter = _MockFilterBuilder();
      final newGetQuery = _MockQueryBuilder();
      final newGetFilter = _MockFilterBuilder();
      final mutationQuery = _MockQueryBuilder();
      final mutationFilter = _MockFilterBuilder();
      final mutationSingle = _MockSingleBuilder();

      void stubGetChain(
        _MockQueryBuilder query,
        _MockFilterBuilder filter,
        Future<List<Map<String, dynamic>>> Function() response,
      ) {
        when(() => query.select(any())).thenAnswer((_) => filter);
        when(() => filter.eq(any(), any())).thenAnswer((_) => filter);
        when(() => filter.order(any(), ascending: any(named: 'ascending')))
            .thenAnswer((_) => filter);
        when(() => filter.timeout(any())).thenAnswer((_) => response());
      }

      stubGetChain(oldGetQuery, oldGetFilter, () => oldResponse.future);
      stubGetChain(newGetQuery, newGetFilter, () async => [_projectRow(id: 3)]);
      when(() => mutationQuery.insert(any<Map<String, dynamic>>()))
          .thenAnswer((_) => mutationFilter);
      when(() => mutationFilter.select(any()))
          .thenAnswer((_) => mutationFilter);
      when(mutationFilter.single).thenAnswer((_) => mutationSingle);
      when(() => mutationSingle.timeout(any()))
          .thenAnswer((_) async => _projectRow(id: 2));

      var calls = 0;
      when(() => client.from('projects')).thenAnswer((_) {
        calls++;
        return switch (calls) {
          1 => oldGetQuery,
          2 => mutationQuery,
          _ => newGetQuery,
        };
      });

      final oldFuture = repository.getProjects(householdId: 42);
      expect(calls, 1);

      final created = await repository.createProject(
        householdId: 42,
        name: 'Nuevo',
      );
      expect(created.tryGetSuccess()!.id, 2);
      expect(calls, 2);

      oldResponse.complete([_projectRow()]);
      final oldResult = await oldFuture;

      // The pre-mutation caller still receives its response...
      expect(oldResult.tryGetSuccess()!.single.id, 1);
      // ...but a subsequent read must hit the server again, not the old cache.
      final next = await repository.getProjects(householdId: 42);
      expect(next.tryGetSuccess()!.single.id, 3);
      expect(calls, 3);
    });

    test('getContributions caches per (household, projectId) key', () async {
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => [_contributionRow()]);

      await repository.getContributions(householdId: 42);
      await repository.getContributions(householdId: 42);
      await repository.getContributions(householdId: 42, projectId: 7);
      await repository.getContributions(householdId: 43);

      // Same key twice hits; other projectId and other household miss.
      verify(() => filterBuilder.timeout(any())).called(3);
    });

    test(
      'successful project mutations invalidate the projects cache',
      () async {
        when(() => filterBuilder.timeout(any()))
            .thenAnswer((_) async => [_projectRow()]);
        when(() => singleBuilder.timeout(any()))
            .thenAnswer((_) async => _projectRow(id: 2));

        await repository.getProjects(householdId: 42);
        await repository.createProject(householdId: 42, name: 'Nuevo');
        await repository.getProjects(householdId: 42);
        await repository.updateProject(
          id: 2,
          name: 'Actualizado',
          status: ProjectStatus.completed,
        );
        await repository.getProjects(householdId: 42);

        verify(() => filterBuilder.timeout(any())).called(3);
      },
    );

    test(
      'successful contribution mutations invalidate the contributions cache',
      () async {
        when(() => filterBuilder.timeout(any()))
            .thenAnswer((_) async => [_contributionRow()]);
        when(() => singleBuilder.timeout(any()))
            .thenAnswer((_) async => _contributionRow(id: 2));

        await repository.getContributions(householdId: 42);
        await repository.createContribution(
          householdId: 42,
          projectId: 7,
          amount: 10,
          date: DateTime(2026, 9, 10),
          userUuid: 'user-1',
        );
        await repository.getContributions(householdId: 42);
        await repository.updateContribution(
          id: 7,
          amount: 20,
          date: DateTime(2026, 9, 11),
        );
        await repository.getContributions(householdId: 42);
        await repository.deleteContribution(id: 7);
        await repository.getContributions(householdId: 42);

        verify(() => filterBuilder.order('date', ascending: false)).called(4);
      },
    );

    test('errors are not cached', () async {
      var attempts = 0;
      when(() => client.from('projects')).thenAnswer((_) {
        attempts++;
        if (attempts == 1) {
          throw Exception('offline');
        }
        return queryBuilder;
      });
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => [_projectRow()]);

      final first = await repository.getProjects(householdId: 42);
      final second = await repository.getProjects(householdId: 42);

      expect(first.isError(), isTrue);
      expect(second.isSuccess(), isTrue);
      verify(() => filterBuilder.timeout(any())).called(1);
    });

    test('contribution errors are not cached', () async {
      var attempts = 0;
      when(() => client.from('project_contributions')).thenAnswer((_) {
        attempts++;
        if (attempts == 1) {
          throw Exception('offline');
        }
        return queryBuilder;
      });
      when(() => filterBuilder.timeout(any()))
          .thenAnswer((_) async => [_contributionRow()]);

      final first = await repository.getContributions(householdId: 42);
      final second = await repository.getContributions(householdId: 42);

      expect(first.isError(), isTrue);
      expect(second.isSuccess(), isTrue);
      verify(() => filterBuilder.timeout(any())).called(1);
    });
  });
}
