import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/models/project_contribution_model.dart';
import 'package:biyuya/src/features/projects/domain/models/project_model.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class ProjectRepositoryImpl implements ProjectRepositoryBase {
  new(this._client);

  final supabase.SupabaseClient _client;

  final _projectsCache = <int, _CacheEntry<List<Project>>>{};

  /// Clave: (hogar, proyecto); `projectId` null = todos los aportes del hogar.
  final _contributionsCache =
      <(int, int?), _CacheEntry<List<ProjectContribution>>>{};

  /// Bumped by every successful mutation; a fetch that started earlier must not
  /// re-populate a cache with pre-mutation data.
  int _epoch = 0;

  /// The epoch stops an in-flight fetch from caching its pre-mutation result.
  void _invalidateProjects() {
    _epoch++;
    _projectsCache.clear();
  }

  void _invalidateContributions() {
    _epoch++;
    _contributionsCache.clear();
  }

  @override
  Future<Result<List<Project>, ProjectFailure>> getProjects({
    required int householdId,
  }) async {
    final cached = _projectsCache[householdId];
    if (cached != null && cached.isFresh) {
      return Success(List.of(cached.value));
    }

    try {
      final epoch = _epoch;
      final data = await _client
          .from('projects')
          .select()
          .eq('household_id', householdId)
          .order('created_at', ascending: false)
          .timeout(kNetworkTimeout);

      final projects = data.map(ProjectModel.fromJson).toList();
      if (epoch == _epoch) {
        _projectsCache[householdId] = _CacheEntry(projects);
      }
      return Success(projects);
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al obtener proyectos: $e'));
    }
  }

  @override
  Future<Result<Project?, ProjectFailure>> getProjectById({
    required int id,
  }) async {
    try {
      final data = await _client
          .from('projects')
          .select()
          .eq('id', id)
          .maybeSingle()
          .timeout(kNetworkTimeout);

      if (data == null) {
        return const Success(null);
      }
      return Success(ProjectModel.fromJson(data));
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al obtener proyecto: $e'));
    }
  }

  @override
  Future<Result<Project, ProjectFailure>> createProject({
    required int householdId,
    required String name,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async {
    try {
      final data = await _client
          .from('projects')
          .insert({
            'household_id': householdId,
            'name': name,
            'icon': icon,
            'color': color,
            'target_amount': targetAmount,
            'deadline': deadline?.toIso8601String(),
            'status': ProjectStatus.active.toJson(),
            'description': description,
          })
          .select()
          .single()
          .timeout(kNetworkTimeout);

      // Mutación: la cache deja de valer (es por hogar, un solo hogar en juego).
      _invalidateProjects();
      return Success(ProjectModel.fromJson(data));
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al crear proyecto: $e'));
    }
  }

  @override
  Future<Result<Project, ProjectFailure>> updateProject({
    required int id,
    required String name,
    required ProjectStatus status,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async {
    try {
      final data = await _client
          .from('projects')
          .update({
            'name': name,
            'icon': icon,
            'color': color,
            'target_amount': targetAmount,
            'deadline': deadline?.toIso8601String(),
            'status': status.toJson(),
            'description': description,
          })
          .eq('id', id)
          .select()
          .single()
          .timeout(kNetworkTimeout);

      _invalidateProjects();
      return Success(ProjectModel.fromJson(data));
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al actualizar proyecto: $e'));
    }
  }

  @override
  Future<Result<List<ProjectContribution>, ProjectFailure>> getContributions({
    required int householdId,
    int? projectId,
  }) async {
    final key = (householdId, projectId);
    final cached = _contributionsCache[key];
    if (cached != null && cached.isFresh) {
      return Success(List.of(cached.value));
    }

    try {
      final epoch = _epoch;
      var query = _client
          .from('project_contributions')
          .select('*, profiles(name)')
          .eq('household_id', householdId);

      if (projectId != null) {
        query = query.eq('project_id', projectId);
      }

      final data = await query
          .order('date', ascending: false)
          .timeout(kNetworkTimeout);

      final contributions = data
          .map(ProjectContributionModel.fromJson)
          .toList();
      if (epoch == _epoch) {
        _contributionsCache[key] = _CacheEntry(contributions);
      }
      return Success(contributions);
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al obtener aportes: $e'));
    }
  }

  @override
  Future<Result<ProjectContribution, ProjectFailure>> createContribution({
    required int householdId,
    required int projectId,
    required double amount,
    required DateTime date,
    required String userUuid,
    String? description,
    int? incomeId,
    String? clientId,
  }) async {
    try {
      final data = await _client
          .from('project_contributions')
          .upsert({
            'household_id': householdId,
            'project_id': projectId,
            'amount': amount,
            'date': date.toIso8601String(),
            'description': description,
            'income_id': incomeId,
            'user_uuid': userUuid,
            'client_id': clientId,
          }, onConflict: 'client_id')
          .select('*, profiles(name)')
          .single()
          .timeout(kNetworkTimeout);

      _invalidateContributions();
      return Success(ProjectContributionModel.fromJson(data));
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al crear aporte: $e'));
    }
  }

  @override
  Future<Result<ProjectContribution, ProjectFailure>> updateContribution({
    required int id,
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async {
    try {
      final data = await _client
          .from('project_contributions')
          .update({
            'amount': amount,
            'date': date.toIso8601String(),
            'description': description,
            'income_id': incomeId,
          })
          .eq('id', id)
          .select('*, profiles(name)')
          .single()
          .timeout(kNetworkTimeout);

      _invalidateContributions();
      return Success(ProjectContributionModel.fromJson(data));
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al actualizar aporte: $e'));
    }
  }

  @override
  Future<Result<void, ProjectFailure>> deleteContribution({
    required int id,
  }) async {
    try {
      await _client
          .from('project_contributions')
          .delete()
          .eq('id', id)
          .timeout(kNetworkTimeout);
      _invalidateContributions();
      return const Success(null);
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al eliminar aporte: $e'));
    }
  }
}

/// Entrada de cache en memoria con TTL corto (~30s): evita reconsultar lo mismo
/// al montar la home (overview + reporte piden los mismos datos). No persiste;
/// las mutaciones la tiran. Solo guarda éxitos.
class _CacheEntry<T> {
  new(this.value) : expiresAt = DateTime.now().add(_ttl);

  static const _ttl = Duration(seconds: 30);

  final T value;
  final DateTime expiresAt;

  bool get isFresh => DateTime.now().isBefore(expiresAt);
}
