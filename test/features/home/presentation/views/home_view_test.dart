import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/core/presentation/widgets/amount_text.dart';
import 'package:biyuya/src/core/presentation/widgets/duplicate_warning_badge.dart';
import 'package:biyuya/src/core/presentation/widgets/pending_badge.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/household_members_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/home/presentation/views/home_view.dart';
import 'package:biyuya/src/features/home/presentation/widgets/first_steps_checklist.dart';
import 'package:biyuya/src/features/home/presentation/widgets/month_projection_card.dart';
import 'package:biyuya/src/features/projects/provider/projects_overview_provider.dart';
import 'package:biyuya/src/features/settings/domain/entities/user_settings.dart';
import 'package:biyuya/src/features/settings/presentation/controllers/settings_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

class FakeHouseholdName extends HouseholdName {
  HouseholdData? data;

  @override
  Future<HouseholdData?> build() async => data;
}

const _singleMember = UserProfile(
  id: 'test-user-id',
  name: 'Test',
  lastName: 'User',
  householdId: '1',
);

const List<UserProfile> _twoMembers = [
  _singleMember,
  UserProfile(
    id: 'other-user-id',
    name: 'Other',
    lastName: 'User',
    householdId: '1',
  ),
];

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

List<Override> _baseOverrides({
  HouseholdData? householdData = const HouseholdData(name: 'Mi Hogar'),
  List<Expense> expenses = const [],
  AsyncValue<List<Expense>>? expensesState,
  _RecordingExpenseController? expenseController,
  List<Category> categories = const [],
  UserSettings settings = const UserSettings(),
  List<UserProfile> members = const [_singleMember],
}) {
  final fakeNotifier = FakeHouseholdName()..data = householdData;
  // overrideWith + fake notifier: overrideWithValue blocks `.notifier`, which
  // the swipe-to-delete flow needs to call `deleteExpense`.
  final controller =
      expenseController ??
      _RecordingExpenseController(
        expensesState ?? AsyncData<List<Expense>>(expenses),
      );
  return [
    authSessionControllerProvider.overrideWith(FakeAuthSessionController.new),
    expenseControllerProvider.overrideWith(() => controller),
    categoryControllerProvider.overrideWithValue(
      AsyncData<List<Category>>(categories),
    ),
    householdNameProvider.overrideWith(() => fakeNotifier),
    // keepAlive + hits authRepository (Supabase) otherwise.
    householdMembersProvider.overrideWithValue(
      AsyncData<List<UserProfile>>(members),
    ),
    // Bypasses SettingsController.build() _load (hits Supabase otherwise).
    settingsControllerProvider.overrideWithValue(AsyncData(settings)),
    // HomeGoalsCard watches it: without an override it hits Supabase/prefs.
    projectsOverviewProvider.overrideWithValue(
      const AsyncData<List<ProjectOverview>>([]),
    ),
  ];
}

