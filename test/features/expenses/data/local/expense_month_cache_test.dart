import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingExpense extends Expense {
  _ThrowingExpense()
    : super(
        id: 99,
        amount: 1,
        date: DateTime(2025),
        householdId: 1,
        categoryId: 1,
        createdAt: DateTime(2025),
      );

  @override
  DateTime get date => throw Exception('storage failure');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cache = ExpenseMonthCache();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ExpenseMonthCache', () {
    final expense = Expense(
      id: 42,
      amount: 1234.56,
      date: DateTime(2026, 3, 15, 10, 30),
      description: 'Groceries',
      householdId: 7,
      categoryId: 3,
      userUuid: 'user-9',
      userName: 'Ada',
      createdAt: DateTime(2026, 3, 1, 8),
      clientId: 'client-abc',
      syncStatus: ExpenseSyncStatus.pending,
    );

    test('save/load round-trips all fields', () async {
      await cache.save([expense], householdId: 7, year: 2026, month: 3);

      final loaded = await cache.load(householdId: 7, year: 2026, month: 3);

      expect(loaded, [expense]);
      expect(loaded!.single.syncStatus, ExpenseSyncStatus.pending);
    });

    test('empty month round-trips as empty list', () async {
      await cache.save(const [], householdId: 1, year: 2026, month: 3);

      final loaded = await cache.load(householdId: 1, year: 2026, month: 3);

      expect(loaded, isEmpty);
    });

    test('load returns null when household/year/month differ', () async {
      await cache.save([expense], householdId: 7, year: 2026, month: 3);

      expect(await cache.load(householdId: 8, year: 2026, month: 3), isNull);
      expect(await cache.load(householdId: 7, year: 2027, month: 3), isNull);
      expect(await cache.load(householdId: 7, year: 2026, month: 4), isNull);
    });

    test('load returns null for invalid JSON', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_expenses_month': '{not valid json',
      });

      expect(await cache.load(householdId: 1, year: 2026, month: 3), isNull);
    });

    test('clear removes the cached month', () async {
      await cache.save([expense], householdId: 7, year: 2026, month: 3);

      await cache.clear();

      expect(await cache.load(householdId: 7, year: 2026, month: 3), isNull);
    });

    test('save is best-effort when serialization fails', () async {
      await cache.save([expense], householdId: 7, year: 2026, month: 3);

      await expectLater(
        cache.save([_ThrowingExpense()], householdId: 7, year: 2026, month: 3),
        completes,
      );

      final loaded = await cache.load(householdId: 7, year: 2026, month: 3);
      expect(loaded, isNotNull);
      expect(loaded!.single.id, 42);
    });
  });
}
