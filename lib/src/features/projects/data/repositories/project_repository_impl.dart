import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/models/project_contribution_model.dart';
import 'package:biyuya/src/features/projects/domain/models/project_model.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class ProjectRepositoryImpl implements ProjectRepositoryBase {
  const ProjectRepositoryImpl(this._client);

  final supabase.SupabaseClient _client;

  @override
  Future<Result<List<Project>, ProjectFailure>> getProjects({
    required int householdId,
  }) async {
    try {
      final data = await _client
          .from('projects')
          .select()
          .eq('household_id', householdId)
          .order('created_at', ascending: false)
          .timeout(kNetworkTimeout);

      final projects = data.map(ProjectModel.fromJson).toList();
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
    try {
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
      return const Success(null);
    } on Exception catch (e) {
      return Error(ProjectFailure('Error al eliminar aporte: $e'));
    }
  }
}
