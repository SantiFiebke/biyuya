import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_progress.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/reports/data/repositories/report_repository_impl.dart';
import 'package:biyuya/src/features/reports/domain/entities/category_breakdown.dart';
import 'package:biyuya/src/features/reports/domain/entities/monthly_report.dart';
import 'package:biyuya/src/features/reports/domain/entities/weekly_report.dart';
import 'package:biyuya/src/features/reports/domain/repositories/report_repository_base.dart';
import 'package:biyuya/src/navigation/domain/service/navigator_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations, GlobalMaterialLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class MockReportRepository extends Mock implements ReportRepositoryImpl {
  /// Stubs the secondary weekly report endpoint with a [ReportFailure] by
  /// default.
  ///
  /// `ReportView` mounts `WeeklyReportSection`, whose controller calls this
  /// repository. Returning an error makes the section shrink, so view tests
  /// only assert on the monthly report. Tests needing real data re-stub the
  /// method (last stub wins in mocktail).
  new() {
    when(
      () => getWeeklyReport(
        householdId: any(named: 'householdId'),
        weekStart: any(named: 'weekStart'),
        categories: any(named: 'categories'),
      ),
    ).thenAnswer((_) async => const Error(ReportFailure('unavailable')));
  }
}

class MockProjectRepository extends Mock implements ProjectRepositoryBase;

/// In-memory [PendingContributionStore] — never touches SharedPreferences.
class FakePendingContributionStore extends PendingContributionStore {
  new([List<ProjectContribution> initial = const []]) : _items = [...initial];

  final List<ProjectContribution> _items;

  List<ProjectContribution> get items => List.unmodifiable(_items);

  @override
  Future<List<ProjectContribution>> load() async => List.of(_items);

  @override
  Future<void> save(List<ProjectContribution> pending) async {
    _items
      ..clear()
      ..addAll(pending);
  }

  @override
  Future<void> add(ProjectContribution contribution) async =>
      _items.add(contribution);

  @override
  Future<void> remove(String clientId) async =>
      _items.removeWhere((e) => e.clientId == clientId);

  @override
  Future<void> clear() async => _items.clear();
}

// ---------------------------------------------------------------------------
// Fake IncomeRepository (serves incomes from a `'year-month'` map, else empty)
// ---------------------------------------------------------------------------

class FakeIncomeRepository implements IncomeRepositoryBase {
  final Map<String, List<Income>> incomesByMonth = <String, List<Income>>{};

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async => Success(incomesByMonth['$year-$month'] ?? const <Income>[]);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomes({
    required int householdId,
  }) async => const Success(<Income>[]);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async => throw UnimplementedError();