Future<void> _pumpHome(
  WidgetTester tester, {
  List<Override>? overrides,
  Size size = const Size(1080, 2400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    wrapTest(child: const HomeView(), overrides: overrides ?? _baseOverrides()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('HomeView', () {
    testWidgets('renders app bar title', (tester) async {
      await _pumpHome(tester);

      expect(find.text('Biyuya - Cuentas claras'), findsOneWidget);
    });

    testWidgets('balance card shows "Gastado este mes" with expenses only', (
      tester,
    ) async {
      final now = DateTime.now();
      final expenses = [makeExpense(amount: 100, date: now)];
      final categories = [
        makeCategory(name: 'Food', kind: CategoryKind.expense),
      ];

      await _pumpHome(
        tester,
        overrides: _baseOverrides(expenses: expenses, categories: categories),
      );

      expect(find.text('Gastado este mes'), findsOneWidget);

      final balanceCard = find.byType(Card).first;
      expect(
        find.descendant(
          of: balanceCard,
          matching: find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == 100,
          ),
        ),
        findsOneWidget,
      );

      // Income / net moved to Reportes: the home card must not show them.
      expect(
        find.descendant(of: balanceCard, matching: find.text('Ingresos')),
        findsNothing,
      );
      expect(
        find.descendant(of: balanceCard, matching: find.text('Neto')),
        findsNothing,
      );
      expect(find.text('Neto'), findsNothing);
    });

    testWidgets('balance card shows 0 when there are no expenses', (
      tester,
    ) async {
      await _pumpHome(tester);

      expect(find.text('Gastado este mes'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Card).first,
          matching: find.byWidgetPredicate(
            (widget) => widget is AmountText && widget.amount == 0,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('month projection follows the spend run-rate, never negative', (
      tester,
    ) async {
      final now = DateTime.now();
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final expenses = [makeExpense(amount: 500, date: now)];

      await _pumpHome(
        tester,
        overrides: _baseOverrides(
          expenses: expenses,
          settings: const UserSettings(monthProjectionEnabled: true),
        ),
      );

      final projection = tester.widget<AmountText>(
        find.descendant(
          of: find.byType(MonthProjectionCard),
          matching: find.byType(AmountText),
        ),
      );
      expect(projection.amount, closeTo(500 / now.day * daysInMonth, 0.001));
      expect(projection.amount, greaterThan(0));
      expect(projection.showSign, isFalse);
    });

    testWidgets('renders month projection card when enabled', (tester) async {
      await _pumpHome(
        tester,
        overrides: _baseOverrides(
          settings: const UserSettings(monthProjectionEnabled: true),
        ),
      );

      expect(find.text('Proyección fin de mes'), findsOneWidget);
    });

    testWidgets('hides month projection card when disabled', (tester) async {
      await _pumpHome(tester);

      expect(find.text('Proyección fin de mes'), findsNothing);
      expect(find.byType(MonthProjectionCard), findsNothing);
    });

    testWidgets('renders quick actions', (tester) async {
      await _pumpHome(tester);

      expect(find.text('Nuevo gasto'), findsOneWidget);
      expect(find.text('Reportes'), findsOneWidget);
      expect(find.text('Categorías'), findsOneWidget);
    });

    testWidgets('shows recent movements when there are expenses', (
      tester,
    ) async {
      final expenses = [
        makeExpense(description: 'Groceries'),
        makeExpense(id: 2, description: 'Bus ticket'),
      ];

      await _pumpHome(tester, overrides: _baseOverrides(expenses: expenses));

      expect(find.text('Últimos movimientos'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Bus ticket'), findsOneWidget);
    });

    testWidgets('shows empty state when there are no expenses', (tester) async {
      await _pumpHome(tester);

      expect(find.text('Todavía no hay gastos'), findsOneWidget);
    });

    testWidgets('shows skeleton instead of empty state while loading', (
      tester,
    ) async {
      await _pumpHome(
        tester,
        overrides: _baseOverrides(
          settings: const UserSettings(firstStepsDismissed: true),
          expensesState: const AsyncLoading<List<Expense>>(),
        ),
      );

      expect(
        find.text('Todavía no hay gastos', skipOffstage: false),
        findsNothing,
      );
      // Skeleton renders 4 placeholder ListTiles with CircleAvatar leads.
      expect(find.byType(ListTile, skipOffstage: false), findsNWidgets(4));
      expect(find.byType(CircleAvatar, skipOffstage: false), findsNWidgets(4));
    });

    testWidgets('shows pending badge only for non-synced recent expense', (
      tester,
    ) async {
      final expenses = [
        makeExpense(description: 'Synced'),
        makeExpense(
          id: 2,
          description: 'Pending',
          syncStatus: ExpenseSyncStatus.pending,
        ),
      ];

      await _pumpHome(tester, overrides: _baseOverrides(expenses: expenses));

      expect(find.text('pendiente'), findsOneWidget);
    });

    testWidgets('shows no pending badge when all recent expenses are synced', (
      tester,
    ) async {
      final expenses = [
        makeExpense(description: 'Synced'),
        makeExpense(id: 2, description: 'Also synced'),
      ];

      await _pumpHome(tester, overrides: _baseOverrides(expenses: expenses));

      expect(find.text('pendiente'), findsNothing);
    });

    testWidgets('shows duplicate badge for duplicate recent items only', (
      tester,
    ) async {
      // Same amount/day/category/description → ids 1 & 2 duplicate; 3 unique.
      final expenses = [
        makeExpense(description: 'Groceries'),
        makeExpense(id: 2, description: 'Groceries'),
        makeExpense(id: 3, description: 'Bus ticket'),
      ];

      await _pumpHome(tester, overrides: _baseOverrides(expenses: expenses));

      expect(find.byType(DuplicateWarningBadge), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Groceries'),
          matching: find.byType(DuplicateWarningBadge),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Bus ticket'),
          matching: find.byType(DuplicateWarningBadge),
        ),
        findsNothing,
      );
    });
  });

  group('HomeView small-screen layout regression', () {
    final worstCase = makeExpense(
      amount: 1234567.89,
      description: 'Compra muy larga en el supermercado con descripción extensa que debe truncarse',
      syncStatus: ExpenseSyncStatus.pending,
    );
    final duplicate = makeExpense(
      id: 2,
      amount: 1234567.89,
      description: 'Compra muy larga en el supermercado con descripción extensa que debe truncarse',
      syncStatus: ExpenseSyncStatus.pending,
    );
    final category = makeCategory(name: 'Supermercado y almacén');

    for (final width in [320.0, 360.0, 411.0]) {
      testWidgets(
        'does not overflow at ${width.toInt()}px with badges in subtitle',
        (tester) async {
          await _pumpHome(
            tester,
            size: Size(width, 640),
            overrides: _baseOverrides(
              expenses: [worstCase, duplicate],
              categories: [category],
              // Checklist hidden: these assert expense-tile layout only.
              settings: const UserSettings(firstStepsDismissed: true),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(PendingBadge), findsWidgets);
          expect(find.byType(DuplicateWarningBadge), findsWidgets);
        },
      );
    }
  });

  group('HomeView long category subtitle regression', () {
    const longCategoryName =
        'Supermercado y almacén con un nombre extremadamente largo que no cabe';

    final category = makeCategory(name: longCategoryName);
    final date = DateTime(2025, 7, 10);
    final longExpense = makeExpense(
      amount: 1234567.89,
      description: 'Compra muy larga en el supermercado con descripción extensa que debe truncarse',
      date: date,
      syncStatus: ExpenseSyncStatus.pending,
    );
    final duplicate = makeExpense(
      id: 2,
      amount: 1234567.89,
      description: 'Compra muy larga en el supermercado con descripción extensa que debe truncarse',
      date: date,
      syncStatus: ExpenseSyncStatus.pending,
    );

    for (final width in [320.0, 360.0]) {
      testWidgets(
        'keeps long category on one line and date visible at ${width.toInt()}px',
        (tester) async {
          await _pumpHome(
            tester,
            size: Size(width, 640),
            overrides: _baseOverrides(
              expenses: [longExpense, duplicate],
              categories: [category],
              // Checklist hidden: these assert expense-tile layout only.
              settings: const UserSettings(firstStepsDismissed: true),
            ),
          );

          expect(tester.takeException(), isNull);

          final subtitle = '$longCategoryName · ${formatHumanDate(date)}';
          final subtitleTexts = tester.widgetList<Text>(find.text(subtitle));
          expect(subtitleTexts, isNotEmpty);
          for (final text in subtitleTexts) {
            expect(text.maxLines, 1);
            expect(text.overflow, TextOverflow.ellipsis);
          }

          expect(
            tester.getSize(find.byType(ListTile).first).height,
            lessThan(150),
          );
        },
      );
    }
  });

  group('HomeView first-steps checklist', () {
    testWidgets('visible when not dismissed and not all steps done', (
      tester,
    ) async {
      await _pumpHome(tester);

      expect(find.byType(FirstStepsChecklist), findsOneWidget);
      expect(find.text('Primeros pasos'), findsOneWidget);
      expect(find.text('Registrá tu primer gasto'), findsOneWidget);
      expect(find.text('Invitá a alguien a tu hogar'), findsOneWidget);
    });

    testWidgets('hidden when firstStepsDismissed is true', (tester) async {
      await _pumpHome(
        tester,
        overrides: _baseOverrides(
          settings: const UserSettings(firstStepsDismissed: true),
        ),
      );

      expect(find.byType(FirstStepsChecklist), findsNothing);
      expect(find.text('Primeros pasos'), findsNothing);
    });

    testWidgets('hidden when all steps are done', (tester) async {
      await _pumpHome(
        tester,
        overrides: _baseOverrides(
          expenses: [makeExpense(date: DateTime.now())],
          members: _twoMembers,
          settings: const UserSettings(monthProjectionEnabled: true),
        ),
      );

      expect(find.byType(FirstStepsChecklist), findsNothing);
      expect(find.text('Primeros pasos'), findsNothing);
    });

    testWidgets('hidden while expenses are loading', (tester) async {
      await _pumpHome(
        tester,
        overrides: _baseOverrides(
          expensesState: const AsyncLoading<List<Expense>>(),
        ),
      );

      expect(find.byType(FirstStepsChecklist), findsNothing);
      expect(find.text('Primeros pasos'), findsNothing);
    });
  });

  group('HomeView swipe-to-delete', () {
    List<Override> overridesWith(_RecordingExpenseController fake) =>
        _baseOverrides(
          expenseController: fake,
          // Checklist out of the way: these assert the expense tile + dialog.
          settings: const UserSettings(firstStepsDismissed: true),
        );

    testWidgets('swipe deletes directly with an undo snackbar', (tester) async {
      final fake = _RecordingExpenseController(
        AsyncData<List<Expense>>([makeExpense(description: 'Groceries')]),
      );
      await _pumpHome(tester, overrides: overridesWith(fake));

      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pumpAndSettle();

      expect(find.text('Eliminar gasto'), findsNothing);
      expect(fake.deletedIds, [1]);
      expect(find.text('Gasto eliminado'), findsOneWidget);
      expect(find.text('Deshacer'), findsOneWidget);
      expect(find.text('Groceries'), findsNothing);
    });

    testWidgets('tapping Deshacer restores the deleted expense', (
      tester,
    ) async {
      final fake = _RecordingExpenseController(
        AsyncData<List<Expense>>([makeExpense(description: 'Groceries')]),
      );
      await _pumpHome(tester, overrides: overridesWith(fake));

      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('Groceries'), findsNothing);

      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();

      expect(fake.undoneIds, [1]);
      expect(find.text('Groceries'), findsOneWidget);
    });
  });

  group('HomeView delete loading regression', () {
    testWidgets(
      'keeps the list visible (no skeleton) while a delete is in flight',
      (tester) async {
        // What ExpenseController.deleteExpense emits during the request:
        // AsyncLoading carrying the previous list (not a bare AsyncLoading).
        final fake = _RecordingExpenseController(
          // copyWithPrevious is annotated internal, but it is exactly how the
          // controller keeps the previous list during a delete.
          // ignore: invalid_use_of_internal_member
          const AsyncLoading<List<Expense>>().copyWithPrevious(
            AsyncData<List<Expense>>([makeExpense(description: 'Groceries')]),
          ),
        );
        await _pumpHome(
          tester,
          overrides: _baseOverrides(
            expenseController: fake,
            settings: const UserSettings(firstStepsDismissed: true),
          ),
        );

        expect(find.text('Groceries'), findsOneWidget);
        // Skeleton renders 4 placeholder ListTiles.
        expect(find.byType(ListTile), findsOneWidget);
        expect(find.text('Todavía no hay gastos'), findsNothing);

        // Request completes: the deleted expense leaves the list.
        fake.state = const AsyncData<List<Expense>>([]);
        await tester.pump();

        expect(find.text('Groceries'), findsNothing);
      },
    );
  });
}

class _RecordingExpenseController extends ExpenseController {
  new(this._initial);

  final AsyncValue<List<Expense>> _initial;
  final List<int> deletedIds = [];
  final List<int> undoneIds = [];
  final Map<int, Expense> _removed = {};

  @override
  AsyncValue<List<Expense>> build() => _initial;

  @override
  Future<bool> deleteExpense({required int id}) async {
    deletedIds.add(id);
    final current = state.value ?? const <Expense>[];
    final index = current.indexWhere((e) => e.id == id);
    if (index != -1) {
      _removed[id] = current[index];
    }
    state = AsyncData(current.where((e) => e.id != id).toList());
    return true;
  }

  @override
  void undoDelete(int id) {
    undoneIds.add(id);
    final restored = _removed.remove(id);
    if (restored != null) {
      state = AsyncData([...state.value ?? const <Expense>[], restored]);
    }
  }
}
