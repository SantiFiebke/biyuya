import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/utils/project_math.dart';
import 'package:flutter_test/flutter_test.dart';

Project _project({double? target, DateTime? createdAt, DateTime? deadline}) {
  return Project(
    id: 1,
    householdId: 42,
    name: 'Vacaciones',
    status: ProjectStatus.active,
    createdAt: createdAt ?? DateTime(2026),
    targetAmount: target,
    deadline: deadline,
  );
}

ProjectContribution _contribution({
  required int id,
  required double amount,
  required DateTime date,
}) {
  return ProjectContribution(
    id: id,
    householdId: 42,
    projectId: 1,
    amount: amount,
    date: date,
    createdAt: date,
  );
}

void main() {
  final now = DateTime(2026, 6);

  group('computeProjectProgress', () {
    test('suma con signo, ritmo, ETA y meses restantes', () {
      final progress = computeProjectProgress(
        project: _project(target: 200),
        contributions: [
          _contribution(id: 1, amount: 100, date: DateTime(2026)),
          _contribution(id: 2, amount: -20, date: DateTime(2026, 3)),
        ],
        now: now,
      );

      expect(progress.total, 80);
      expect(progress.progressPct, 40);
      // 5 meses desde el primer aporte ⇒ 80 / 5.
      expect(progress.monthlyAvgRate, 16);
      // ceil(120 / 16) = 8 meses ⇒ 1 feb 2027.
      expect(progress.etaDate, DateTime(2027, 2));
      expect(progress.monthsLeft, 8);
      expect(progress.sinceLastContribution, const Duration(days: 92));
      expect(progress.isCompleted, isFalse);
      expect(progress.hasNegativeTotal, isFalse);
    });

    test('sin aportes: todo en cero, sin ETA ni porcentaje', () {
      final progress = computeProjectProgress(
        project: _project(target: 100),
        contributions: const [],
        now: now,
      );

      expect(progress.total, 0);
      expect(progress.progressPct, 0);
      expect(progress.monthlyAvgRate, 0);
      expect(progress.etaDate, isNull);
      expect(progress.monthsLeft, isNull);
      expect(progress.sinceLastContribution, isNull);
    });

    test('total negativo no genera ETA', () {
      final progress = computeProjectProgress(
        project: _project(target: 500),
        contributions: [
          _contribution(id: 1, amount: 50, date: DateTime(2026)),
          _contribution(id: 2, amount: -80, date: DateTime(2026, 2)),
        ],
        now: now,
      );

      expect(progress.total, -30);
      expect(progress.hasNegativeTotal, isTrue);
      expect(progress.etaDate, isNull);
    });

    test('target alcanzado: isCompleted sin ETA (status no cambia)', () {
      final project = _project(target: 100);
      final progress = computeProjectProgress(
        project: project,
        contributions: [
          _contribution(id: 1, amount: 150, date: DateTime(2026)),
        ],
        now: now,
      );

      expect(progress.isCompleted, isTrue);
      expect(progress.etaDate, isNull);
      expect(progress.progressPct, 150);
      expect(project.status, ProjectStatus.active);
    });

    test('proyecto sin target: progressPct y ETA nulos', () {
      final progress = computeProjectProgress(
        project: _project(),
        contributions: [
          _contribution(id: 1, amount: 300, date: DateTime(2026)),
        ],
        now: now,
      );

      expect(progress.progressPct, isNull);
      expect(progress.etaDate, isNull);
      expect(progress.isCompleted, isFalse);
      expect(progress.total, 300);
    });

    test('target 0 cuenta como sin target para el porcentaje', () {
      final progress = computeProjectProgress(
        project: _project(target: 0),
        contributions: [_contribution(id: 1, amount: 10, date: DateTime(2026))],
        now: now,
      );

      expect(progress.progressPct, isNull);
    });

    test('ritmo con mínimo 1 mes si el aporte es de hoy', () {
      final progress = computeProjectProgress(
        project: _project(target: 100),
        contributions: [_contribution(id: 1, amount: 30, date: now)],
        now: now,
      );

      // monthsBetweenCeil(hoy, hoy) = 0 ⇒ se clampa a 1 mes.
      expect(progress.monthlyAvgRate, 30);
      // ceil(70 / 30) = 3 meses.
      expect(progress.etaDate, DateTime(2026, 9));
      expect(progress.monthsLeft, 3);
    });

    test('span tolera aportes desordenados', () {
      final progress = computeProjectProgress(
        project: _project(target: 150),
        contributions: [
          _contribution(id: 1, amount: 60, date: DateTime(2026, 3)),
          _contribution(id: 2, amount: 40, date: DateTime(2026)),
        ],
        now: now,
      );

      expect(progress.total, 100);
      expect(progress.sinceLastContribution, const Duration(days: 92));
      // 5 meses desde el primer aporte: 100 / 5.
      expect(progress.monthlyAvgRate, 20);
    });
  });

  group('milestoneFor', () {
    test('maps progress percentages to the reached milestone', () {
      expect(milestoneFor(null), isNull);
      expect(milestoneFor(10), isNull);
      expect(milestoneFor(25), 25);
      expect(milestoneFor(49.9), 25);
      expect(milestoneFor(50), 50);
      expect(milestoneFor(75), 75);
      expect(milestoneFor(99.9), 75);
      expect(milestoneFor(100), 100);
      // Overshoot queda en 100 (sin hitos extra).
      expect(milestoneFor(130), 100);
    });
  });

  group('computeProjectProgress month flags', () {
    test('hasMovementThisMonth true for a contribution in the same month', () {
      final progress = computeProjectProgress(
        project: _project(target: 100),
        contributions: [_contribution(id: 1, amount: 20, date: now)],
        now: now,
      );

      expect(progress.hasMovementThisMonth, isTrue);
    });

    test('hasMovementThisMonth true for a withdrawal in the same month', () {
      final progress = computeProjectProgress(
        project: _project(target: 100),
        contributions: [
          _contribution(id: 1, amount: 50, date: DateTime(2026, 5)),
          _contribution(id: 2, amount: -20, date: now),
        ],
        now: now,
      );

      expect(progress.hasMovementThisMonth, isTrue);
    });

    test('hasMovementThisMonth false when the movement is a past month', () {
      final progress = computeProjectProgress(
        project: _project(target: 100),
        contributions: [
          _contribution(id: 1, amount: 50, date: DateTime(2026, 5, 20)),
        ],
        now: now,
      );

      expect(progress.hasMovementThisMonth, isFalse);
    });

    test('hasMovementThisMonth false without contributions', () {
      final progress = computeProjectProgress(
        project: _project(target: 100),
        contributions: const [],
        now: now,
      );

      expect(progress.hasMovementThisMonth, isFalse);
    });

    test('createdThisMonth true when the project was created this month', () {
      final progress = computeProjectProgress(
        project: _project(createdAt: DateTime(2026, 6, 3)),
        contributions: const [],
        now: now,
      );

      expect(progress.createdThisMonth, isTrue);
    });

    test('createdThisMonth false when the project is from another month', () {
      final progress = computeProjectProgress(
        project: _project(createdAt: DateTime(2026, 5, 31)),
        contributions: const [],
        now: now,
      );

      expect(progress.createdThisMonth, isFalse);
    });
  });

  group('monthlyNeededForDeadline', () {
    test('future deadline with total below target uses the formula', () {
      // 7 meses hasta el 31/12 (remanente de días suma 1): 700 / 7 = 100.
      final progress = computeProjectProgress(
        project: _project(target: 1000, deadline: DateTime(2026, 12, 31)),
        contributions: [_contribution(id: 1, amount: 300, date: now)],
        now: now,
      );

      expect(progress.monthlyNeededForDeadline, 100);
    });

    test('deadline today or in the past yields null', () {
      expect(
        computeProjectProgress(
          project: _project(target: 1000, deadline: now),
          contributions: [_contribution(id: 1, amount: 300, date: now)],
          now: now,
        ).monthlyNeededForDeadline,
        isNull,
      );
      expect(
        computeProjectProgress(
          project: _project(target: 1000, deadline: DateTime(2026, 5)),
          contributions: [_contribution(id: 1, amount: 300, date: now)],
          now: now,
        ).monthlyNeededForDeadline,
        isNull,
      );
    });

    test('without target yields null', () {
      final progress = computeProjectProgress(
        project: _project(deadline: DateTime(2027)),
        contributions: [_contribution(id: 1, amount: 300, date: now)],
        now: now,
      );

      expect(progress.monthlyNeededForDeadline, isNull);
    });

    test('total at or above target yields null', () {
      final progress = computeProjectProgress(
        project: _project(target: 1000, deadline: DateTime(2027)),
        contributions: [_contribution(id: 1, amount: 1000, date: now)],
        now: now,
      );

      expect(progress.monthlyNeededForDeadline, isNull);
    });

    test('negative total yields null', () {
      final progress = computeProjectProgress(
        project: _project(target: 1000, deadline: DateTime(2027)),
        contributions: [_contribution(id: 1, amount: -50, date: now)],
        now: now,
      );

      expect(progress.monthlyNeededForDeadline, isNull);
    });
  });

  group('monthsBetweenCeil', () {
    test('redondea hacia arriba con remanente de días y admite negativos', () {
      // 1 mes + 5 días.
      expect(
        monthsBetweenCeil(DateTime(2026, 1, 15), DateTime(2026, 2, 20)),
        2,
      );
      expect(monthsBetweenCeil(DateTime(2026), DateTime(2026, 2)), 1);
      expect(monthsBetweenCeil(DateTime(2026, 2), DateTime(2026)), -1);
    });
  });

  group('addMonths', () {
    test('clampea el día al fin de mes destino', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2024, 1, 31), 1), DateTime(2024, 2, 29));
    });
  });
}
