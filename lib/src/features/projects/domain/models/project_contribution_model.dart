import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';

class ProjectContributionModel extends ProjectContribution {
  const ProjectContributionModel({
    required super.id,
    required super.householdId,
    required super.projectId,
    required super.amount,
    required super.date,
    required super.createdAt,
    super.description,
    super.incomeId,
    super.userUuid,
    super.userName,
    super.clientId,
    super.syncStatus,
  });

  factory ProjectContributionModel.fromJson(Map<String, dynamic> json) {
    final profiles = json['profiles'] as Map<String, dynamic>?;

    return ProjectContributionModel(
      id: (json['id'] as num).toInt(),
      householdId: (json['household_id'] as num).toInt(),
      projectId: (json['project_id'] as num).toInt(),
      amount: (json['amount'] as num).toDouble(),
      date: DateTime.parse(json['date'] as String),
      description: json['description'] as String?,
      incomeId: (json['income_id'] as num?)?.toInt(),
      userUuid: json['user_uuid'] as String?,
      userName: profiles?['name'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      clientId: json['client_id'] as String?,
      syncStatus: _parseSyncStatus(json['sync_status']),
    );
  }

  static ContributionSyncStatus _parseSyncStatus(dynamic value) =>
      value?.toString().toLowerCase() == 'pending'
      ? ContributionSyncStatus.pending
      : ContributionSyncStatus.synced;

  /// Sin `sync_status`: no es una columna del servidor.
  Map<String, dynamic> toJson() {
    return {
      'household_id': householdId,
      'project_id': projectId,
      'amount': amount,
      'date': date.toIso8601String(),
      'description': description,
      'income_id': incomeId,
      'user_uuid': userUuid,
      'client_id': clientId,
    };
  }
}
