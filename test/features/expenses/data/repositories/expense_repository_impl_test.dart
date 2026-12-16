import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../../../../helpers/test_helpers.dart';

class _MockSupabaseClient extends Mock implements supabase.SupabaseClient {}

class _MockQueryBuilder extends Mock implements supabase.SupabaseQueryBuilder {}

class _MockFilterBuilder extends Mock
    implements supabase.PostgrestFilterBuilder<supabase.PostgrestList> {}

class _MockTransformBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<supabase.PostgrestList> {}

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
    when(
      () => queryBuilder.select('*, profiles(name)'),
    ).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.eq('household_id', householdId),
    ).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.gte('date', start),
    ).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.lte('date', end)).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.order('date')).thenAnswer((_) => transformBuilder);
    when(
      () => transformBuilder.timeout(kNetworkTimeout),
    ).thenAnswer((_) => response());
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
