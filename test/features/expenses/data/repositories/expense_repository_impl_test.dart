import 'dart:async';

import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../../../../helpers/test_helpers.dart';

class _MockSupabaseClient extends Mock implements supabase.SupabaseClient;

class _MockQueryBuilder extends Mock implements supabase.SupabaseQueryBuilder;

class _MockFilterBuilder extends Mock
    implements supabase.PostgrestFilterBuilder<supabase.PostgrestList>;

class _MockTransformBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<supabase.PostgrestList>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockSupabaseClient client;
  late ExpenseRepositoryImpl repository;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    client = _MockSupabaseClient();
    repository = ExpenseRepositoryImpl(client, const ExpenseMonthCache());
  });

  Map<String, dynamic> row({required int id, double amount = 100}) {
    return {
      'id': id,
      'amount': amount,
      'date': '2026-03-15T10:30:00.000',
      'description': 'Groceries',
      'household_id': 1,
      'category_id': 3,
      'user_uuid': 'user-1',
      'profiles': {'name': 'Ada'},
      'created_at': '2026-03-01T08:00:00.000',
      'client_id': 'client-1',
    };
  }

  ({
    _MockQueryBuilder queryBuilder,
    _MockFilterBuilder filterBuilder,
    _MockTransformBuilder transformBuilder,
  })
  buildMonthChain({
    required int householdId,
    required int year,
    required int month,
    required Future<List<Map<String, dynamic>>> Function() response,
  }) {
    final queryBuilder = _MockQueryBuilder();
    final filterBuilder = _MockFilterBuilder();
    final transformBuilder = _MockTransformBuilder();
    final start = DateTime(year, month).toIso8601String();
    final end = DateTime(year, month + 1, 0, 23, 59, 59).toIso8601String();

    when(() => queryBuilder.select('*, profiles(name)'))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.eq('household_id', householdId))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.gte('date', start))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.lte('date', end)).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.order('date')).thenAnswer((_) => transformBuilder);
    when(() => transformBuilder.timeout(kNetworkTimeout))
        .thenAnswer((_) => response());

    return (
      queryBuilder: queryBuilder,
      filterBuilder: filterBuilder,
      transformBuilder: transformBuilder,
    );
  }

  void stubMonthQuery({
    required int householdId,
    required int year,
    required int month,
    required Future<List<Map<String, dynamic>>> Function() response,
  }) {
    final queryBuilder = _MockQueryBuilder();
    final filterBuilder = _MockFilterBuilder();
    final transformBuilder = _MockTransformBuilder();
    final start = DateTime(year, month).toIso8601String();
    final end = DateTime(year, month + 1, 0, 23, 59, 59).toIso8601String();

    when(() => client.from('expenses')).thenAnswer((_) => queryBuilder);
    when(() => queryBuilder.select('*, profiles(name)'))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.eq('household_id', householdId))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.gte('date', start))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.lte('date', end)).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.order('date')).thenAnswer((_) => transformBuilder);
    when(() => transformBuilder.timeout(kNetworkTimeout))
        .thenAnswer((_) => response());
  }

  group('ExpenseRepositoryImpl.getExpensesByMonth cache', () {
    test('current month success returns expenses and writes cache', () async {
      final now = DateTime.now();
      stubMonthQuery(
        householdId: 1,
        year: now.year,
        month: now.month,
        response: () async => [row(id: 10, amount: 250)],
      );

      final result = await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );

      expect(result.isSuccess(), isTrue);
      final expenses = result.when((list) => list, (_) => null);
      expect(expenses!.single.id, 10);
      expect(expenses.single.amount, 250);
      expect(expenses.single.userName, 'Ada');

      final cached = await const ExpenseMonthCache().load(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      expect(cached, isNotNull);
      expect(cached!.single.id, 10);
      expect(cached.single.amount, 250);
    });

    test('repeated non-concurrent fetch within TTL shares one query', () async {
      final now = DateTime.now();
      stubMonthQuery(
        householdId: 1,
        year: now.year,
        month: now.month,
        response: () async => [row(id: 20)],
      );

      final first = await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      final second = await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );

      expect(first.when((list) => list.single.id, (_) => null), 20);
      expect(second.when((list) => list.single.id, (_) => null), 20);
      verify(() => client.from('expenses')).called(1);
    });

    test('concurrent fetches for the same key share one query', () async {
      final now = DateTime.now();
      final response = Completer<List<Map<String, dynamic>>>();
      stubMonthQuery(
        householdId: 1,
        year: now.year,
        month: now.month,
        response: () => response.future,
      );

      final firstFuture = repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      final secondFuture = repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );

      response.complete([row(id: 21)]);
      final results = await Future.wait([firstFuture, secondFuture]);

      expect(results[0].when((list) => list.single.id, (_) => null), 21);
      expect(results[1].when((list) => list.single.id, (_) => null), 21);
      verify(() => client.from('expenses')).called(1);
    });

    test('different month or household keys issue separate queries', () async {
      final now = DateTime.now();
      final historical = DateTime(now.year, now.month - 1);
      final current = buildMonthChain(
        householdId: 1,
        year: now.year,
        month: now.month,
        response: () async => [row(id: 30)],
      );
      final previous = buildMonthChain(
        householdId: 1,
        year: historical.year,
        month: historical.month,
        response: () async => [row(id: 31)],
      );
      final otherHousehold = buildMonthChain(
        householdId: 2,
        year: now.year,
        month: now.month,
        response: () async => [row(id: 32)],
      );
      var calls = 0;
      when(() => client.from('expenses')).thenAnswer((_) {
        calls++;
        return switch (calls) {
          1 => current.queryBuilder,
          2 => previous.queryBuilder,
          _ => otherHousehold.queryBuilder,
        };
      });

      final first = await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      final second = await repository.getExpensesByMonth(
        householdId: 1,
        year: historical.year,
        month: historical.month,
      );
      final third = await repository.getExpensesByMonth(
        householdId: 2,
        year: now.year,
        month: now.month,
      );

      expect(first.when((list) => list.single.id, (_) => null), 30);
      expect(second.when((list) => list.single.id, (_) => null), 31);
      expect(third.when((list) => list.single.id, (_) => null), 32);
      expect(calls, 3);
    });

    test('successful mutation invalidates the memory cache', () async {
      final now = DateTime.now();
      final getChain = buildMonthChain(
        householdId: 1,
        year: now.year,
        month: now.month,
        response: () async => [row(id: 40)],
      );
      final deleteQueryBuilder = _MockQueryBuilder();
      final deleteFilterBuilder = _MockFilterBuilder();
      when(deleteQueryBuilder.delete).thenAnswer((_) => deleteFilterBuilder);
      when(() => deleteFilterBuilder.eq('id', 1))
          .thenAnswer((_) => deleteFilterBuilder);
      when(() => deleteFilterBuilder.timeout(kNetworkTimeout))
          .thenAnswer((_) async => const <Map<String, dynamic>>[]);

      var calls = 0;
      when(() => client.from('expenses')).thenAnswer((_) {
        calls++;
        return calls == 2 ? deleteQueryBuilder : getChain.queryBuilder;
      });

      await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      // Cached: no second query.
      await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      expect(calls, 1);

      final deleted = await repository.deleteExpense(id: 1);
      expect(deleted.isSuccess(), isTrue);

      await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      expect(calls, 3);
    });

    test(
      'mutation during in-flight fetch does not cache stale result',
      () async {
        final now = DateTime.now();
        final oldResponse = Completer<List<Map<String, dynamic>>>();
        final oldGet = buildMonthChain(
          householdId: 1,
          year: now.year,
          month: now.month,
          response: () => oldResponse.future,
        );
        final newGet = buildMonthChain(
          householdId: 1,
          year: now.year,
          month: now.month,
          response: () async => [row(id: 60)],
        );
        final deleteQueryBuilder = _MockQueryBuilder();
        final deleteFilterBuilder = _MockFilterBuilder();
        when(deleteQueryBuilder.delete).thenAnswer((_) => deleteFilterBuilder);
        when(() => deleteFilterBuilder.eq('id', 1))
            .thenAnswer((_) => deleteFilterBuilder);
        when(() => deleteFilterBuilder.timeout(kNetworkTimeout))
            .thenAnswer((_) async => const <Map<String, dynamic>>[]);

        var calls = 0;
        when(() => client.from('expenses')).thenAnswer((_) {
          calls++;
          return switch (calls) {
            1 => oldGet.queryBuilder,
            2 => deleteQueryBuilder,
            _ => newGet.queryBuilder,
          };
        });

        final oldFuture = repository.getExpensesByMonth(
          householdId: 1,
          year: now.year,
          month: now.month,
        );
        expect(calls, 1);

        final deleted = await repository.deleteExpense(id: 1);
        expect(deleted.isSuccess(), isTrue);
        expect(calls, 2);

        oldResponse.complete([row(id: 50)]);
        final oldResult = await oldFuture;

        // The pre-mutation caller still receives its response...
        expect(oldResult.when((list) => list.single.id, (_) => null), 50);
        // ...but it was not written to SharedPreferences.
        expect(
          await const ExpenseMonthCache().load(
            householdId: 1,
            year: now.year,
            month: now.month,
          ),
          isNull,
        );

        // A call after the mutation must start a new query (new epoch key) and
        // only that post-mutation response may populate the cache.
        final newResult = await repository.getExpensesByMonth(
          householdId: 1,
          year: now.year,
          month: now.month,
        );
        expect(calls, 3);
        expect(newResult.when((list) => list.single.id, (_) => null), 60);
        final cached = await const ExpenseMonthCache().load(
          householdId: 1,
          year: now.year,
          month: now.month,
        );
        expect(cached!.single.id, 60);
      },
    );

    test('network failures are not cached in memory', () async {
      final now = DateTime.now();
      stubMonthQuery(
        householdId: 1,
        year: now.year,
        month: now.month,
        response: () =>
            Future<List<Map<String, dynamic>>>.error(Exception('offline')),
      );

      final first = await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      final second = await repository.getExpensesByMonth(
        householdId: 1,
        year: now.year,
        month: now.month,
      );

      expect(first.isError(), isTrue);
      expect(second.isError(), isTrue);
      verify(() => client.from('expenses')).called(2);
    });

    test('historical month does not write the month cache', () async {
      final now = DateTime.now();
      final historical = DateTime(now.year, now.month - 1);
      stubMonthQuery(
        householdId: 1,
        year: historical.year,
        month: historical.month,
        response: () async => [row(id: 11)],
      );

      final result = await repository.getExpensesByMonth(
        householdId: 1,
        year: historical.year,
        month: historical.month,
      );

      expect(result.isSuccess(), isTrue);
      expect(
        await const ExpenseMonthCache().load(
          householdId: 1,
          year: now.year,
          month: now.month,
        ),
        isNull,
      );
    });

    test('historical month does not overwrite cached current month', () async {
      final now = DateTime.now();
      final historical = DateTime(now.year, now.month - 1);
      await const ExpenseMonthCache().save(
        [makeExpense(description: 'Current cached')],
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      stubMonthQuery(
        householdId: 1,
        year: historical.year,
        month: historical.month,
        response: () async => [row(id: 12)],
      );

      final result = await repository.getExpensesByMonth(
        householdId: 1,
        year: historical.year,
        month: historical.month,
      );

      expect(result.isSuccess(), isTrue);
      final cached = await const ExpenseMonthCache().load(
        householdId: 1,
        year: now.year,
        month: now.month,
      );
      expect(cached, isNotNull);
      expect(cached!.single.id, 1);
    });

    test('network failure with matching cache falls back to cached', () async {
      final cached = makeExpense(
        id: 77,
        amount: 500,
        date: DateTime(2026, 3, 10),
      );
      await const ExpenseMonthCache().save(
        [cached],
        householdId: 1,
        year: 2026,
        month: 3,
      );
      stubMonthQuery(
        householdId: 1,
        year: 2026,
        month: 3,
        response: () =>
            Future<List<Map<String, dynamic>>>.error(Exception('offline')),
      );

      final result = await repository.getExpensesByMonth(
        householdId: 1,
        year: 2026,
        month: 3,
      );

      expect(result.isSuccess(), isTrue);
      final expenses = result.when((list) => list, (_) => null);
      expect(expenses!.single.id, 77);
      expect(expenses.single.amount, 500);
    });

    test('network failure ignores cache for another household', () async {
      await const ExpenseMonthCache().save(
        [makeExpense(id: 77, householdId: 2)],
        householdId: 2,
        year: 2026,
        month: 3,
      );
      stubMonthQuery(
        householdId: 1,
        year: 2026,
        month: 3,
        response: () =>
            Future<List<Map<String, dynamic>>>.error(Exception('offline')),
      );

      final result = await repository.getExpensesByMonth(
        householdId: 1,
        year: 2026,
        month: 3,
      );

      expect(result.isError(), isTrue);
    });

    test('network failure without cache preserves previous error', () async {
      stubMonthQuery(
        householdId: 1,
        year: 2026,
        month: 3,
        response: () =>
            Future<List<Map<String, dynamic>>>.error(Exception('offline')),
      );

      final result = await repository.getExpensesByMonth(
        householdId: 1,
        year: 2026,
        month: 3,
      );

      expect(result.isError(), isTrue);
    });
  });
}
