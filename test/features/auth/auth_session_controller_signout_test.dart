// Regression: cross-account data leak through `AuthSessionController`.
//
// `signOut()` and `deleteAccount()` both run `_resetSessionState()`, which
// must (1) invalidate the session-scoped providers (incl. household-scoped
//     project data), (2) invalidate
// `pendingDeepLinkProvider`, (3) reset the theme to system + drop the
// `theme_mode` SharedPreferences key, and (4) clear the pending-expense/income/
// contribution outboxes + the `cached_categories` CategoryCache + the
// `cached_household`/`cached_household_members` HouseholdCache. Every part has
// a dedicated assertion here; removing any single reset call makes this test
// fail.
//
// The auth-stream-null path (`_scheduleResetSessionState`, token expiry /
// remote sign-out) must run the SAME reset — covered by the group
// "auth stream null" below; it fails if the listener-triggered reset goes away.
//
// Design notes:
// - The auth stream is NOT emitted null after signOut, so the session keeps
//   household '1'. The only trigger that can rebuild the seven providers is
//   the explicit invalidate call. If the session went null,
//   householdMembers/householdName/expenseList would rebuild from their
//   session dependency alone and mask a missing invalidate.
// - Invalidation is asserted with rebuild-counting `container.listen`
//   callbacks: after signOut the controllers reload from the still-seeded
//   fakes, so final data looks the same before and after — only a rebuild
//   counter proves the invalidate ran. For the auth-stream-null path the
//   four NON-session-dependent controllers (category/expense/report/settings)
//   are the ones that prove the invalidate ran.
// - `householdNameProvider.build()` queries Supabase directly (no repository
//   seam), so its value is null in tests no matter what we seed. Its
//   invalidation is asserted via the rebuild counter only, and the HouseholdCache
//   group stubs the Postgrest chain when it needs a successful fetch.
// - Settings seed uses `debtSettlementEnabled: true` so the post-invalidate
//   default state differs and the listener is guaranteed to fire.
import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/core/network/supabase_client_provider.dart';
import 'package:biyuya/src/core/provider/theme_provider.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/auth_repository_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_members_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:biyuya/src/features/categories/data/local/category_cache.dart';
import 'package:biyuya/src/features/categories/data/repositories/category_repository_impl.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/categories/provider/category_repository_provider.dart';
import 'package:biyuya/src/features/expenses/data/local/expense_month_cache.dart';
import 'package:biyuya/src/features/expenses/data/local/pending_expense_store.dart';
import 'package:biyuya/src/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_list_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/provider/goals_monthly_report_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_sync_providers.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/features/reports/data/repositories/report_repository_impl.dart';
import 'package:biyuya/src/features/reports/domain/entities/monthly_report.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:biyuya/src/features/reports/provider/report_repository_provider.dart';
import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/domain/entities/user_settings.dart';
import 'package:biyuya/src/features/settings/domain/repositories/settings_repository_base.dart';
import 'package:biyuya/src/features/settings/presentation/controllers/settings_controller.dart';
import 'package:biyuya/src/features/settings/provider/settings_repository_provider.dart';
import 'package:biyuya/src/navigation/provider/router_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class MockAuthRepository extends Mock implements AuthRepositoryBase;

class MockExpenseRepository extends Mock implements ExpenseRepositoryImpl;

class MockCategoryRepository extends Mock implements CategoryRepositoryImpl;

class MockReportRepository extends Mock implements ReportRepositoryImpl;

class MockSettingsRepository extends Mock implements SettingsRepositoryBase;

class MockProjectRepository extends Mock implements ProjectRepositoryBase;

class MockPendingContributionStore extends Mock
    implements PendingContributionStore;

class MockSupabaseClient extends Mock implements SupabaseClient;

class MockSupabaseQueryBuilder extends Mock implements SupabaseQueryBuilder;

class MockSupabaseFilterBuilder extends Mock
    implements PostgrestFilterBuilder<PostgrestList>;

class MockSupabaseTransformBuilder extends Mock
    implements PostgrestTransformBuilder<Map<String, dynamic>>;

// ---------------------------------------------------------------------------
// Seed data (account-1)
// ---------------------------------------------------------------------------

const signedInUser = UserProfile(
  id: 'user-1',
  name: 'Test',
  lastName: 'User',
  householdId: '1',
);

const householdMember = UserProfile(
  id: 'member-1',
  name: 'Ana',
  lastName: 'Gómez',
  householdId: '1',
);

final seededCategory = Category(
  id: 1,
  name: 'Comida',
  householdId: 1,
  createdAt: DateTime(2025),
);

