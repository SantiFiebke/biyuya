import 'dart:convert';

import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Outbox of project contributions awaiting sync, backed by
/// [SharedPreferences].
///
/// Plain class (no Riverpod annotation) so it can be injected.
///
/// ponytail: third copy of the outbox pattern (expenses, incomes, now
/// contributions). Merge into one generic store if a fourth module appears.
class PendingContributionStore {
  const PendingContributionStore();

  static const _key = 'pending_contributions';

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
  Future<List<ProjectContribution>> load() => _loadRaw();

  /// Tolerante a blobs corruptos o legacy: una entrada inválida se descarta (y
  /// se loguea) en vez de tirar, para no bloquear el outbox entero.
  Future<List<ProjectContribution>> _loadRaw() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) {
      return const [];
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e, st) {
      debugPrint('Pending contributions blob corrupto, se ignora: $e\n$st');
      return const [];
    }
    if (decoded is! List) {
      debugPrint('Pending contributions: el blob no es una lista, se ignora');
      return const [];
    }

    final loaded = <ProjectContribution>[];
    for (final entry in decoded) {
      // on Object: una entrada corrupta puede tirar Format/Type/Cast errors.
      try {
        loaded.add(_fromJson(entry as Map<String, dynamic>));
      } on Object catch (e, st) {
        debugPrint('Pending contribution descartado: $e\n$st');
      }
    }
    return loaded;
  }

  Future<void> save(List<ProjectContribution> pending) =>
      _serialized(() => _saveRaw(pending));

  /// Dedupe por `clientId`: re-agregar el mismo aporte no lo duplica.
  Future<void> add(ProjectContribution contribution) => _serialized(() async {
    final pending = await _loadRaw();
    await _saveRaw([
      ...pending.where((e) => e.clientId != contribution.clientId),
      contribution,
    ]);
  });

  Future<void> remove(String clientId) => _serialized(() async {
    final pending = await _loadRaw();
    await _saveRaw(pending.where((e) => e.clientId != clientId).toList());
  });

  Future<void> clear() => _serialized(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  });

  Future<void> _saveRaw(List<ProjectContribution> pending) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(pending.map(_toJson).toList());
    await prefs.setString(_key, encoded);
  }

  // Full map including id/created_at/sync_status, unlike
  // ProjectContributionModel.toJson (insert payload).
  Map<String, dynamic> _toJson(ProjectContribution contribution) {
    return {
      'id': contribution.id,
      'client_id': contribution.clientId,
      'household_id': contribution.householdId,
      'project_id': contribution.projectId,
      'amount': contribution.amount,
      'date': contribution.date.toIso8601String(),
      'description': contribution.description,
      'income_id': contribution.incomeId,
      'user_uuid': contribution.userUuid,
      'user_name': contribution.userName,
      'created_at': contribution.createdAt.toIso8601String(),
      'sync_status': contribution.syncStatus.name,
    };
  }

  ProjectContribution _fromJson(Map<String, dynamic> json) {
    return ProjectContribution(
      id: (json['id'] as num).toInt(),
      householdId: (json['household_id'] as num).toInt(),
      projectId: (json['project_id'] as num).toInt(),
      amount: (json['amount'] as num).toDouble(),
      date: DateTime.parse(json['date'] as String),
      description: json['description'] as String?,
      incomeId: (json['income_id'] as num?)?.toInt(),
      userUuid: json['user_uuid'] as String?,
      userName: json['user_name'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      clientId: json['client_id'] as String?,
      syncStatus: ContributionSyncStatus.values.byName(
        json['sync_status'] as String,
      ),
    );
  }
}
