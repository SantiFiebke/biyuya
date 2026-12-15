import 'package:biyuya/src/core/domain/failure.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:equatable/equatable.dart';
import 'package:multiple_result/multiple_result.dart';

class ProjectFailure extends Equatable implements Failure {
  const ProjectFailure(this.message);

  @override
  final String message;

  @override
  List<Object?> get props => [message];

  @override
  String toString() => message;
}

abstract interface class ProjectRepositoryBase {
  /// Obtiene todos los proyectos del household (cualquier status).
  Future<Result<List<Project>, ProjectFailure>> getProjects({
    required int householdId,
  });

  /// Obtiene un proyecto por id.
  Future<Result<Project?, ProjectFailure>> getProjectById({required int id});

  /// Crea un proyecto (status `active` por defecto en el repo).
  Future<Result<Project, ProjectFailure>> createProject({
    required int householdId,
    required String name,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  });

  /// Actualiza un proyecto completo, incluido su [ProjectStatus].
  Future<Result<Project, ProjectFailure>> updateProject({
    required int id,
    required String name,
    required ProjectStatus status,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  });

  /// Aportes del household; si [projectId] no es null, filtra por proyecto.
  Future<Result<List<ProjectContribution>, ProjectFailure>> getContributions({
    required int householdId,
    int? projectId,
  });

  /// Crea un aporte. [amount] con signo: positivo aporte, negativo retiro.
  Future<Result<ProjectContribution, ProjectFailure>> createContribution({
    required int householdId,
    required int projectId,
    required double amount,
    required DateTime date,
    required String userUuid,
    String? description,
    int? incomeId,
    String? clientId,
  });

  /// Actualiza un aporte existente.
  Future<Result<ProjectContribution, ProjectFailure>> updateContribution({
    required int id,
    required double amount,
    required DateTime date,
    String? description,
    int? incomeId,
  });

  /// Elimina un aporte.
  Future<Result<void, ProjectFailure>> deleteContribution({required int id});
}
