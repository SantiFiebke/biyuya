import 'package:biyuya/src/core/presentation/widgets/duplicate_warning_badge.dart';
import 'package:biyuya/src/core/presentation/widgets/pending_badge.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_list_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/views/income_list_view.dart';
import 'package:biyuya/src/navigation/presentation/widgets/movimientos_segmented.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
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
  _FakeIncomeListController(this._source);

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

class _RecordingIncomeController extends IncomeController {
  _RecordingIncomeController(this.source);

  /// Shared with the list fake so the post-delete refresh re-reads it.
  final List<Income> source;
  final List<int> deletedIds = [];

  @override
  AsyncValue<List<Income>> build() => AsyncData(List.of(source));

  @override
  Future<bool> deleteIncome({required int id}) async {
    deletedIds.add(id);
    source.removeWhere((income) => income.id == id);
    state = AsyncData(List.of(source));
    return true;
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

    testWidgets('displays category and month filter chips', (tester) async {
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
      expect(find.text('Mes'), findsOneWidget);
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

    testWidgets('month filter applies and marks the chip selected', (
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
      const monthNames = [
        'enero',
        'febrero',
        'marzo',
        'abril',
        'mayo',
        'junio',
        'julio',
        'agosto',
        'septiembre',
        'octubre',
        'noviembre',
        'diciembre',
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

      await tester.tap(find.text('Mes'));
      await tester.pumpAndSettle();

      expect(find.text('Filtrar por mes'), findsOneWidget);
      expect(find.text('Todos los meses'), findsOneWidget);

      await tester.tap(
        find.text('${monthNames[now.month - 1]} ${now.year}').last,
      );
      await tester.pumpAndSettle();

      final monthChip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, 'Mes'),
      );
      expect(monthChip.selected, isTrue);
      expect(find.text('Limpiar'), findsOneWidget);
      expect(find.text('Sueldo de este mes'), findsOneWidget);
    });

    testWidgets('delete from the tile menu asks for confirmation and removes', (
      tester,
    ) async {
      final source = List<Income>.of(_testIncomes);
      final fake = _RecordingIncomeController(source);
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(
            incomes: source,
            categories: _testCategories,
            controller: () => fake,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text('Eliminar'), findsOneWidget);

      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();

      expect(find.text('Eliminar ingreso'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Eliminar'));
      await tester.pumpAndSettle();

      expect(fake.deletedIds, [1]);
      expect(find.text('Sueldo julio'), findsNothing);
      expect(find.text('Freelance'), findsOneWidget);
    });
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

    testWidgets('shows "Reintentar sync" when a pending income exists', (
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
      expect(find.text('Reintentar sync'), findsOneWidget);
    });

    testWidgets('hides "Reintentar sync" when all incomes are synced', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeListView(),
          overrides: _overrides(incomes: [synced], categories: _testCategories),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reintentar sync'), findsNothing);
    });
  });
}
