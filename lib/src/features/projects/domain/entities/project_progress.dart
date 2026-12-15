import 'package:equatable/equatable.dart';

/// Snapshot derivado (puro) del avance de un proyecto.
///
/// Ningún campo muta el lifecycle del proyecto: [isCompleted] es una
/// sugerencia para la UI, no un cambio automático de `Project.status`.
class ProjectProgress extends Equatable {
  const ProjectProgress({
    required this.total,
    required this.progressPct,
    required this.monthlyAvgRate,
    required this.etaDate,
    required this.monthsLeft,
    required this.isCompleted,
    required this.hasNegativeTotal,
    required this.sinceLastContribution,
    this.milestone,
    this.hasMovementThisMonth = false,
    this.createdThisMonth = false,
    this.monthlyNeededForDeadline,
  });

  /// Σ amount de los aportes (con signo, puede ser negativo).
  final double total;

  /// (total / target) * 100; `null` si el proyecto no tiene target.
  /// Sin clamp: la UI decide cómo mostrarlo.
  final double? progressPct;

  /// Neto total / meses transcurridos desde el primer aporte (mín. 1 mes).
  final double monthlyAvgRate;

  /// Fecha estimada en la que se alcanza el target; `null` si no aplica.
  final DateTime? etaDate;

  /// Meses entre hoy y [etaDate], redondeado hacia arriba.
  final int? monthsLeft;

  /// total >= target (sugerencia; no cambia `Project.status`).
  final bool isCompleted;

  /// total < 0 (más retiros que aportes).
  final bool hasNegativeTotal;

  /// Tiempo desde el último aporte; `null` si no hay aportes.
  final Duration? sinceLastContribution;

  /// Hito alcanzado: 25, 50, 75 o 100 (100 = meta alcanzada, sin overshoot).
  /// `null` si el proyecto no tiene target o el avance es menor a 25.
  final int? milestone;

  /// Hay al menos un movimiento (aporte o retiro) en el mes de referencia.
  final bool hasMovementThisMonth;

  /// El proyecto fue creado en el mes de referencia.
  final bool createdThisMonth;

  /// Aporte mensual necesario para llegar al target antes del deadline.
  /// `null` si falta target/deadline, el deadline ya pasó, o el rango no aplica.
  final double? monthlyNeededForDeadline;

  @override
  List<Object?> get props => [
    total,
    progressPct,
    monthlyAvgRate,
    etaDate,
    monthsLeft,
    isCompleted,
    hasNegativeTotal,
    sinceLastContribution,
    milestone,
    hasMovementThisMonth,
    createdThisMonth,
    monthlyNeededForDeadline,
  ];
}