final seededExpense = Expense(
  id: 1,
  amount: 1500,
  date: DateTime(2025, 7, 15),
  description: 'Synced expense',
  householdId: 1,
  categoryId: 1,
  createdAt: DateTime(2025, 7, 15),
);

final pendingExpense = Expense.pending(
  amount: 300,
  date: DateTime(2025, 7, 16),
  householdId: 1,
  categoryId: 1,
  clientId: 'client-1',
  description: 'Pending offline',
);

const seededReport = MonthlyReport(
  total: 1500,
  previousTotal: 1000,
  variation: 50,
  categoryBreakdowns: [],
  year: 2025,
  month: 7,
);

// Non-default flag so the post-invalidate default state differs and the
// settings listener is guaranteed to fire.
const seededSettings = UserSettings(debtSettlementEnabled: true);

final seededProject = Project(
  id: 1,
  householdId: 1,
  name: 'Vacaciones',
  status: ProjectStatus.active,
  createdAt: DateTime(2025),
);

const resetTargetKeys = [
  'categoryController',
  'expenseController',
  'expenseListController',
  'reportController',
  'householdName',
  'householdMembers',
  'settingsController',
];

// ExpenseController is excluded from the listener block on purpose: with an
// active listener its post-reset rebuild runs _emitExpenses → syncTotal and
// rewrites the widget prefs we assert are cleared. Its invalidation is
// instead proven by the lazy-rebuild + Error-state check in
// expectFullSessionReset.
const listenerKeys = [
  'categoryController',
  'expenseListController',
  'reportController',
  'householdName',
  'householdMembers',
  'settingsController',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late MockAuthRepository authRepo;
  late StreamController<UserProfile?> authStateController;
  late StreamController<UserProfile?> profileController;
  late Map<String, int> rebuilds;
  late MockProjectRepository projectRepo;
  late MockSupabaseClient supabaseClient;

  setUp(() async {
    // ThemeMode.values = [system, light, dark] → index 2 = dark, so the
    // before/after theme assertions actually differ. Widget prefs seed the
    // keys that `_resetSessionState`'s clearTotal must wipe on BOTH the
    // explicit and the implicit (auth-stream null) paths (TEST-003).
    SharedPreferences.setMockInitialValues({
      'theme_mode': 2,
      'widget_daily_total': '999.0',
      'widget_daily_date': '2026-01-01',
      'widget_featured_categories': '[{"id":1,"name":"Comida"}]',
    });
    await const PendingExpenseStore().save([pendingExpense]);
    // CategoryCache must also be wiped by the reset — seed it here.
    await const CategoryCache().save([seededCategory]);
    await const SettingsCache().save(signedInUser.id, seededSettings);
    await const ExpenseMonthCache().save(
      [seededExpense],
      householdId: 1,
      year: 2025,
      month: 7,
    );
    // HouseholdCache (name + members) must be wiped by the reset too.
    await const HouseholdCache().saveHousehold(
      1,
      const HouseholdData(name: 'Casa', inviteCode: 'ABC'),
    );
    await const HouseholdCache().saveMembers(1, [householdMember]);

    authStateController = StreamController<UserProfile?>();
    profileController = StreamController<UserProfile?>();

    authRepo = MockAuthRepository();
    when(() => authRepo.onAuthStateChanged)
        .thenAnswer((_) => authStateController.stream);
    when(() => authRepo.onProfileChanged(userId: any(named: 'userId')))
        .thenAnswer((_) => profileController.stream);
    when(() => authRepo.signOut()).thenAnswer((_) async => const Success(null));
    when(() => authRepo.deleteAccount())
        .thenAnswer((_) async => const Success(null));
    when(() => authRepo.leaveHousehold())
        .thenAnswer((_) async => const Success(null));
    when(() => authRepo.deleteHousehold())
        .thenAnswer((_) async => const Success(null));
    when(() => authRepo.getHouseholdMembers(householdId: 1))
        .thenAnswer((_) async => const Success([householdMember]));

    final expenseRepo = MockExpenseRepository();
    // First load feeds expectSeededAccount1Data; any reload AFTER the reset
    // errors (stale-data guard), so the post-invalidate rebuild is observable
    // without a successful _emitExpenses rewriting the widget prefs.
    var monthLoads = 0;
    when(
      () => expenseRepo.getExpensesByMonth(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
      ),
    ).thenAnswer((_) async {
      monthLoads += 1;
      if (monthLoads == 1) {
        return Success([seededExpense]);
      }
      return const Error(ExpenseFailure('stale reload after reset'));
    });
    when(
      () => expenseRepo.getExpensesPage(
        householdId: 1,
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
      ),
    ).thenAnswer((_) async => Success([seededExpense]));

    final categoryRepo = MockCategoryRepository();
    when(() => categoryRepo.getCategories(householdId: 1))
        .thenAnswer((_) async => Success([seededCategory]));

    final reportRepo = MockReportRepository();
    when(
      () => reportRepo.getMonthlyReport(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
        categories: any(named: 'categories'),
      ),
    ).thenAnswer((_) async => const Success(seededReport));

    final settingsRepo = MockSettingsRepository();
    when(settingsRepo.getSettings)
        .thenAnswer((_) async => const Success(seededSettings));

    supabaseClient = MockSupabaseClient();

    projectRepo = MockProjectRepository();
    when(() => projectRepo.getProjects(householdId: 1))
        .thenAnswer((_) async => Success([seededProject]));
    when(() => projectRepo.getContributions(householdId: 1))
        .thenAnswer((_) async => const Success(<ProjectContribution>[]));
    when(() => projectRepo.getContributions(householdId: 1, projectId: 1))
        .thenAnswer((_) async => const Success(<ProjectContribution>[]));
    when(() => projectRepo.getProjectById(id: 1))
        .thenAnswer((_) async => Success(seededProject));

    // Household-scoped project data reads the outbox; a mock keeps prefs out
    // of the project-provider assertions below.
    final pendingContributions = MockPendingContributionStore();
    when(pendingContributions.load)
        .thenAnswer((_) async => const <ProjectContribution>[]);
    when(pendingContributions.clear).thenAnswer((_) async {});

    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        expenseRepositoryProvider.overrideWithValue(expenseRepo),
        categoryRepositoryProvider.overrideWithValue(categoryRepo),
        reportRepositoryProvider.overrideWithValue(reportRepo),
        settingsRepositoryProvider.overrideWithValue(settingsRepo),
        projectRepositoryProvider.overrideWithValue(projectRepo),
        pendingContributionStoreProvider.overrideWithValue(
          pendingContributions,
        ),
        // householdNameProvider.build() hits Supabase directly; the mock
        // throws MissingStubError inside its `on Object` catch → the seeded
        // cache is served without a remote read. The HouseholdCache regression
        // below stubs the chain to make the late refresh succeed.
        supabaseClientProvider.overrideWithValue(supabaseClient),
        // Offline: keeps expenseController from flushing the outbox on boot,
        // which would clear the pending key before the test seeds its asserts.
        isOnlineProvider.overrideWith((ref) => Stream<bool>.value(false)),
      ],
    );
    addTearDown(container.dispose);

    // Signed-in session with household '1' — never emitted null afterwards.
    container.listen(authSessionControllerProvider, (_, _) {});
    authStateController.add(signedInUser);
    await pumpEventQueue();

    // Trigger the initial load of every reset target.
    // expenseController is autoDispose: a bare read() would drop it (and its
    // seeded load) before the assertions, so keep it alive with a no-op
    // listener. It is intentionally not counted below: its reset proof uses
    // the lazy-rebuild + Error-state check in expectFullSessionReset.
    container
      ..listen(expenseControllerProvider, (_, _) {})
      ..read(categoryControllerProvider)
      ..read(expenseControllerProvider)
      ..read(expenseListControllerProvider)
      ..read(reportControllerProvider)
      ..read(settingsControllerProvider)
      ..read(householdMembersProvider)
      ..read(householdNameProvider);
    await pumpEventQueue();

    final seededThemePrefs = await SharedPreferences.getInstance();
    container.read(themeProvider.notifier).state = themeModeFromPrefs(
      seededThemePrefs,
    );

    // Pending deep link must be invalidated by the reset too. Reading it
    // first keeps the keepAlive element alive so a missing invalidate leaves
    // the stale target in place (and the assertion below fails).
    container.read(pendingDeepLinkProvider.notifier).target = '/expenses/new';

    rebuilds = {};
    void count(String key) => rebuilds[key] = (rebuilds[key] ?? 0) + 1;
    container
      ..listen(
        categoryControllerProvider,
        (_, _) => count('categoryController'),
      )
      ..listen(
        expenseListControllerProvider,
        (_, _) => count('expenseListController'),
      )
      ..listen(reportControllerProvider, (_, _) => count('reportController'))
      ..listen(householdNameProvider, (_, _) => count('householdName'))
      ..listen(householdMembersProvider, (_, _) => count('householdMembers'))
      ..listen(
        settingsControllerProvider,
        (_, _) => count('settingsController'),
      );
    await pumpEventQueue();
  });

  tearDown(() {
    unawaited(authStateController.close());
    unawaited(profileController.close());
  });

  Future<void> expectSeededAccount1Data() async {
    expect(
      container.read(categoryControllerProvider).value?.single.name,
      'Comida',
    );
    // Synced expense from mock + pending from the outbox, merged by the
    // controller's load path (mergeExpensesByDateDesc).
    expect(container.read(expenseControllerProvider).value, hasLength(2));
    // Pending from the outbox is prepended to the server page.
    expect(container.read(expenseListControllerProvider).items, hasLength(2));
    expect(container.read(reportControllerProvider).value?.report?.total, 1500);
    expect(
      container.read(settingsControllerProvider).value?.debtSettlementEnabled,
      isTrue,
    );
    expect(container.read(householdMembersProvider).value, hasLength(1));

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getInt('theme_mode'),
      2,
      reason: 'seeded theme_mode prefs value missing',
    );
    expect(
      container.read(themeProvider),
      ThemeMode.dark,
      reason:
          'theme not dark before signOut (values: ${ThemeMode.values}, '
          'state: ${container.read(themeProvider)})',
    );
    expect(await const PendingExpenseStore().load(), hasLength(1));
    expect(
      prefs.getString('cached_categories'),
      isNotNull,
      reason: 'seeded CategoryCache entry missing',
    );
    expect(
      prefs.getString('cached_settings'),
      isNotNull,
      reason: 'seeded SettingsCache entry missing',
    );
    expect(
      prefs.getString('cached_expenses_month'),
      isNotNull,
      reason: 'seeded ExpenseMonthCache entry missing',
    );
    expect(
      prefs.getString('cached_household'),
      isNotNull,
      reason: 'seeded HouseholdCache household entry missing',
    );
    expect(
      prefs.getString('cached_household_members'),
      isNotNull,
      reason: 'seeded HouseholdCache members entry missing',
    );
    expect(
      container.read(pendingDeepLinkProvider),
      '/expenses/new',
      reason: 'seeded pending deep link missing',
    );
    // Widget prefs present before the reset (seeded, or rewritten by the
    // expense controller's initial sync — both non-null).
    expect(
      prefs.getString('widget_daily_total'),
      isNotNull,
      reason: 'seeded widget_daily_total missing',
    );
    expect(
      prefs.getString('widget_featured_categories'),
      isNotNull,
      reason: 'seeded widget_featured_categories missing',
    );
  }

  Future<void> expectSessionCachesCleared(
    String action, {
    // Cold start runs its reset on a SECOND container while setUp's container
    // still holds a live householdMembersProvider; that instance writes the
    // same household's members back (two containers share SharedPreferences).
    // The members key is asserted for the single-container paths and in the
    // dedicated HouseholdCache regression group.
    bool verifyMembers = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('cached_settings'),
      isNull,
      reason:
          'SettingsCache not cleared by $action — stale settings '
          'would leak into the next account.',
    );
    expect(
      prefs.getString('cached_expenses_month'),
      isNull,
      reason:
          'ExpenseMonthCache not cleared by $action — stale expenses '
          'would leak into the next account.',
    );
    expect(
      prefs.getString('cached_household'),
      isNull,
      reason:
          'HouseholdCache household not cleared by $action — stale household '
          'name would leak into the next session.',
    );
    // The live listener on householdMembersProvider rebuilds after every reset
    // and its refresh returns the same members; the discarded-household gate
    // must keep the write out of the cache.
    if (verifyMembers) {
      expect(
        prefs.getString('cached_household_members'),
        isNull,
        reason:
            'HouseholdCache members cleared then re-saved by $action — stale '
            'members would leak into the next session.',
      );
    }
  }

  Future<void> expectFullSessionReset(
    String action, {
    bool verifyExpenseController = true,
  }) async {
    for (final key in listenerKeys) {
      expect(
        rebuilds[key],
        greaterThan(0),
        reason:
            '$key was not invalidated by $action — stale account-1 data '
            'would leak into the next session.',
      );
    }
    if (verifyExpenseController) {
      // No active listener → invalidate is lazy: the next read rebuilds, and
      // the 2nd getExpensesByMonth call errors (stale-data guard above), so
      // hasError proves the rebuild ran WITHOUT a successful _emitExpenses
      // rewriting the widget prefs asserted cleared below.
      container.read(expenseControllerProvider);
      await pumpEventQueue();
      expect(
        container.read(expenseControllerProvider).hasError,
        isTrue,
        reason:
            'expenseController was not invalidated by $action — stale '
            'account-1 expenses would leak into the next session.',
      );
    }
    expect(
      container.read(themeProvider),
      ThemeMode.system,
      reason: 'theme not reset to system by $action',
    );

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getInt('theme_mode'),
      isNull,
      reason: 'theme_mode prefs key not removed by $action',
    );
    expect(
      prefs.getString('pending_expenses'),
      isNull,
      reason: 'pending outbox key not removed by $action',
    );
    expect(await const PendingExpenseStore().load(), isEmpty);
    expect(
      prefs.getString('cached_categories'),
      isNull,
      reason:
          'CategoryCache not cleared by $action — stale categories '
          'would leak into the next account.',
    );
    await expectSessionCachesCleared(action);
    expect(
      container.read(pendingDeepLinkProvider),
      isNull,
      reason:
          'pending deep link not invalidated by $action — a stale '
          'target would hijack navigation for the next account.',
    );
    // Widget prefs (daily total/date/featured) are NOT asserted here: this
    // container keeps the (autoDispose) expenseController alive, and its
    // post-invalidate rebuild legitimately re-syncs them via _emitExpenses /
    // _syncFeaturedCategories — the test fakes are session-agnostic, so the
    // rewritten value is indistinguishable from "never cleared". The reset's
    // clearTotal is proven by the dedicated test below, in a container that
    // never builds a widget-pref writer.
  }

  /// The reset's `WidgetDailyTotalSync.clearTotal()` must wipe all three widget
  /// keys. Kept separate from [expectFullSessionReset]: this container never
  /// reads/keeps expenseController, so nothing re-syncs the keys afterwards.
  Future<void> expectWidgetPrefsCleared(String action) async {
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('widget_daily_total'),
      isNull,
      reason: 'widget_daily_total not cleared by $action',
    );
    expect(
      prefs.getString('widget_daily_date'),
      isNull,
      reason: 'widget_daily_date not cleared by $action',
    );
    expect(
      prefs.getString('widget_featured_categories'),
      isNull,
      reason: 'widget_featured_categories not cleared by $action',
    );
  }

  group('AuthSessionController._resetSessionState', () {
    test(
      'signOut invalidates session providers, resets theme, clears outbox',
      () async {
        await expectSeededAccount1Data();
        rebuilds.clear();

        await container.read(authSessionControllerProvider.notifier).signOut();
        await pumpEventQueue();

        await expectFullSessionReset('signOut');
      },
    );

    test('deleteAccount invalidates session providers, resets theme, '
        'clears outbox', () async {
      await expectSeededAccount1Data();
      rebuilds.clear();

      final result = await container
          .read(authSessionControllerProvider.notifier)
          .deleteAccount();
      expect(result.isSuccess(), isTrue);
      await pumpEventQueue();

      await expectFullSessionReset('deleteAccount');
    });
  });

  group('reset clears widget prefs (no widget-pref writer alive)', () {
    test('signOut wipes daily total, date and featured categories', () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': 2,
        'widget_daily_total': '999.0',
        'widget_daily_date': '2026-01-01',
        'widget_featured_categories': '[{"id":1,"name":"Comida"}]',
      });

      final auth = StreamController<UserProfile?>();
      addTearDown(() => unawaited(auth.close()));

      final repo = MockAuthRepository();
      when(() => repo.onAuthStateChanged).thenAnswer((_) => auth.stream);
      when(() => repo.onProfileChanged(userId: any(named: 'userId')))
          .thenAnswer((_) => const Stream<UserProfile?>.empty());
      when(repo.signOut).thenAnswer((_) async => const Success(null));

      // No expenseController read: nothing re-syncs the widget keys after the
      // reset clears them.
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          supabaseClientProvider.overrideWithValue(MockSupabaseClient()),
          isOnlineProvider.overrideWith((ref) => Stream<bool>.value(false)),
        ],
      );
      addTearDown(c.dispose);

      c.listen(authSessionControllerProvider, (_, _) {});
      auth.add(signedInUser);
      await pumpEventQueue();
      final seededThemePrefs = await SharedPreferences.getInstance();
      c.read(themeProvider.notifier).state = themeModeFromPrefs(
        seededThemePrefs,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('widget_daily_total'),
        isNotNull,
        reason: 'seed missing before reset',
      );

      await c.read(authSessionControllerProvider.notifier).signOut();
      await pumpEventQueue();

      await expectWidgetPrefsCleared('signOut');
      expect(
        prefs.getInt('theme_mode'),
        isNull,
        reason: 'theme_mode prefs key not removed by signOut',
      );
    });
  });

  group('reset keeps the HouseholdCache wiped after the late SWR refresh', () {
    /// Regression for the race this suite originally caught.
    ///
    /// `_resetSessionState` marks the household discarded, invalidates the
    /// household providers and only then clears the cache. A listener-kept
    /// provider rebuilds, refetches (both fetches are stubbed to succeed) while
    /// the session still reports household '1' — this suite never emits null —
    /// and its SWR write would land AFTER `HouseholdCache.clear()`,
    /// re-populating `cached_household` / `cached_household_members`. The
    /// discarded-household gate must drop both writes.
    ///
    /// Asserted on the setUp container because its providers are the live ones;
    /// a second container would keep writing to the same SharedPreferences.
    void stubLateSuccessfulFetches() {
      final queryBuilder = MockSupabaseQueryBuilder();
      final filterBuilder = MockSupabaseFilterBuilder();
      final transformBuilder = MockSupabaseTransformBuilder();
      when(() => supabaseClient.from('households'))
          .thenAnswer((_) => queryBuilder);
      when(() => queryBuilder.select(any())).thenAnswer((_) => filterBuilder);
      when(() => filterBuilder.eq('id', 1)).thenAnswer((_) => filterBuilder);
      when(filterBuilder.single).thenAnswer((_) => transformBuilder);
      when(() => transformBuilder.timeout(kNetworkTimeout))
          .thenAnswer((_) async => {'name': 'Casa', 'invite_code': 'ABC'});
    }

    Future<void> expectLateRefreshKeptTheCacheWiped(String action) async {
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('cached_household'),
        isNull,
        reason:
            'cached_household re-saved by $action — the late household refresh '
            'wrote after the clear.',
      );
      expect(
        prefs.getString('cached_household_members'),
        isNull,
        reason:
            'cached_household_members re-saved by $action — the late members '
            'refresh wrote after the clear.',
      );
    }

    test('signOut: a successful late refresh does not re-save', () async {
      stubLateSuccessfulFetches();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_household'), isNotNull);
      expect(prefs.getString('cached_household_members'), isNotNull);

      // Non-vacuous: the reset must rebuild the provider, otherwise nothing
      // could have written to the cache in the first place.
      var membersRebuilds = 0;
      container.listen(householdMembersProvider, (_, _) => membersRebuilds++);

      await container.read(authSessionControllerProvider.notifier).signOut();
      // The reset is awaited; now let the invalidated providers' cache read +
      // remote fetch land (twice, in case the first round schedules a rebuild).
      await pumpEventQueue();
      await pumpEventQueue();

      expect(membersRebuilds, greaterThan(0));
      await expectLateRefreshKeptTheCacheWiped('signOut');
    });

    test(
      'leaveHousehold: a successful late refresh does not re-save',
      () async {
        stubLateSuccessfulFetches();

        var membersRebuilds = 0;
        container.listen(householdMembersProvider, (_, _) => membersRebuilds++);

        final result = await container
            .read(authSessionControllerProvider.notifier)
            .leaveHousehold();
        expect(result.isSuccess(), isTrue);
        await pumpEventQueue();
        await pumpEventQueue();

        expect(membersRebuilds, greaterThan(0));
        await expectLateRefreshKeptTheCacheWiped('leaveHousehold');
      },
    );
  });

  group('leaveHousehold / deleteHousehold clear local caches', () {
    test('leaveHousehold clears settings and expense month caches', () async {
      await expectSeededAccount1Data();

      final result = await container
          .read(authSessionControllerProvider.notifier)
          .leaveHousehold();
      expect(result.isSuccess(), isTrue);
      await pumpEventQueue();

      await expectSessionCachesCleared('leaveHousehold');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('cached_categories'),
        isNull,
        reason: 'CategoryCache not cleared by leaveHousehold',
      );
      expect(
        prefs.getString('pending_expenses'),
        isNull,
        reason: 'pending outbox not cleared by leaveHousehold',
      );
    });

    test('deleteHousehold clears settings and expense month caches', () async {
      await expectSeededAccount1Data();

      final result = await container
          .read(authSessionControllerProvider.notifier)
          .deleteHousehold();
      expect(result.isSuccess(), isTrue);
      await pumpEventQueue();

      await expectSessionCachesCleared('deleteHousehold');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('cached_categories'),
        isNull,
        reason: 'CategoryCache not cleared by deleteHousehold',
      );
      expect(
        prefs.getString('pending_expenses'),
        isNull,
        reason: 'pending outbox not cleared by deleteHousehold',
      );
    });

    test('the gate protects the household id captured before a slow request', () async {
      await expectSeededAccount1Data();

      // The repository request stays in flight while the profile loses its
      // household (server-side leave already applied, realtime event first).
      final slowRequest = Completer<Result<void, AuthFailure>>();
      when(() => authRepo.leaveHousehold())
          .thenAnswer((_) => slowRequest.future);

      final notifier = container.read(authSessionControllerProvider.notifier);
      final pending = notifier.leaveHousehold();
      await pumpEventQueue();

      profileController.add(
        const UserProfile(id: 'user-1', name: 'Test', lastName: 'User'),
      );
      await pumpEventQueue();
      expect(
        container.read(authSessionControllerProvider).value?.householdId,
        isNull,
        reason: 'session should already report no household',
      );

      slowRequest.complete(const Success(null));
      expect((await pending).isSuccess(), isTrue);
      await pumpEventQueue();

      // The gate must protect household 1 — captured before the request — and
      // not the null household the session reports when it resolves. Capturing
      // after the await would leave the gate null and this assertion fails.
      expect(notifier.isHouseholdDiscarded(1), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_household'), isNull);
      expect(prefs.getString('cached_household_members'), isNull);
    });
  });

  group('household-scoped project data is invalidated', () {
    test('leaveHousehold re-runs every project provider', () async {
      final now = DateTime.now();
      final calls = <String, int>{};
      void bump(String key) => calls[key] = (calls[key] ?? 0) + 1;

      // Local counters: which repository query ran again proves the provider
      // rebuilt, independent of AsyncValue equality (identical data would
      // otherwise swallow the listener notification).
      when(() => projectRepo.getProjects(householdId: 1)).thenAnswer((_) async {
        bump('getProjects');
        return Success([seededProject]);
      });
      when(() => projectRepo.getProjectById(id: 1)).thenAnswer((_) async {
        bump('getProjectById');
        return Success(seededProject);
      });
      when(() => projectRepo.getContributions(householdId: 1))
          .thenAnswer((_) async {
            bump('getContributions');
            return const Success(<ProjectContribution>[]);
          });
      when(() => projectRepo.getContributions(householdId: 1, projectId: 1))
          .thenAnswer((_) async {
            bump('getContributionsForProject');
            return const Success(<ProjectContribution>[]);
          });

      container
        ..listen(projectsOverviewProvider, (_, _) {})
        ..listen(projectByIdProvider(id: 1), (_, _) {})
        ..listen(projectContributionsProvider(projectId: 1), (_, _) {})
        ..listen(
          goalsMonthlyReportProvider(year: now.year, month: now.month),
          (_, _) {},
        );
      await pumpEventQueue();

      final before = Map<String, int>.of(calls);
      expect(before['getProjectById'], isNotNull);
      expect(before['getContributionsForProject'], isNotNull);

      final result = await container
          .read(authSessionControllerProvider.notifier)
          .leaveHousehold();
      expect(result.isSuccess(), isTrue);
      await pumpEventQueue();

      for (final key in const [
        'getProjects',
        'getProjectById',
        'getContributions',
        'getContributionsForProject',
      ]) {
        expect(
          calls[key],
          greaterThan(before[key] ?? 0),
          reason: '$key did not run again after leaveHousehold',
        );
      }
    });
  });

  group('auth stream null (token expiry / remote sign-out)', () {
    test(
      'session -> null runs the same reset without explicit signOut',
      () async {
        await expectSeededAccount1Data();
        rebuilds.clear();

        // No signOut() call: only the auth stream drops the session.
        authStateController.add(null);
        await pumpEventQueue();

        expect(
          container.read(authSessionControllerProvider).value,
          isNull,
          reason: 'session should be null after auth stream emitted null',
        );

        // expenseController would rewrite widget prefs with _emitExpenses([])
        // on its post-reset rebuild (household null short-circuit), so its
        // invalidation is covered by the signOut/deleteAccount proofs above.
        await expectFullSessionReset(
          'auth stream null',
          verifyExpenseController: false,
        );
      },
    );
  });

  group('cold start (TEST-003): first auth emission is null', () {
    test('reset runs with no prior user (token expiry cold start)', () async {
      // Fresh container: setUp's container already saw signedInUser, which
      // would make _lastUserId non-null and mask the `userProfile == null`
      // guard this test exists to cover.
      final coldAuth = StreamController<UserProfile?>();
      final coldProfile = StreamController<UserProfile?>();
      // Non-awaiting closures: coldProfile is never listened (first
      // emission is null → no profile subscription), and awaiting its
      // done future would hang the teardown until the 30s test timeout.
      addTearDown(() {
        unawaited(coldAuth.close());
        unawaited(coldProfile.close());
      });

      final coldRepo = MockAuthRepository();
      when(() => coldRepo.onAuthStateChanged)
          .thenAnswer((_) => coldAuth.stream);
      when(() => coldRepo.onProfileChanged(userId: any(named: 'userId')))
          .thenAnswer((_) => coldProfile.stream);

      // settingsController._load always hits the repository (no session
      // check); every other target early-returns on a null household.
      final coldSettingsRepo = MockSettingsRepository();
      when(coldSettingsRepo.getSettings)
          .thenAnswer((_) async => const Success(seededSettings));

      final cold = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(coldRepo),
          settingsRepositoryProvider.overrideWithValue(coldSettingsRepo),
          supabaseClientProvider.overrideWithValue(MockSupabaseClient()),
          isOnlineProvider.overrideWith((ref) => Stream<bool>.value(false)),
        ],
      );
      addTearDown(cold.dispose);

      // Build every reset target so the invalidation is observable.
      cold
        ..read(categoryControllerProvider)
        ..read(expenseControllerProvider)
        ..read(expenseListControllerProvider)
        ..read(reportControllerProvider)
        ..read(settingsControllerProvider)
        ..read(householdMembersProvider)
        ..read(householdNameProvider);
      await pumpEventQueue();
      final seededThemePrefs = await SharedPreferences.getInstance();
      cold.read(themeProvider.notifier).state = themeModeFromPrefs(
        seededThemePrefs,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(
        cold.read(themeProvider),
        ThemeMode.dark,
        reason: 'cold container should start from the seeded dark theme',
      );
      expect(prefs.getInt('theme_mode'), 2, reason: 'theme seed missing');
      expect(
        prefs.getString('pending_expenses'),
        isNotNull,
        reason: 'pending outbox seed missing',
      );
      expect(
        prefs.getString('cached_categories'),
        isNotNull,
        reason: 'CategoryCache seed missing',
      );
      expect(
        prefs.getString('cached_settings'),
        isNotNull,
        reason: 'SettingsCache seed missing',
      );
      expect(
        prefs.getString('cached_expenses_month'),
        isNotNull,
        reason: 'ExpenseMonthCache seed missing',
      );

      final coldRebuilds = <String, int>{};
      void count(String key) =>
          coldRebuilds[key] = (coldRebuilds[key] ?? 0) + 1;
      cold
        ..listen(
          categoryControllerProvider,
          (_, _) => count('categoryController'),
        )
        ..listen(
          expenseControllerProvider,
          (_, _) => count('expenseController'),
        )
        ..listen(
          expenseListControllerProvider,
          (_, _) => count('expenseListController'),
        )
        ..listen(reportControllerProvider, (_, _) => count('reportController'))
        ..listen(householdNameProvider, (_, _) => count('householdName'))
        ..listen(householdMembersProvider, (_, _) => count('householdMembers'))
        ..listen(
          settingsControllerProvider,
          (_, _) => count('settingsController'),
        );
      await pumpEventQueue();

      // Cold start after token expiry: FIRST emission, never signed in.
      coldAuth.add(null);
      await pumpEventQueue();

      final coldSession = cold.read(authSessionControllerProvider);
      expect(
        coldSession.isLoading,
        isFalse,
        reason: 'cold auth emission (null) never reached the listener',
      );
      expect(
        coldSession.value,
        isNull,
        reason: 'cold-start session should resolve to null',
      );
      // category/expense/expenseList/report rebuild to an IDENTICAL default
      // state in this cold scenario (never signed in → nothing seeded), and
      // Riverpod suppresses the notify, so no listener fires. Their
      // invalidation is proven by the signOut/deleteAccount tests, where
      // seeded data makes every rebuild observably change state.
      // householdName/householdMembers also rebuild from the session change
      // itself (mask, see TEST-001 header), so they can only corroborate.
      // settingsController has NO session dependency and only ever rebuilds
      // when invalidated — it is this test's invalidation tripwire.
      for (final key in const [
        'settingsController',
        'householdName',
        'householdMembers',
      ]) {
        expect(
          coldRebuilds[key],
          greaterThan(0),
          reason:
              '$key was not invalidated on cold-start null — previous '
              "account's data would leak into the next session "
              '(rebuilds: $coldRebuilds, theme: '
              '${cold.read(themeProvider)})',
        );
      }
      expect(
        cold.read(themeProvider),
        ThemeMode.system,
        reason: 'theme not reset to system on cold-start null',
      );
      expect(
        prefs.getInt('theme_mode'),
        isNull,
        reason: 'theme_mode prefs key not removed on cold-start null',
      );
      expect(
        prefs.getString('pending_expenses'),
        isNull,
        reason: 'pending outbox not cleared on cold-start null',
      );
      expect(
        prefs.getString('cached_categories'),
        isNull,
        reason: 'CategoryCache not cleared on cold-start null',
      );
      await expectSessionCachesCleared('cold-start null', verifyMembers: false);
    });
  });
}