  @override
  Future<Result<Income, IncomeFailure>> createIncome({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async => throw UnimplementedError();

  @override
  Future<Result<Income, IncomeFailure>> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async => throw UnimplementedError();

  @override
  Future<Result<void, IncomeFailure>> deleteIncome({required int id}) async =>
      throw UnimplementedError();

  @override
  Future<Result<Income?, IncomeFailure>> getIncomeById({
    required int id,
  }) async => throw UnimplementedError();
}

// ---------------------------------------------------------------------------
// Fake AuthSessionController
// ---------------------------------------------------------------------------
class FakeAuthSessionController extends AuthSessionController {
  @override
  FutureOr<UserProfile?> build() {
    return const UserProfile(
      id: 'test-user-id',
      name: 'Test',
      lastName: 'User',
      householdId: '1',
    );
  }
}

/// Session without household → report controllers keep AsyncData(null).
class FakeNoHouseholdAuthSession extends AuthSessionController {
  @override
  FutureOr<UserProfile?> build() {
    return const UserProfile(
      id: 'test-user-id',
      name: 'Test',
      lastName: 'User',
    );
  }
}

// ---------------------------------------------------------------------------
// Async test helpers
// ---------------------------------------------------------------------------

/// Yield to the event loop twice so provider updates settle.
Future<void> waitForLoad() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

// ---------------------------------------------------------------------------
// Factory functions
// ---------------------------------------------------------------------------

Category makeCategory({
  int id = 1,
  String name = 'Test',
  int householdId = 1,
  double? budgetAmount,
  CategoryKind? kind,
}) {
  return Category(
    id: id,
    name: name,
    householdId: householdId,
    createdAt: DateTime(2025),
    budgetAmount: budgetAmount,
    kind: kind,
  );
}

Expense makeExpense({
  int id = 1,
  double amount = 100.0,
  String? description = 'Test expense',
  int householdId = 1,
  int categoryId = 1,
  DateTime? date,
  ExpenseSyncStatus syncStatus = ExpenseSyncStatus.synced,
}) {
  return Expense(
    id: id,
    amount: amount,
    date: date ?? DateTime(2025, 7),
    description: description,
    householdId: householdId,
    categoryId: categoryId,
    createdAt: DateTime(2025, 7),
    syncStatus: syncStatus,
  );
}

Income makeIncome({
  int id = 1,
  double amount = 100.0,
  int categoryId = 1,
  DateTime? date,
  String? description = 'Test income',
  String? userName,
  String? clientId,
  IncomeSyncStatus syncStatus = IncomeSyncStatus.synced,
}) {
  return Income(
    id: id,
    amount: amount,
    date: date ?? DateTime(2025, 7),
    householdId: 1,
    categoryId: categoryId,
    description: description,
    userName: userName,
    clientId: clientId,
    syncStatus: syncStatus,
    createdAt: DateTime(2025, 7),
  );
}

Project makeProject({
  int id = 1,
  String name = 'Vacaciones',
  int householdId = 1,
  ProjectStatus status = ProjectStatus.active,
  String? icon,
  String? color,
  double? targetAmount,
  DateTime? deadline,
  String? description,
}) {
  return Project(
    id: id,
    householdId: householdId,
    name: name,
    status: status,
    createdAt: DateTime(2026),
    icon: icon,
    color: color,
    targetAmount: targetAmount,
    deadline: deadline,
    description: description,
  );
}

ProjectContribution makeContribution({
  int id = 1,
  double amount = 100,
  DateTime? date,
  String? description = 'Aporte',
  int? incomeId,
  int projectId = 1,
  int householdId = 1,
  String? clientId,
  ContributionSyncStatus syncStatus = ContributionSyncStatus.synced,
}) {
  return ProjectContribution(
    id: id,
    householdId: householdId,
    projectId: projectId,
    amount: amount,
    date: date ?? DateTime(2026, 9, 10),
    description: description,
    incomeId: incomeId,
    clientId: clientId,
    createdAt: DateTime(2026, 9, 10),
    syncStatus: syncStatus,
  );
}

ProjectProgress makeProgress({
  double total = 0,
  double? progressPct,
  double monthlyAvgRate = 0,
  DateTime? etaDate,
  int? monthsLeft,
  bool isCompleted = false,
  bool? hasNegativeTotal,
  Duration? sinceLastContribution,
  int? milestone,
  bool hasMovementThisMonth = false,
  bool createdThisMonth = false,
  double? monthlyNeededForDeadline,
}) {
  return ProjectProgress(
    total: total,
    progressPct: progressPct,
    monthlyAvgRate: monthlyAvgRate,
    etaDate: etaDate,
    monthsLeft: monthsLeft,
    isCompleted: isCompleted,
    hasNegativeTotal: hasNegativeTotal ?? total < 0,
    sinceLastContribution: sinceLastContribution,
    milestone: milestone,
    hasMovementThisMonth: hasMovementThisMonth,
    createdThisMonth: createdThisMonth,
    monthlyNeededForDeadline: monthlyNeededForDeadline,
  );
}

MonthlyReport makeReport({
  double total = 1000,
  double previousTotal = 800,
  double variation = 25.0,
  int year = 2025,
  int month = 7,
  List<CategoryBreakdown> categoryBreakdowns = const <CategoryBreakdown>[],
  double incomeTotal = 0,
  List<CategoryBreakdown> incomeBreakdowns = const <CategoryBreakdown>[],
}) {
  return MonthlyReport(
    total: total,
    previousTotal: previousTotal,
    variation: variation,
    categoryBreakdowns: categoryBreakdowns,
    year: year,
    month: month,
    incomeTotal: incomeTotal,
    incomeBreakdowns: incomeBreakdowns,
  );
}

WeeklyReport makeWeeklyReport({
  DateTime? weekStart,
  DateTime? weekEnd,
  double total = 1000,
  double previousWeekTotal = 800,
  double variation = 25,
  int year = 2026,
  int week = 36,
}) {
  final start = weekStart ?? DateTime(2026, 9, 7);
  return WeeklyReport(
    weekStart: start,
    weekEnd: weekEnd ?? start.add(const Duration(days: 7)),
    total: total,
    previousWeekTotal: previousWeekTotal,
    variation: variation,
    breakdowns: const [],
    year: year,
    week: week,
  );
}

// ---------------------------------------------------------------------------
// Widget wrapper
// ---------------------------------------------------------------------------

Widget wrapTest({
  required Widget child,
  List<Override> overrides = const <Override>[],
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: const [
        ...GlobalCupertinoLocalizations.delegates,
        ...GlobalMaterialLocalizations.delegates,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('es', 'AR')],
      home: Scaffold(body: child),
    ),
  );
}

/// Same look as [wrapTest], but hosted inside a real [GoRouter] so widgets
/// reading `GoRouterState.of(context)` (e.g. `MovimientosSegmented`) work.
///
/// Extra routes let tests assert navigation targets (`context.go`).
Widget wrapTestRouted({
  required Widget child,
  List<Override> overrides = const <Override>[],
  String location = '/page',
  List<RouteBase> extraRoutes = const <RouteBase>[],
  ThemeData? theme,
}) {
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: location, builder: (_, _) => child),
      ...extraRoutes,
    ],
  );
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      theme: theme,
      routerConfig: router,
      localizationsDelegates: const [
        ...GlobalCupertinoLocalizations.delegates,
        ...GlobalMaterialLocalizations.delegates,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('es', 'AR')],
    ),
  );
}

