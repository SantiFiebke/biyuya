import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_cache_codec.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:logger/logger.dart';

/// Local cache for the last queried month of expenses, backed by
/// SharedPreferences. A single key keeps the cache bounded to one month.
///
/// Plain class (no Riverpod annotation) so it can be injected.
class ExpenseMonthCache {
  const ExpenseMonthCache();

  static const _key = 'cached_expenses_month';

  Future<void> save(
    List<Expense> expenses, {
    required int householdId,
    required int year,
    required int month,
  }) async {
    try {
      await writeJson(_key, {
        'household_id': householdId,
        'year': year,
        'month': month,
        'expenses': expenses.map(expenseToCacheJson).toList(),
      });
    } on Exception catch (e, st) {
      // Cache is best-effort: a storage failure must not break the caller.
      Logger().w('ExpenseMonthCache.save failed', error: e, stackTrace: st);
    }
  }

  Future<List<Expense>?> load({
    required int householdId,
    required int year,
    required int month,
  }) {
    return readJson(_key, (decoded) {
      if (decoded case {
        'household_id': final int cachedHouseholdId,
        'year': final int cachedYear,
        'month': final int cachedMonth,
        'expenses': final List<dynamic> rawExpenses,
      }) {
        if (cachedHouseholdId != householdId ||
            cachedYear != year ||
            cachedMonth != month) {
          return null;
        }
        return rawExpenses
            .map((e) => expenseFromCacheJson(e as Map<String, dynamic>))
            .toList();
      }
      return null;
    });
  }

  Future<void> clear() => removeJson(_key);
}
