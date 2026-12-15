import 'package:biyuya/src/features/incomes/data/repositories/income_repository_impl.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _MockSupabaseClient extends Mock implements supabase.SupabaseClient {}

class _MockQueryBuilder extends Mock implements supabase.SupabaseQueryBuilder {}

// One builder covers select/eq/gte/lte/order/range: every chainable method
// returns this same mock, and the final `timeout` resolves the rows.
class _MockFilterBuilder extends Mock
    implements supabase.PostgrestFilterBuilder<supabase.PostgrestList> {}

// `.single()` / `.maybeSingle()` re-type the payload to a Map, so they need
// their own mock.
class _MockSingleBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<Map<String, dynamic>> {}

class _MockMaybeSingleBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<Map<String, dynamic>?> {}

Map<String, dynamic> _row({
  int id = 1,
  double amount = 100,
  String date = '2026-09-10T00:00:00.000Z',
  String? description = 'Sueldo',
  int householdId = 42,
  int categoryId = 9,
  String? userUuid = 'user-1',
  Map<String, dynamic>? profiles = const {'name': 'Ana'},
  String? clientId,
  String? syncStatus,
}) {
  return <String, dynamic>{
    'id': id,
    'amount': amount,
    'date': date,
    'description': description,
    'household_id': householdId,
    'category_id': categoryId,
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
  late IncomeRepositoryImpl repository;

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
    repository = IncomeRepositoryImpl(client);

    when(() => client.from('incomes')).thenAnswer((_) => queryBuilder);
    when(() => queryBuilder.select(any())).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.select(any())).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.eq(any(), any())).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.gte(any(), any()),
    ).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.lte(any(), any()),
    ).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.order(any(), ascending: any(named: 'ascending')),
    ).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.range(any(), any()),
    ).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.single()).thenAnswer((_) => singleBuilder);
    when(
      () => filterBuilder.maybeSingle(),
    ).thenAnswer((_) => maybeSingleBuilder);
    when(
      () => queryBuilder.upsert(
        any<Map<String, dynamic>>(),
        onConflict: any(named: 'onConflict'),
      ),
    ).thenAnswer((_) => filterBuilder);
    when(
      () => queryBuilder.update(any<Map<String, dynamic>>()),
    ).thenAnswer((_) => filterBuilder);
    when(() => queryBuilder.delete()).thenAnswer((_) => filterBuilder);
  });

  group('IncomeRepositoryImpl error mapping', () {
    setUp(() {
      when(() => client.from(any())).thenThrow(Exception('offline'));
    });

    test('getIncomes maps exceptions to IncomeFailure', () async {
      final result = await repository.getIncomes(householdId: 42);

      expect(result.isError(), isTrue);
      expect(result.tryGetError(), isA<IncomeFailure>());
    });

    test('getIncomesByMonth maps exceptions to IncomeFailure', () async {
      final result = await repository.getIncomesByMonth(
        householdId: 42,
        year: 2026,
        month: 9,
      );

      expect(result.isError(), isTrue);
    });

    test('getIncomesPage maps exceptions to IncomeFailure', () async {
      final result = await repository.getIncomesPage(
        householdId: 42,
        limit: 30,
        offset: 0,
      );

      expect(result.isError(), isTrue);
    });

    test('createIncome maps exceptions to IncomeFailure', () async {
      final result = await repository.createIncome(
        amount: 100,
        date: DateTime(2026, 9, 10),
        householdId: 42,
        categoryId: 9,
        userUuid: 'user-1',
      );

      expect(result.isError(), isTrue);
    });

    test('updateIncome maps exceptions to IncomeFailure', () async {
      final result = await repository.updateIncome(
        id: 1,
        amount: 100,
        date: DateTime(2026, 9, 10),
        categoryId: 9,
      );

      expect(result.isError(), isTrue);
    });

    test('deleteIncome maps exceptions to IncomeFailure', () async {
      final result = await repository.deleteIncome(id: 1);

      expect(result.isError(), isTrue);
    });

    test('getIncomeById maps exceptions to IncomeFailure', () async {
      final result = await repository.getIncomeById(id: 1);

      expect(result.isError(), isTrue);
    });
  });

  group('IncomeRepositoryImpl.getIncomes', () {
    test('parses rows and maps profile name', () async {
      final rows = [
        _row(amount: 1000),
        _row(id: 2, amount: 250, profiles: null, categoryId: 10),
      ];
      when(() => filterBuilder.timeout(any())).thenAnswer((_) async => rows);

      final result = await repository.getIncomes(householdId: 42);

      final incomes = result.tryGetSuccess()!;
      expect(incomes, hasLength(2));
      expect(incomes[0].amount, 1000);
      expect(incomes[0].userName, 'Ana');
      expect(incomes[1].userName, isNull);
      expect(incomes[1].categoryId, 10);
      verify(() => client.from('incomes')).called(1);
      verify(() => filterBuilder.eq('household_id', 42)).called(1);
    });
  });

  group('IncomeRepositoryImpl.getIncomesByMonth', () {
    test('queries the full month range and parses success', () async {
      final rows = [_row(amount: 300)];
      when(() => filterBuilder.timeout(any())).thenAnswer((_) async => rows);

      final result = await repository.getIncomesByMonth(
        householdId: 42,
        year: 2026,
        month: 9,
      );

      expect(result.tryGetSuccess(), hasLength(1));
      expect(result.tryGetSuccess()!.single.amount, 300);
      verify(() => filterBuilder.eq('household_id', 42)).called(1);
      // start = 2026-09-01T00:00:00, end = 2026-09-30T23:59:59 (inclusive).
      verify(
        () => filterBuilder.gte('date', DateTime(2026, 9).toIso8601String()),
      ).called(1);
      verify(
        () => filterBuilder.lte(
          'date',
          DateTime(2026, 9, 30, 23, 59, 59).toIso8601String(),
        ),
      ).called(1);
    });

    test('December range rolls over to the last day of the month', () async {
      when(
        () => filterBuilder.timeout(any()),
      ).thenAnswer((_) async => const []);

      final result = await repository.getIncomesByMonth(
        householdId: 42,
        year: 2026,
        month: 12,
      );

      expect(result.isSuccess(), isTrue);
      verify(
        () => filterBuilder.lte(
          'date',
          DateTime(2026, 12, 31, 23, 59, 59).toIso8601String(),
        ),
      ).called(1);
    });
  });

  group('IncomeRepositoryImpl.getIncomesPage', () {
    test('applies optional filters and offset range', () async {
      final rows = [_row(id: 3)];
      when(() => filterBuilder.timeout(any())).thenAnswer((_) async => rows);

      final start = DateTime(2026, 9);
      final end = DateTime(2026, 9, 30, 23, 59, 59);
      final result = await repository.getIncomesPage(
        householdId: 42,
        limit: 30,
        offset: 30,
        categoryId: 9,
        startDate: start,
        endDate: end,
        userUuid: 'user-1',
      );

      expect(result.tryGetSuccess(), hasLength(1));
      verify(() => filterBuilder.eq('category_id', 9)).called(1);
      verify(
        () => filterBuilder.gte('date', start.toIso8601String()),
      ).called(1);
      verify(() => filterBuilder.lte('date', end.toIso8601String())).called(1);
      verify(() => filterBuilder.eq('user_uuid', 'user-1')).called(1);
      verify(() => filterBuilder.range(30, 59)).called(1);
    });

    test('omits filters when null', () async {
      when(
        () => filterBuilder.timeout(any()),
      ).thenAnswer((_) async => const []);

      await repository.getIncomesPage(householdId: 42, limit: 30, offset: 0);

      verifyNever(() => filterBuilder.eq('category_id', any()));
      verifyNever(() => filterBuilder.eq('user_uuid', any()));
      verify(() => filterBuilder.range(0, 29)).called(1);
    });
  });

  group('IncomeRepositoryImpl.createIncome', () {
    test('upserts on client_id and returns the parsed income', () async {
      final row = _row(id: 7, amount: 500, clientId: 'c-1');
      when(() => singleBuilder.timeout(any())).thenAnswer((_) async => row);

      final result = await repository.createIncome(
        amount: 500,
        date: DateTime(2026, 9, 10),
        householdId: 42,
        categoryId: 9,
        userUuid: 'user-1',
        description: 'Sueldo',
        clientId: 'c-1',
      );

      final income = result.tryGetSuccess()!;
      expect(income.id, 7);
      expect(income.amount, 500);
      verify(
        () => queryBuilder.upsert({
          'amount': 500.0,
          'date': DateTime(2026, 9, 10).toIso8601String(),
          'description': 'Sueldo',
          'household_id': 42,
          'category_id': 9,
          'user_uuid': 'user-1',
          'client_id': 'c-1',
        }, onConflict: 'client_id'),
      ).called(1);
    });

    test(
      'returns Income with pending sync_status when backend echoes it',
      () async {
        when(
          () => singleBuilder.timeout(any()),
        ).thenAnswer((_) async => _row(syncStatus: 'pending'));

        final result = await repository.createIncome(
          amount: 1,
          date: DateTime(2026, 9, 10),
          householdId: 42,
          categoryId: 9,
          userUuid: 'u',
        );

        expect(result.tryGetSuccess()!.syncStatus, IncomeSyncStatus.pending);
      },
    );
  });

  group('IncomeRepositoryImpl.updateIncome', () {
    test('updates by id and returns the parsed income', () async {
      when(
        () => singleBuilder.timeout(any()),
      ).thenAnswer((_) async => _row(id: 7, amount: 900));

      final result = await repository.updateIncome(
        id: 7,
        amount: 900,
        date: DateTime(2026, 9, 10),
        categoryId: 9,
      );

      expect(result.tryGetSuccess()!.amount, 900);
      verify(() => filterBuilder.eq('id', 7)).called(1);
      // last_modified_at is server-sync metadata; it must be present.
      final payload =
          verify(
                () => queryBuilder.update(captureAny<Map<String, dynamic>>()),
              ).captured.single
              as Map<Object?, Object?>;
      expect(payload['last_modified_at'], isNotNull);
      expect(payload['amount'], 900);
    });
  });

  group('IncomeRepositoryImpl.deleteIncome', () {
    test('deletes by id and returns Success(null)', () async {
      when(
        () => filterBuilder.timeout(any()),
      ).thenAnswer((_) async => const []);

      final result = await repository.deleteIncome(id: 7);

      expect(result.isSuccess(), isTrue);
      verify(() => filterBuilder.eq('id', 7)).called(1);
    });
  });

  group('IncomeRepositoryImpl.getIncomeById', () {
    test('returns Success(income) when the row exists', () async {
      when(
        () => maybeSingleBuilder.timeout(any()),
      ).thenAnswer((_) async => _row(id: 3));

      final result = await repository.getIncomeById(id: 3);

      expect(result.tryGetSuccess()!.id, 3);
      verify(() => filterBuilder.eq('id', 3)).called(1);
    });

    test('returns Success(null) when the row is missing', () async {
      when(
        () => maybeSingleBuilder.timeout(any()),
      ).thenAnswer((_) async => null);

      final result = await repository.getIncomeById(id: 404);

      expect(result.isSuccess(), isTrue);
      expect(result.tryGetSuccess(), isNull);
    });
  });
}
