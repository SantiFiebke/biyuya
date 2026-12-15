import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../helpers/test_helpers.dart';

Project _project({
  int id = 1,
  String name = 'Vacaciones',
  ProjectStatus status = ProjectStatus.active,
  double? targetAmount,
  DateTime? createdAt,
}) {
  return Project(
    id: id,
    householdId: 1,
    name: name,
    status: status,
    createdAt: createdAt ?? DateTime(2026),
    targetAmount: targetAmount,
  );
}

void main() {
  late MockProjectRepository repository;
  final now = DateTime.now();
  final currentYear = now.year;
  final currentMonth = now.month;

  DateTime thisMonth(int day) => DateTime(currentYear, currentMonth, day);

  setUp(() {
    repository = MockProjectRepository();
  });

  ProviderContainer createContainer({
    List<ProjectContribution> pending = const [],
    AuthSessionController Function() authSession =
        FakeAuthSessionController.new,
    int? year,
    int? month,
  }) {
    final selectedYear = year ?? currentYear;
    final selectedMonth = month ?? currentMonth;
    final container = ProviderContainer(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repository),
        pendingContributionStoreProvider.overrideWithValue(
          FakePendingContributionStore(pending),
        ),
        authSessionControllerProvider.overrideWith(authSession),
      ],
    );
    addTearDown(container.dispose);
    container.listen(
      goalsMonthlyReportProvider(year: selectedYear, month: selectedMonth),
      (_, _) {},
    );
    return container;
  }

  group('goalsMonthlyReport', () {
    test('keeps the sign of contributions inside the selected month', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success([_project(targetAmount: 1000)]));
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          makeContribution(amount: 100, date: thisMonth(3)),
          makeContribution(id: 2, amount: -30, date: thisMonth(10)),
          // Fuera del mes: no suma (pero sí al total acumulado del avance).
          makeContribution(id: 3, amount: 50, date: DateTime(2020, 1, 5)),
        ]),
      );

      final report = await createContainer().read(
        goalsMonthlyReportProvider(
          year: currentYear,
          month: currentMonth,
        ).future,
      );

      expect(report.rows, hasLength(1));
      expect(report.rows.single.amountThisMonth, 70);
      expect(report.rows.single.progress.total, 120);
      expect(report.totalThisMonth, 70);
      expect(report.year, currentYear);
      expect(report.month, currentMonth);
      expect(report.hasMovementThisMonth, isTrue);
    });

    test('a month that nets zero still counts as movement', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success([_project(targetAmount: 1000)]));
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          makeContribution(amount: 100, date: thisMonth(3)),
          makeContribution(id: 2, amount: -100, date: thisMonth(4)),
        ]),
      );

      final report = await createContainer().read(
        goalsMonthlyReportProvider(
          year: currentYear,
          month: currentMonth,
        ).future,
      );

      expect(report.totalThisMonth, 0);
      expect(report.hasMovementThisMonth, isTrue);
    });

    test('is false when the selected month has no movement', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success([_project(targetAmount: 1000)]));
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          // Otro mes: hay aportes y avance, pero el mes del reporte no se movió.
          makeContribution(amount: 50, date: DateTime(2020, 1, 5)),
        ]),
      );

      final report = await createContainer().read(
        goalsMonthlyReportProvider(
          year: currentYear,
          month: currentMonth,
        ).future,
      );

      expect(report.rows, hasLength(1));
      expect(report.rows.single.amountThisMonth, 0);
      expect(report.totalThisMonth, 0);
      expect(report.hasMovementThisMonth, isFalse);
    });

    test('sums every row into totalThisMonth', () async {
      when(() => repository.getProjects(householdId: 1)).thenAnswer(
        (_) async => Success([
          _project(targetAmount: 1000),
          _project(id: 2, name: 'Notebook', targetAmount: 500),
        ]),
      );
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          makeContribution(amount: 80, date: thisMonth(2)),
          makeContribution(id: 2, projectId: 2, amount: 20, date: thisMonth(4)),
        ]),
      );

      final report = await createContainer().read(
        goalsMonthlyReportProvider(
          year: currentYear,
          month: currentMonth,
        ).future,
      );

      expect(report.totalThisMonth, 100);
    });

    test('excludes archived projects', () async {
      when(() => repository.getProjects(householdId: 1)).thenAnswer(
        (_) async => Success([
          _project(targetAmount: 100),
          _project(id: 2, status: ProjectStatus.archived, targetAmount: 100),
        ]),
      );
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => Success([
          makeContribution(amount: 10, date: thisMonth(2)),
          makeContribution(id: 2, projectId: 2, amount: 90, date: thisMonth(2)),
        ]),
      );

      final report = await createContainer().read(
        goalsMonthlyReportProvider(
          year: currentYear,
          month: currentMonth,
        ).future,
      );

      expect(report.rows.map((row) => row.project.id), [1]);
      expect(report.totalThisMonth, 10);
      // El movimiento del proyecto archivado también cuenta.
      expect(report.hasMovementThisMonth, isTrue);
    });

    test(
      'orders like the overview: pct desc, funds last, createdAt desc',
      () async {
        when(() => repository.getProjects(householdId: 1)).thenAnswer(
          (_) async => Success([
            _project(targetAmount: 100, createdAt: DateTime(2026)),
            _project(id: 2, createdAt: DateTime(2026, 1, 2)),
            _project(id: 3, targetAmount: 100, createdAt: DateTime(2026, 1, 3)),
            _project(
              id: 4,
              name: 'Notebook',
              status: ProjectStatus.completed,
              targetAmount: 100,
              createdAt: DateTime(2026, 1, 4),
            ),
          ]),
        );
        when(() => repository.getContributions(householdId: 1)).thenAnswer(
          (_) async => Success([
            makeContribution(amount: 50, date: thisMonth(2)),
            makeContribution(
              id: 2,
              projectId: 2,
              amount: 200,
              date: thisMonth(2),
            ),
            // Mismo pct que id 1: gana el createdAt más nuevo.
            makeContribution(
              id: 3,
              projectId: 3,
              amount: 50,
              date: thisMonth(2),
            ),
            makeContribution(
              id: 4,
              projectId: 4,
              amount: 100,
              date: thisMonth(2),
            ),
          ]),
        );

        final report = await createContainer().read(
          goalsMonthlyReportProvider(
            year: currentYear,
            month: currentMonth,
          ).future,
        );

        expect(report.rows.map((row) => row.project.id), [3, 1, 2, 4]);
        expect(report.rows[2].progress.progressPct, isNull);
        expect(report.rows[3].project.status, ProjectStatus.completed);
      },
    );

    test('isCurrentMonth is true for the running month', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => repository.getContributions(householdId: 1),
      ).thenAnswer((_) async => const Success([]));

      final report = await createContainer().read(
        goalsMonthlyReportProvider(
          year: currentYear,
          month: currentMonth,
        ).future,
      );

      expect(report.isCurrentMonth, isTrue);
      expect(report.hasMovementThisMonth, isFalse);
    });

    test('isCurrentMonth is false for a past month', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => repository.getContributions(householdId: 1),
      ).thenAnswer((_) async => const Success([]));

      final previous = DateTime(currentYear, currentMonth - 1);
      final report =
          await createContainer(
            year: previous.year,
            month: previous.month,
          ).read(
            goalsMonthlyReportProvider(
              year: previous.year,
              month: previous.month,
            ).future,
          );

      expect(report.isCurrentMonth, isFalse);
      expect(report.hasMovementThisMonth, isFalse);
    });

    test('merges pending contributions of existing projects', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success([_project(targetAmount: 1000)]));
      when(
        () => repository.getContributions(householdId: 1),
      ).thenAnswer((_) async => const Success([]));

      final report =
          await createContainer(
            pending: [
              makeContribution(
                id: -1,
                amount: 250,
                date: thisMonth(5),
                syncStatus: ContributionSyncStatus.pending,
              ),
              makeContribution(
                id: -2,
                amount: 999,
                projectId: 99,
                date: thisMonth(5),
                syncStatus: ContributionSyncStatus.pending,
              ),
            ],
          ).read(
            goalsMonthlyReportProvider(
              year: currentYear,
              month: currentMonth,
            ).future,
          );

      expect(report.rows.single.amountThisMonth, 250);
      expect(report.totalThisMonth, 250);
      // Un aporte pendiente del mes también es movimiento.
      expect(report.hasMovementThisMonth, isTrue);
    });

    test(
      'a pending already synced (same clientId) is not summed twice',
      () async {
        when(
          () => repository.getProjects(householdId: 1),
        ).thenAnswer((_) async => Success([_project(targetAmount: 1000)]));
        when(() => repository.getContributions(householdId: 1)).thenAnswer(
          (_) async => Success([
            makeContribution(amount: 300, date: thisMonth(3), clientId: 'c1'),
          ]),
        );

        final report =
            await createContainer(
              pending: [
                makeContribution(
                  id: -1,
                  amount: 300,
                  date: thisMonth(3),
                  clientId: 'c1',
                  syncStatus: ContributionSyncStatus.pending,
                ),
              ],
            ).read(
              goalsMonthlyReportProvider(
                year: currentYear,
                month: currentMonth,
              ).future,
            );

        expect(report.rows.single.amountThisMonth, 300);
        expect(report.rows.single.progress.total, 300);
        expect(report.totalThisMonth, 300);
        expect(report.hasMovementThisMonth, isTrue);
      },
    );

    test('a projects failure becomes an AsyncError', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => const Error(ProjectFailure('projects down')));

      final container = createContainer();
      await expectLater(
        container.read(
          goalsMonthlyReportProvider(
            year: currentYear,
            month: currentMonth,
          ).future,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('a contributions failure becomes an AsyncError', () async {
      when(
        () => repository.getProjects(householdId: 1),
      ).thenAnswer((_) async => Success([_project(targetAmount: 1000)]));
      when(() => repository.getContributions(householdId: 1)).thenAnswer(
        (_) async => const Error(ProjectFailure('contributions down')),
      );

      final container = createContainer();
      await expectLater(
        container.read(
          goalsMonthlyReportProvider(
            year: currentYear,
            month: currentMonth,
          ).future,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test(
      'without household returns an empty report, no repo queries',
      () async {
        final report =
            await createContainer(
              authSession: FakeNoHouseholdAuthSession.new,
            ).read(
              goalsMonthlyReportProvider(
                year: currentYear,
                month: currentMonth,
              ).future,
            );

        expect(report.rows, isEmpty);
        expect(report.totalThisMonth, 0);
        expect(report.isCurrentMonth, isTrue);
        expect(report.hasMovementThisMonth, isFalse);
        verifyNever(
          () => repository.getProjects(householdId: any(named: 'householdId')),
        );
        verifyNever(
          () => repository.getContributions(
            householdId: any(named: 'householdId'),
          ),
        );
      },
    );
  });
}