/// Records navigation intents instead of driving a real GoRouter.
class FakeNavigator implements NavigatorBase {
  final List<String> pushed = <String>[];
  final List<String> went = <String>[];
  final List<String> replaced = <String>[];

  @override
  void go(String location, {Object? extra}) => went.add(location);

  @override
  void goNamed(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, dynamic> queryParameters = const {},
    Object? extra,
  }) => went.add(name);

  @override
  void push(String location, {Object? extra}) => pushed.add(location);

  @override
  void pushNamed(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, dynamic> queryParameters = const {},
    Object? extra,
  }) => pushed.add(name);

  @override
  void replace(String location, {Object? extra}) => replaced.add(location);
}

// ---------------------------------------------------------------------------
// Date picker helper
// ---------------------------------------------------------------------------

/// Picks the previous day in the already-open Material date picker and
/// confirms it, returning the chosen date.
///
/// On the 1st of the month the picker moves back one month first, so tests
/// never depend on the day the suite runs on.
Future<DateTime> pickPreviousDayInDatePicker(WidgetTester tester) async {
  final now = DateTime.now();
  final target = now.day == 1
      ? DateTime(now.year, now.month - 1, 15)
      : DateTime(now.year, now.month, now.day - 1);

  if (target.month != now.month || target.year != now.year) {
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
  }

  final dayCell = find.descendant(
    of: find.byType(CalendarDatePicker),
    matching: find.text('${target.day}'),
  );
  expect(dayCell, findsOneWidget);
  await tester.tap(dayCell);
  await tester.pumpAndSettle();

  // Confirm label varies with Flutter version casing ('ACEPTAR'/'Aceptar').
  final confirm = find.byWidgetPredicate(
    (widget) => widget is Text && widget.data?.toUpperCase() == 'ACEPTAR',
  );
  expect(confirm, findsOneWidget);
  await tester.tap(confirm);
  await tester.pumpAndSettle();

  return target;
}
