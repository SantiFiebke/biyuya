import 'dart:convert';

import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_cache_codec.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Outbox of expenses awaiting sync, backed by [SharedPreferences].
///
/// Plain class (no Riverpod annotation) so it can be injected.
class PendingExpenseStore {
  const PendingExpenseStore();

  static const _key = 'pending_expenses';

  Future<List<Expense>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) {
      return const [];
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e, st) {
      debugPrint('Pending expenses blob corrupto, se ignora: $e\n$st');
      return const [];
    }
    if (decoded is! List) {
      debugPrint('Pending expenses: el blob no es una lista, se ignora');
      return const [];
    }

    // Tolerante a entradas inválidas: una fila corrupta se descarta (y se
    // loguea) en vez de tirar y bloquear el outbox entero.
    final loaded = <Expense>[];
    for (final entry in decoded) {
      // on Object: una entrada corrupta puede tirar Format/Type/Cast errors.
      try {
        loaded.add(expenseFromCacheJson(entry as Map<String, dynamic>));
      } on Object catch (e, st) {
        debugPrint('Pending expense descartado: $e\n$st');
      }
    }
    return loaded;
  }

  Future<void> save(List<Expense> pending) {
    return writeJson(_key, pending.map(expenseToCacheJson).toList());
  }

  Future<void> add(Expense expense) async {
    final pending = await load();
    await save([...pending, expense]);
  }

  Future<void> remove(String clientId) async {
    final pending = await load();
    await save(pending.where((e) => e.clientId != clientId).toList());
  }

  Future<void> clear() => removeJson(_key);
}
