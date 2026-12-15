import 'dart:math' as math;

import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';

/// Helpers puros del avance de proyectos. Sin Flutter ni IO — testeable con
/// `package:test`.
///
/// Reglas:
/// * total = Σ amount (con signo) de los aportes del proyecto.
/// * hasNegativeTotal = total < 0.
/// * isCompleted = target != null && total >= target (sugerencia; el status
///   del proyecto NO cambia automáticamente).
/// * progressPct = target != null && target > 0 ? total / target * 100 : null
///   (sin clamp; la UI clampa).
/// * monthlyAvgRate = total / meses transcurridos desde el primer aporte
///   (mínimo 1 mes; sin aportes ⇒ 0).
/// * etaDate = target != null && monthlyAvgRate > 0 && total < target
///   ? ahora + ceil((target - total) / monthlyAvgRate) meses : null.
/// * monthsLeft = meses entre ahora y etaDate, redondeando hacia arriba.
/// * sinceLastContribution = ahora − fecha del último aporte (null si no hay).
/// * milestone = hito alcanzado (25/50/75/100, sin overshoot; null si <25).
/// * monthlyNeededForDeadline = (target − total) / meses hasta deadline
///   (mín. 1), solo si hay deadline futuro y 0 <= total < target.
ProjectProgress computeProjectProgress({
  required Project project,
  required List<ProjectContribution> contributions,
  DateTime? now,
}) {
  final reference = now ?? DateTime.now();
  final total = contributions.fold<double>(
    0,
    (sum, contribution) => sum + contribution.amount,
  );
  final target = project.targetAmount;
  final span = _dateSpan(contributions);

  final monthsElapsed = span == null
      ? 0
      : math.max(1, monthsBetweenCeil(span.first, reference));
  final monthlyAvgRate = monthsElapsed == 0 ? 0.0 : total / monthsElapsed;

  final isCompleted = target != null && total >= target;
  final monthsToTarget =
      target == null || monthlyAvgRate <= 0 || total >= target
      ? null
      : ((target - total) / monthlyAvgRate).ceil();
  final etaDate = monthsToTarget == null
      ? null
      : addMonths(reference, monthsToTarget);
  final progressPct = target != null && target > 0
      ? (total / target) * 100
      : null;
  final deadline = project.deadline;
  final monthlyNeededForDeadline =
      target != null &&
          deadline != null &&
          deadline.isAfter(reference) &&
          total >= 0 &&
          total < target
      ? (target - total) / math.max(1, monthsBetweenCeil(reference, deadline))
      : null;

  return ProjectProgress(
    total: total,
    progressPct: progressPct,
    monthlyAvgRate: monthlyAvgRate,
    etaDate: etaDate,
    monthsLeft: etaDate == null ? null : monthsBetweenCeil(reference, etaDate),
    isCompleted: isCompleted,
    hasNegativeTotal: total < 0,
    sinceLastContribution: span == null
        ? null
        : reference.difference(span.last),
    milestone: milestoneFor(progressPct),
    hasMovementThisMonth: contributions.any(
      (contribution) => _isSameMonth(contribution.date, reference),
    ),
    createdThisMonth: _isSameMonth(project.createdAt, reference),
    monthlyNeededForDeadline: monthlyNeededForDeadline,
  );
}

/// Hito alcanzado por [progressPct]: 25, 50, 75 o 100 (el overshoot queda en
/// 100). `null` si no hay avance o es menor a 25.
int? milestoneFor(double? progressPct) {
  if (progressPct == null) {
    return null;
  }
  return switch (progressPct) {
    >= 100.0 => 100,
    >= 75.0 => 75,
    >= 50.0 => 50,
    >= 25.0 => 25,
    _ => null,
  };
}

/// Mismo año y mes calendario.
bool _isSameMonth(DateTime date, DateTime reference) =>
    date.year == reference.year && date.month == reference.month;

/// Meses entre [from] y [to], redondeando hacia arriba: un remanente de días
/// suma 1 mes. Negativo solo si [to] cae en un mes anterior a [from]
/// (retroceder dentro del mismo mes da 0).
int monthsBetweenCeil(DateTime from, DateTime to) {
  final monthDiff = (to.year - from.year) * 12 + to.month - from.month;
  return to.day > from.day ? monthDiff + 1 : monthDiff;
}

/// Suma [months] meses a [date] clampeando el día al fin de mes destino
/// (31 ene + 1 mes ⇒ 28/29 feb, no 3 mar).
DateTime addMonths(DateTime date, int months) {
  final lastDayOfTargetMonth = DateTime(
    date.year,
    date.month + months + 1,
    0,
  ).day;
  final day = math.min(date.day, lastDayOfTargetMonth);
  return DateTime(date.year, date.month + months, day);
}

/// Fechas extremas de [contributions]; `null` si la lista está vacía.
({DateTime first, DateTime last})? _dateSpan(
  List<ProjectContribution> contributions,
) {
  if (contributions.isEmpty) {
    return null;
  }
  var first = contributions.first.date;
  var last = first;
  for (final contribution in contributions.skip(1)) {
    if (contribution.date.isBefore(first)) {
      first = contribution.date;
    }
    if (contribution.date.isAfter(last)) {
      last = contribution.date;
    }
  }
  return (first: first, last: last);
}

/// Orden estable de metas: activos → completados → archivados; dentro de cada
/// estado, `progressPct` descendente (los sin target al final) y empate por
/// `createdAt` descendente. Único comparador de `projectsOverview` y del
/// reporte mensual de metas.
int compareProjectPriority({
  required Project projectA,
  required double? pctA,
  required Project projectB,
  required double? pctB,
}) {
  final byStatus = _statusRank(
    projectA.status,
  ).compareTo(_statusRank(projectB.status));
  if (byStatus != 0) {
    return byStatus;
  }

  if (pctA == null && pctB != null) {
    return 1;
  }
  if (pctA != null && pctB == null) {
    return -1;
  }
  if (pctA != null && pctB != null) {
    final byPct = pctB.compareTo(pctA);
    if (byPct != 0) {
      return byPct;
    }
  }

  return projectB.createdAt.compareTo(projectA.createdAt);
}

int _statusRank(ProjectStatus status) => switch (status) {
  ProjectStatus.active => 0,
  ProjectStatus.completed => 1,
  ProjectStatus.archived => 2,
};
