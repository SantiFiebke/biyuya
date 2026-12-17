import 'dart:async';

import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/core/presentation/widgets/duplicate_warning_badge.dart';
import 'package:biyuya/src/core/presentation/widgets/pending_badge.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_list_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/views/income_list_view.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:biyuya/src/navigation/presentation/widgets/movimientos_segmented.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

final _testCategories = [
  Category(
    id: 1,
    name: 'Food',
    householdId: 1,
    createdAt: DateTime(2025),
    color: '#4CAF50',
    icon: '63046',
    kind: CategoryKind.expense,
  ),
  Category(
    id: 2,
    name: 'Sueldo',
    householdId: 1,
    createdAt: DateTime(2025),
    color: '#00BCD4',
    icon: '63046',
    kind: CategoryKind.income,
  ),
  Category(
    id: 3,
    name: 'Transporte',
    householdId: 1,
    createdAt: DateTime(2025),
    color: '#9E9E9E',
    icon: '63046',
    kind: CategoryKind.expense,
  ),
];

final List<Income> _testIncomes = [
  makeIncome(
    amount: 2000,
    date: DateTime(2025, 7, 10),
    description: 'Sueldo julio',
    categoryId: 2,
  ),
  makeIncome(
    id: 2,
    amount: 500,
    date: DateTime(2025, 7, 12),
    description: 'Freelance',
    categoryId: 2,
  ),
];

/// In-memory stand-in for the paginated controller: applies filters against
/// the source list the way the server would.
class _FakeIncomeListController extends IncomeListController {
  new(this._source);

  final List<Income> _source;
  int? _categoryId;
  DateTime? _startDate;
  DateTime? _endDate;

  List<Income> _filtered() => _source.where((income) {
    if (_categoryId != null && income.categoryId != _categoryId) {
      return false;
    }
    if (_startDate != null && income.date.isBefore(_startDate!)) {
      return false;
    }
    if (_endDate != null && income.date.isAfter(_endDate!)) {
      return false;
    }
    return true;
  }).toList();

  IncomeListState _emit() => IncomeListState(
    items: _filtered(),
    categoryId: _categoryId,
    startDate: _startDate,
    endDate: _endDate,
  );

  @override
  IncomeListState build() => _emit();

  @override
  Future<void> refresh() async {
    state = _emit();
  }

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> setFilters({
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
    bool clearCategory = false,
    bool clearDates = false,
    bool clearUser = false,
  }) async {
    if (clearCategory) {
      _categoryId = null;
    } else if (categoryId != null) {
      _categoryId = categoryId;
    }
    if (clearDates) {
      _startDate = null;
      _endDate = null;
    } else {
      _startDate = startDate ?? _startDate;
      _endDate = endDate ?? _endDate;
    }
    state = _emit();
  }

  @override
  Future<void> clearFilters() =>
      setFilters(clearCategory: true, clearDates: true, clearUser: true);
}

class _RealFlowIncomeRepository implements IncomeRepositoryBase {
  new(this.rows);

  final List<Income> rows;
  final List<int> deleteCalls = [];

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomes({
    required int householdId,
  }) async => Success(rows);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async => Success(rows);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async => Success(rows);

