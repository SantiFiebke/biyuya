import 'package:biyuya/src/core/data/local/json_prefs.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_cache_codec.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:flutter/foundation.dart';

/// Outbox of expenses awaiting sync, backed by SharedPreferences.
///
/// Plain class (no Riverpod annotation) so it can be injected.
class PendingExpenseStore {
  const new();

  static const _key = 'pending_expenses';

  /// Serializa las mutaciones: dos read-modify-write concurrentes se pisaban y
  /// un `add` resucitaba un pendiente ya removido.
  static Future<void> _tail = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() op) {
    final next = _tail.then((_) => op());
    // Un fallo no rompe la cola de las operaciones siguientes.
    _tail = next.then<void>((_) {}, onError: (_, _) {});
    return next;
  }

  /// Lectura sin lock: `add`/`remove` la usan dentro de [_serialized].
  Future<List<Expense>> load() async =>
      await readJson(_key, _parse) ?? const [];

  Future<void> save(List<Expense> pending) =>
      _serialized(() => _write(pending));

  /// Dedupe por `clientId`: re-agregar el mismo gasto no lo duplica.
  Future<void> add(Expense expense) => _serialized(() async {
    final pending = await load();
    await _write([
      ...pending.where((e) => e.clientId != expense.clientId),
      expense,
    ]);
  });

  Future<void> remove(String clientId) => _serialized(() async {
    final pending = await load();
    await _write(pending.where((e) => e.clientId != clientId).toList());
  });

  Future<void> clear() => _serialized(() => removeJson(_key));

  Future<void> _write(List<Expense> pending) =>
      writeJson(_key, pending.map(expenseToCacheJson).toList());

  /// Tolerante a blob corrupto o raíz no-lista: se ignora y queda vacío.
  List<Expense> _parse(Object? decoded) {
    if (decoded is! List) {
      debugPrint('Pending expenses: el blob no es una lista, se ignora');
      return const [];
    }
    // Una entrada inválida se descarta (y se loguea) en vez de tirar y
    // bloquear el outbox entero.
    return decoded.map(_parseEntry).nonNulls.toList();
  }

  Expense? _parseEntry(Object? entry) {
    if (entry is! Map<String, dynamic>) {
      debugPrint('Pending expense descartado: la entrada no es un objeto');
      return null;
    }
    // on Object: una entrada corrupta puede tirar Format/Type/Cast errors.
    try {
      return expenseFromCacheJson(entry);
    } on Object catch (e, st) {
      debugPrint('Pending expense descartado: $e\n$st');
      return null;
    }
  }
}
