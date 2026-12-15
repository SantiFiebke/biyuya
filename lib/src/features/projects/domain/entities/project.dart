import 'package:equatable/equatable.dart';

/// Ciclo de vida de un proyecto de ahorro.
enum ProjectStatus {
  active('active'),
  completed('completed'),
  archived('archived');

  const ProjectStatus(this.value);

  final String value;

  // ignore: sort_constructors_first — factory para JSON con fallback.
  factory ProjectStatus.fromJson(String? json) => json == null || json.isEmpty
      ? ProjectStatus.active
      : ProjectStatus.values.firstWhere(
          (status) => status.value == json,
          orElse: () => ProjectStatus.active,
        );

  String toJson() => value;
}

/// Proyecto = contenedor de ahorro con lifecycle propio.
///
/// [targetAmount] y [deadline] son opcionales: sin target el proyecto es un
/// fondo libre (sin progreso porcentual ni ETA).
class Project extends Equatable {
  const Project({
    required this.id,
    required this.householdId,
    required this.name,
    required this.status,
    required this.createdAt,
    this.icon,
    this.color,
    this.targetAmount,
    this.deadline,
    this.description,
  });

  final int id;
  final int householdId;
  final String name;
  final String? icon;
  final String? color;
  final double? targetAmount;
  final DateTime? deadline;
  final ProjectStatus status;
  final String? description;
  final DateTime createdAt;

  @override
  List<Object?> get props => [
    id,
    householdId,
    name,
    icon,
    color,
    targetAmount,
    deadline,
    status,
    description,
    createdAt,
  ];
}
