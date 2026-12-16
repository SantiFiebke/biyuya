import 'dart:async';

import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/models/expense_model.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class ExpenseRepositoryImpl implements ExpenseRepositoryBase {
  new(this._client, this._monthCache);

  final supabase.SupabaseClient _client;
  final ExpenseMonthCache _monthCache;

  /// Short TTL: enough to collapse Home -> reports/sheets repeats without
  /// holding month data in memory indefinitely.
  static const _memoryTtl = Duration(seconds: 30);

  final Map<
    ({int householdId, int year, int month}),
    ({List<Expense> expenses, DateTime expiresAt})
  >
  _memory = {};

  /// Also keyed by epoch: a fetch started before a mutation is never shared
  /// with a call made after it, and its cleanup cannot evict the newer future.
  final Map<
    ({int epoch, int householdId, int year, int month}),
    Future<Result<List<Expense>, ExpenseFailure>>
  >
  _inFlight = {};

  /// Bumped by every successful mutation; a fetch that started earlier must
  /// not re-populate the in-memory cache with pre-mutation data.
  int _epoch = 0;

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpenses({
    required int householdId,
  }) async {
    try {
      final data = await _client
          .from('expenses')
          .select('*, profiles(name)')
          .eq('household_id', householdId)
          .order('date')
          .timeout(kNetworkTimeout);

      final expenses = data.map(ExpenseModel.fromJson).toList();
      return Success(expenses);
    } on Exception catch (e) {
      return Error(ExpenseFailure('Error al obtener gastos: $e'));
    }
  }

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpensesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) {
    final key = (householdId: householdId, year: year, month: month);
    final entry = _memory[key];
    if (entry != null && entry.expiresAt.isAfter(DateTime.now())) {
      return Future.syncValue(Success(entry.expenses));
    }
    _memory.remove(key);
    final epoch = _epoch;
    final flightKey = (
      epoch: epoch,
      householdId: householdId,
      year: year,
      month: month,
    );
    // Dedupe concurrent fetches: identical calls share one query. Block body:
    // an arrow callback would return the removed Future and never complete.
    return _inFlight[flightKey] ??= _fetchMonth(key, epoch).whenComplete(() {
      unawaited(_inFlight.remove(flightKey));
    });
  }

  Future<Result<List<Expense>, ExpenseFailure>> _fetchMonth(
    ({int householdId, int year, int month}) key,
    int epoch,
  ) async {
    final (:householdId, :year, :month) = key;
    try {
      final startDate = DateTime(year, month);
      final endDate = DateTime(year, month + 1, 0, 23, 59, 59);

      final data = await _client
          .from('expenses')
          .select('*, profiles(name)')
          .eq('household_id', householdId)
          .gte('date', startDate.toIso8601String())
          .lte('date', endDate.toIso8601String())
          .order('date')
          .timeout(kNetworkTimeout);

      final expenses = data.map(ExpenseModel.fromJson).toList();
      // A mutation landed while this fetch was in flight: hand the result to
      // the (pre-mutation) caller but never cache it, memory or prefs.
      if (epoch == _epoch) {
        _memory[key] = (
          expenses: expenses,
          expiresAt: DateTime.now().add(_memoryTtl),
        );
        // shortcut: single-key month cache only persists the current calendar
        // month so a previous-month report fetch cannot overwrite it; switch to
        // per-month keys if offline history for other months is needed.
        final now = DateTime.now();
        if (year == now.year && month == now.month) {
          await _monthCache.save(
            expenses,
            householdId: householdId,
            year: year,
            month: month,
          );
        }
      }
      return Success(expenses);
    } on Exception catch (e) {
      final cached = await _monthCache.load(
        householdId: householdId,
        year: year,
        month: month,
      );
      if (cached != null) {
        return Success(cached);
      }
      return Error(ExpenseFailure('Error al obtener gastos del mes: $e'));
    }
  }

  /// Drops month lists after a write. The epoch stops an in-flight fetch that
  /// started before the write from caching the pre-mutation result.
  void _invalidateMemory() {
    _epoch++;
    _memory.clear();
  }

  @override
  Future<Result<List<Expense>, ExpenseFailure>> getExpensesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async {
    try {
      var query = _client
          .from('expenses')
          .select('*, profiles(name)')
          .eq('household_id', householdId);

      if (categoryId != null) {
        query = query.eq('category_id', categoryId);
      }
      if (startDate != null) {
        query = query.gte('date', startDate.toIso8601String());
      }
      if (endDate != null) {
        query = query.lte('date', endDate.toIso8601String());
      }
      if (userUuid != null) {
        query = query.eq('user_uuid', userUuid);
      }

      final data = await query
          .order('date', ascending: false)
          .range(offset, offset + limit - 1)
          .timeout(kNetworkTimeout);

      final expenses = data.map(ExpenseModel.fromJson).toList();
      return Success(expenses);
    } on Exception catch (e) {
      return Error(ExpenseFailure('Error al obtener página de gastos: $e'));
    }
  }

  @override
  Future<Result<Expense, ExpenseFailure>> createExpense({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async {
    try {
      final data = await _client
          .from('expenses')
          .upsert({
            'amount': amount,
            'date': date.toIso8601String(),
            'description': description,
            'household_id': householdId,
            'category_id': categoryId,
            'user_uuid': userUuid,
            'client_id': clientId,
          }, onConflict: 'client_id')
          .select('*, profiles(name)')
          .single()
          .timeout(kNetworkTimeout);

      final expense = ExpenseModel.fromJson(data);
      _invalidateMemory();
      return Success(expense);
    } on Exception catch (e) {
      return Error(ExpenseFailure('Error al crear gasto: $e'));
    }
  }

  @override
  Future<Result<Expense, ExpenseFailure>> updateExpense({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    try {
      final data = await _client
          .from('expenses')
          .update({
            'amount': amount,
            'date': date.toIso8601String(),
            'description': description,
            'category_id': categoryId,
            'last_modified_at': DateTime.now().toIso8601String(),
          })
          .eq('id', id)
          .select('*, profiles(name)')
          .single()
          .timeout(kNetworkTimeout);

      final expense = ExpenseModel.fromJson(data);
      _invalidateMemory();
      return Success(expense);
    } on Exception catch (e) {
      return Error(ExpenseFailure('Error al actualizar gasto: $e'));
    }
  }

  @override
  Future<Result<void, ExpenseFailure>> deleteExpense({required int id}) async {
    try {
      await _client
          .from('expenses')
          .delete()
          .eq('id', id)
          .timeout(kNetworkTimeout);
      _invalidateMemory();
      return const Success(null);
    } on Exception catch (e) {
      return Error(ExpenseFailure('Error al eliminar gasto: $e'));
    }
  }

  @override
  Future<Result<Expense?, ExpenseFailure>> getExpenseById({
    required int id,
  }) async {
    try {
      final data = await _client
          .from('expenses')
          .select('*, profiles(name)')
          .eq('id', id)
          .maybeSingle()
          .timeout(kNetworkTimeout);

      if (data == null) {
        return const Success(null);
      }
      return Success(ExpenseModel.fromJson(data));
    } on Exception catch (e) {
      return Error(ExpenseFailure('Error al obtener gasto: $e'));
    }
  }
}
