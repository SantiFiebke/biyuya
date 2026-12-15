import 'package:biyuya/src/features/projects/domain/entities/project.dart';

class ProjectModel extends Project {
  const ProjectModel({
    required super.id,
    required super.householdId,
    required super.name,
    required super.status,
    required super.createdAt,
    super.icon,
    super.color,
    super.targetAmount,
    super.deadline,
    super.description,
  });

  factory ProjectModel.fromJson(Map<String, dynamic> json) {
    return ProjectModel(
      id: (json['id'] as num).toInt(),
      householdId: (json['household_id'] as num).toInt(),
      name: json['name'] as String,
      icon: json['icon'] as String?,
      color: json['color'] as String?,
      targetAmount: (json['target_amount'] as num?)?.toDouble(),
      deadline: _parseDate(json['deadline'] as String?),
      status: ProjectStatus.fromJson(json['status'] as String?),
      description: json['description'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  static DateTime? _parseDate(String? raw) =>
      raw == null || raw.isEmpty ? null : DateTime.parse(raw);

  /// Sin `sync_status`: no es una columna del servidor.
  Map<String, dynamic> toJson() {
    return {
      'household_id': householdId,
      'name': name,
      'icon': icon,
      'color': color,
      'target_amount': targetAmount,
      'deadline': deadline?.toIso8601String(),
      'status': status.toJson(),
      'description': description,
    };
  }
}