  @override
  Future<Result<Income, IncomeFailure>> createIncome({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<Income, IncomeFailure>> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<void, IncomeFailure>> deleteIncome({required int id}) async {
    deleteCalls.add(id);
    return const Success(null);
  }

  @override
  Future<Result<Income?, IncomeFailure>> getIncomeById({
    required int id,
  }) async => const Error(IncomeFailure('not implemented'));
}

class _InMemoryPendingIncomeStore extends PendingIncomeStore {
  final List<Income> items = [];

  @override
  Future<List<Income>> load() async => List.of(items);

  @override
  Future<void> save(List<Income> pending) async {
    items
      ..clear()
      ..addAll(pending);
  }

  @override
  Future<void> add(Income income) async => items.add(income);

  @override
  Future<void> remove(String clientId) async =>
      items.removeWhere((e) => e.clientId == clientId);

  @override
  Future<void> clear() async => items.clear();
}

class _RecordingIncomeController extends IncomeController {
  new(
    this.source, {
    this.onDeleted,
    List<int>? deletedIds,
    List<int>? undoneIds,
    Map<int, Income>? removed,
  }) : deletedIds = deletedIds ?? <int>[],
       undoneIds = undoneIds ?? <int>[],
       _removed = removed ?? <int, Income>{};

  /// Shared with the list fake so the post-delete refresh re-reads it.
  final List<Income> source;
  final Future<void> Function()? onDeleted;
  final List<int> deletedIds;
  final List<int> undoneIds;
  final Map<int, Income> _removed;

  @override
  AsyncValue<List<Income>> build() => AsyncData(List.of(source));

  @override
  Future<bool> deleteIncome({required int id}) async {
    deletedIds.add(id);
    final index = source.indexWhere((income) => income.id == id);
    if (index != -1) {
      _removed[id] = source.removeAt(index);
    }
    state = AsyncData(List.of(source));
    await onDeleted?.call();
    return true;
  }

  @override
  Future<void> undoDelete(int id) async {
    undoneIds.add(id);
    final restored = _removed.remove(id);
    if (restored != null) {
      source.add(restored);
      source.sort((a, b) => b.date.compareTo(a.date));
    }
    state = AsyncData(List.of(source));
    await onDeleted?.call();
  }
}

List<Override> _overrides({
  required List<Income> incomes,
  IncomeController Function()? controller,
  List<Category> categories = const [],
  FakeNavigator? navigator,
}) => [
  categoryControllerProvider.overrideWithValue(
    AsyncData<List<Category>>(categories),
  ),
  incomeListControllerProvider.overrideWith(
    () => _FakeIncomeListController(incomes),
  ),
  if (controller != null)
    incomeControllerProvider.overrideWith(controller)
  else
    incomeControllerProvider.overrideWithValue(
      AsyncData<List<Income>>(incomes),
    ),
  navigatorProvider.overrideWithValue(navigator ?? FakeNavigator()),
];

/// Income list renders [MovimientosSegmented], which needs a router page.
Widget _wrap({required Widget child, required List<Override> overrides}) =>
    wrapTestRouted(
      child: child,
      location: '/incomes',
      overrides: overrides,
      extraRoutes: [
        GoRoute(
          path: '/expenses',
          builder: (_, _) => const Scaffold(body: Text('GASTOS PAGE')),
        ),
      ],
    );

void main() {
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (methodCall) async => null,
        );
  });

  group('IncomeListView', () {
    testWidgets('shows app bar title', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: _testIncomes,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Ingresos'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the Movimientos segmented header and semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: _testIncomes,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MovimientosSegmented), findsOneWidget);
      expect(find.bySemanticsLabel('Pestaña Gastos'), findsOneWidget);
      expect(find.bySemanticsLabel('Pestaña Ingresos'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('displays category and date filter chips', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: _testIncomes,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FilterChip), findsNWidgets(2));
      expect(find.text('Categoría'), findsOneWidget);
      expect(find.text('Fecha'), findsOneWidget);
      // The month sheet is gone: filtering is a date range.
      expect(find.text('Mes'), findsNothing);
      // Income list has no member filter (household-wide view).
      expect(find.text('Usuario'), findsNothing);
      // Nor debt settlement (expenses-only feature).
      expect(find.text('Liquidar deudas'), findsNothing);
    });

    testWidgets('shows income items in list', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: _testIncomes,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sueldo julio'), findsOneWidget);
      expect(find.text('Freelance'), findsOneWidget);
    });

    testWidgets('never shows duplicate warning badge', (tester) async {
      // Two content-identical incomes: badge is expenses-only.
      final duplicated = [
        makeIncome(
          amount: 2000,
          date: DateTime(2025, 7, 10),
          description: 'Sueldo julio',
          categoryId: 2,
        ),
        makeIncome(
          id: 2,
          amount: 2000,
          date: DateTime(2025, 7, 10),
          description: 'Sueldo julio',
          categoryId: 2,
        ),
      ];
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: duplicated,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DuplicateWarningBadge), findsNothing);
    });

    testWidgets('shows empty state when there are no incomes', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(incomes: const [], categories: _testCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Todavía no hay ingresos'), findsOneWidget);
      expect(find.text('Registrar ingreso'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Registrar ingreso'),
        findsOneWidget,
      );
    });

    testWidgets('shows FAB for creating a new income', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: _testIncomes,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('tapping a tile pushes the income detail route', (
      tester,
    ) async {
      final nav = FakeNavigator();
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: _testIncomes,
            categories: _testCategories,
            navigator: nav,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sueldo julio'));
      await tester.pumpAndSettle();

      expect(nav.pushed, ['/incomes/1']);
    });

    testWidgets('category filter sheet lists only income categories', (
      tester,
    ) async {
      final incomes = [
        ..._testIncomes,
        makeIncome(
          id: 3,
          amount: 100,
          date: DateTime(2025, 7, 15),
          description: 'Bono raro',
        ),
      ];

      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(incomes: incomes, categories: _testCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bono raro'), findsOneWidget);

      await tester.tap(find.text('Categoría'));
      await tester.pumpAndSettle();

      expect(find.text('Filtrar por categoría'), findsOneWidget);
      expect(find.text('Todas las categorías'), findsOneWidget);
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Sueldo')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Food')),
        findsNothing,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Transporte')),
        findsNothing,
      );

      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Sueldo')),
      );
      await tester.pumpAndSettle();

      // Fake applies the server-side filter: only income-category rows remain.
      expect(find.text('Sueldo julio'), findsOneWidget);
      expect(find.text('Freelance'), findsOneWidget);
      expect(find.text('Bono raro'), findsNothing);
      expect(find.text('Limpiar'), findsOneWidget);
    });

    testWidgets('date chip opens the date range picker, not the month sheet', (
      tester,
    ) async {
      final now = DateTime.now();
      final thisMonth = [
        makeIncome(
          amount: 2000,
          date: DateTime(now.year, now.month, 5),
          description: 'Sueldo de este mes',
          categoryId: 2,
        ),
      ];

      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: thisMonth,
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fecha'));
      await tester.pumpAndSettle();

      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      // The orphan month filter is gone.
      expect(find.text('Filtrar por mes'), findsNothing);
      expect(find.text('Todos los meses'), findsNothing);
    });

    testWidgets('delete from the tile menu removes directly with undo', (
      tester,
    ) async {
      final source = List<Income>.of(_testIncomes);
      final listFake = _FakeIncomeListController(source);
      final deletedIds = <int>[];
      final undoneIds = <int>[];
      final removed = <int, Income>{};
      IncomeController make() => _RecordingIncomeController(
        source,
        onDeleted: listFake.refresh,
        deletedIds: deletedIds,
        undoneIds: undoneIds,
        removed: removed,
      );
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_testCategories),
            ),
            incomeListControllerProvider.overrideWith(() => listFake),
            incomeControllerProvider.overrideWith(make),
            navigatorProvider.overrideWithValue(FakeNavigator()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text('Eliminar'), findsOneWidget);

      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();

      // No confirmation dialog: direct delete + undo snackbar.
      expect(find.text('Eliminar ingreso'), findsNothing);
      expect(deletedIds, [1]);
      expect(find.text('Ingreso eliminado'), findsOneWidget);
      expect(find.text('Deshacer'), findsOneWidget);
      expect(find.text('Sueldo julio'), findsNothing);
      expect(find.text('Freelance'), findsOneWidget);
    });

    testWidgets('Deshacer re-reads the provider and restores the income', (
      tester,
    ) async {
      final source = List<Income>.of(_testIncomes);
      final listFake = _FakeIncomeListController(source);
      final deletedIds = <int>[];
      final undoneIds = <int>[];
      final removed = <int, Income>{};
      IncomeController make() => _RecordingIncomeController(
        source,
        onDeleted: listFake.refresh,
        deletedIds: deletedIds,
        undoneIds: undoneIds,
        removed: removed,
      );
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_testCategories),
            ),
            incomeListControllerProvider.overrideWith(() => listFake),
            incomeControllerProvider.overrideWith(make),
            navigatorProvider.overrideWithValue(FakeNavigator()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(find.text('Sueldo julio'), findsNothing);

      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(undoneIds, [1]);
      // Regression TASK-016: the undo callback must re-read the provider; the
      // notifier captured before the snackbar is disposed and would throw
      // UnmountedRefException instead of restoring the row.
      expect(find.text('Sueldo julio'), findsOneWidget);
      expect(find.text('Freelance'), findsOneWidget);
    });
  });

  group('Real controllers swipe delete', () {
    testWidgets(
      'swipe hides the row in the same frame without Dismissible assert',
      (tester) async {
        final repo = _RealFlowIncomeRepository(List.of(_testIncomes));
        await tester.pumpWidget(
          _wrap(
            child: const IncomeListView(),
            overrides: [
              categoryControllerProvider.overrideWithValue(
                AsyncData<List<Category>>(_testCategories),
              ),
              incomeRepositoryProvider.overrideWithValue(repo),
              pendingIncomeStoreProvider.overrideWithValue(
                _InMemoryPendingIncomeStore(),
              ),
              authSessionControllerProvider.overrideWith(
                FakeAuthSessionController.new,
              ),
              isOnlineProvider.overrideWith((ref) => Stream<bool>.value(false)),
              navigatorProvider.overrideWithValue(FakeNavigator()),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sueldo julio'), findsOneWidget);

        // Regresión FIX-5: la vista solo hace `ref.read` del controller. Con
        // keepAlive la ventana de undo sobrevive sin listener explícito.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(IncomeListView)),
        );

        await tester.drag(
          find.byType(Dismissible).first,
          const Offset(-500, 0),
        );
        await tester.pumpAndSettle();

        expect(
          container.read(incomeControllerProvider.notifier).pendingDeleteIds,
          contains(1),
        );
        expect(
          container.read(incomeListControllerProvider).items.map((e) => e.id),
          isNot(contains(1)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Sueldo julio'), findsNothing);
        expect(find.text('Ingreso eliminado'), findsOneWidget);
        expect(find.text('Deshacer'), findsOneWidget);
        // Deferred: no repository delete until the undo window expires.
        expect(repo.deleteCalls, isEmpty);
      },
    );
  });

  group('IncomeListView pending sync UI', () {
    final synced = makeIncome(
      amount: 2000,
      date: DateTime(2025, 7, 10),
      description: 'Synced',
      categoryId: 2,
    );
    final pending = makeIncome(
      id: 2,
      amount: 500,
      date: DateTime(2025, 7, 12),
      description: 'Pending',
      categoryId: 2,
      clientId: 'client-2',
      syncStatus: IncomeSyncStatus.pending,
    );

    testWidgets('shows PendingBadge only for the non-synced income', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: [synced, pending],
            categories: _testCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PendingBadge), findsOneWidget);
      expect(find.text('pendiente'), findsOneWidget);
    });

    testWidgets('shows no PendingBadge when all incomes are synced', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(incomes: [synced], categories: _testCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PendingBadge), findsNothing);
      expect(find.text('pendiente'), findsNothing);
    });

    testWidgets(
      'shows "Reintentar sincronización" when a pending income exists',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            child: const IncomeListView(),
            overrides: _overrides(
              incomes: [synced, pending],
              categories: _testCategories,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reintentar sincronización'), findsOneWidget);
      },
    );

    testWidgets(
      'hides "Reintentar sincronización" when all incomes are synced',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            child: const IncomeListView(),
            overrides: _overrides(
              incomes: [synced],
              categories: _testCategories,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reintentar sincronización'), findsNothing);
      },
    );
  });
}
