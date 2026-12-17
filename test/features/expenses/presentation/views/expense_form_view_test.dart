import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/presentation/views/expense_form_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

final _testExpense = Expense(
  id: 42,
  amount: 150.75,
  date: DateTime(2025, 6, 15),
  description: 'Groceries',
  householdId: 1,
  categoryId: 2,
  userUuid: 'user-1',
  createdAt: DateTime(2025, 6, 15),
);

final _testCategories = [
  Category(
    id: 1,
    name: 'Food',
    householdId: 1,
    createdAt: DateTime(2025),
    color: '#4CAF50',
    icon: '63046',
  ),
  Category(
    id: 2,
    name: 'Transport',
    householdId: 1,
    createdAt: DateTime(2025),
    color: '#2196F3',
    icon: '57681',
  ),
];

final List<Category> _mixedCategories = [
  ..._testCategories,
  Category(
    id: 3,
    name: 'Sueldo',
    householdId: 1,
    createdAt: DateTime(2025),
    color: '#00BCD4',
    icon: '63046',
    kind: CategoryKind.income,
  ),
];

List<Override> _baseOverrides() => [
  categoryControllerProvider.overrideWithValue(
    AsyncData<List<Category>>(_testCategories),
  ),
  expenseControllerProvider.overrideWithValue(
    const AsyncData<List<Expense>>([]),
  ),
];

/// Fake that auto-submit FAILS so form stays on screen for inspection.
class _FailingExpenseController extends ExpenseController {
  @override
  AsyncValue<List<Expense>> build() => const AsyncData([]);

  @override
  Future<bool> submitExpense({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? expenseId,
  }) async => false;
}

/// Fake that auto-submit SUCCEEDS and navigates away.
class _SuccessExpenseController extends ExpenseController {
  @override
  AsyncValue<List<Expense>> build() => const AsyncData([]);

  @override
  Future<bool> submitExpense({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? expenseId,
  }) async => true;
}

/// Fake that holds loading state until [release] is called.
class _LoadingExpenseController extends ExpenseController {
  final _hold = Completer<void>();

  @override
  AsyncValue<List<Expense>> build() => const AsyncData([]);

  @override
  Future<bool> submitExpense({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? expenseId,
  }) async {
    state = const AsyncLoading();
    await _hold.future;
    state = const AsyncData([]);
    return true;
  }

  void release() => _hold.complete();
}

/// Counts [createExpense] calls while inheriting the REAL [submitExpense]
/// in-flight guard. Holds loading until [release] so the CTA disable is
/// observable.
class _CountingExpenseController extends ExpenseController {
  int createCalls = 0;
  final _hold = Completer<void>();

  @override
  AsyncValue<List<Expense>> build() => const AsyncData([]);

  @override
  Future<bool> createExpense({
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    createCalls++;
    state = const AsyncLoading();
    await _hold.future;
    state = const AsyncData([]);
    return true;
  }

  void release() => _hold.complete();
}

// Shared controller instance so tests can call release.
late _LoadingExpenseController? _loadingCtrl;

/// Records which branch the REAL [submitExpense] takes (update vs create).
/// Returns false so the form stays mounted for assertions.
class _RoutingExpenseController extends ExpenseController {
  int createCalls = 0;
  final List<int> updatedIds = [];

  @override
  AsyncValue<List<Expense>> build() => const AsyncData([]);

  @override
  Future<bool> createExpense({
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    createCalls++;
    return false;
  }

  @override
  Future<bool> updateExpense({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    updatedIds.add(id);
    return false;
  }
}

/// GoRouter with a /test route that renders the passed-in [child],
/// and a /home route for navigation assertions.
GoRouter _makeTestRouter(Widget child) => GoRouter(
  initialLocation: '/test',
  routes: [
    GoRoute(path: '/test', builder: (_, _) => child),
    GoRoute(
      path: '/home',
      builder: (_, _) => const Scaffold(body: Text('Home')),
    ),
  ],
);

/// Wrapper with a failing fake: auto-submit runs but fails, form stays.
Widget wrapWithFailing(Widget child) {
  return ProviderScope(
    overrides: [
      categoryControllerProvider.overrideWithValue(
        AsyncData<List<Category>>(_testCategories),
      ),
      expenseControllerProvider.overrideWith(_FailingExpenseController.new),
    ],
    child: MaterialApp.router(routerConfig: _makeTestRouter(child)),
  );
}

/// Wrapper with a successful fake: auto-submit navigates to /home.
Widget wrapWithSuccess(Widget child) {
  return ProviderScope(
    overrides: [
      categoryControllerProvider.overrideWithValue(
        AsyncData<List<Category>>(_testCategories),
      ),
      expenseControllerProvider.overrideWith(_SuccessExpenseController.new),
    ],
    child: MaterialApp.router(routerConfig: _makeTestRouter(child)),
  );
}

/// Wrapper with a controllable loading fake for inspecting loading state.
Widget wrapWithLoading(Widget child) {
  _loadingCtrl = _LoadingExpenseController();
  return ProviderScope(
    overrides: [
      categoryControllerProvider.overrideWithValue(
        AsyncData<List<Category>>(_testCategories),
      ),
      expenseControllerProvider.overrideWith(() => _loadingCtrl!),
    ],
    child: MaterialApp.router(routerConfig: _makeTestRouter(child)),
  );
}

void main() {
  group('ExpenseFormView', () {
    testWidgets('renders create mode with correct title and button', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nuevo gasto'), findsOneWidget);
      expect(find.text('Guardar gasto'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
    });

    testWidgets('renders edit mode with correct title', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: ExpenseFormView(expense: _testExpense),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar gasto'), findsOneWidget);
      expect(find.text('Guardar gasto'), findsOneWidget);
    });

    testWidgets('pre-fills amount in edit mode', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: ExpenseFormView(expense: _testExpense),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      final amountField = tester.widget<TextFormField>(
        find.byType(TextFormField).first,
      );
      expect(amountField.controller?.text, '150,75');
    });

    testWidgets('formats amount input live while typing', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      final amountField = find.byType(TextFormField).first;
      TextEditingController controller() =>
          tester.widget<TextFormField>(amountField).controller!;

      await tester.enterText(amountField, '1500');
      await tester.pumpAndSettle();
      expect(controller().text, '1.500');

      await tester.enterText(amountField, '15000');
      await tester.pumpAndSettle();
      expect(controller().text, '15.000');

      await tester.enterText(amountField, '1234,56');
      await tester.pumpAndSettle();
      expect(controller().text, '1.234,56');
    });

    testWidgets('shows validation error for empty amount', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Guardar gasto'));
      await tester.tap(find.text('Guardar gasto'));
      await tester.pumpAndSettle();

      expect(find.text('Ingresá un monto'), findsOneWidget);
    });

    testWidgets('shows category dropdown', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
      expect(find.text('Categoría'), findsOneWidget);
    });

    testWidgets(
      'dropdown shows only expense categories, never income categories',
      (tester) async {
        await tester.pumpWidget(
          wrapTest(
            child: const ExpenseFormView(),
            overrides: [
              categoryControllerProvider.overrideWithValue(
                AsyncData<List<Category>>(_mixedCategories),
              ),
              expenseControllerProvider.overrideWithValue(
                const AsyncData<List<Expense>>([]),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();

        expect(find.text('Food'), findsOneWidget);
        expect(find.text('Transport'), findsOneWidget);
        // Income categories must never leak into the expense dropdown.
        expect(find.text('Sueldo'), findsNothing);
        expect(find.text('Crear nueva categoría'), findsOneWidget);
      },
    );

    testWidgets('shows date picker field', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fecha'), findsOneWidget);
      expect(find.byIcon(Icons.calendar_today), findsOneWidget);
    });

    testWidgets('shows amount field with dollar prefix', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Monto'), findsOneWidget);
      expect(find.byIcon(Icons.attach_money), findsOneWidget);
    });

    testWidgets('shows description field', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Descripción (opcional)'), findsOneWidget);
    });

    testWidgets('dropdown contains "Crear nueva categoría" option', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();

      expect(find.text('Crear nueva categoría'), findsOneWidget);
      expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
    });

    testWidgets('tapping "Crear nueva categoría" opens BottomSheet', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear nueva categoría'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva categoría'), findsOneWidget);
    });

    testWidgets('BottomSheet has name input and color picker', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear nueva categoría'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva categoría'), findsOneWidget);
      expect(find.text('Nombre'), findsOneWidget);
      expect(find.byType(GestureDetector), findsWidgets);
      expect(find.text('Crear'), findsOneWidget);
    });
  });

  group('ExpenseFormView - deep link', () {
    testWidgets('renders normally when no deep link params provided', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nuevo gasto'), findsOneWidget);
      expect(find.byIcon(Icons.home), findsNothing);
    });
  });

  group('ExpenseFormView validation', () {
    testWidgets('shows error for zero amount', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '0');
      await tester.ensureVisible(find.text('Guardar gasto'));
      await tester.tap(find.text('Guardar gasto'));
      await tester.pumpAndSettle();

      expect(find.text('El monto debe ser mayor a 0'), findsOneWidget);
    });

    testWidgets('accepts comma decimal amount', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '1234,56');
      await tester.ensureVisible(find.text('Guardar gasto'));
      await tester.tap(find.text('Guardar gasto'));
      await tester.pumpAndSettle();

      expect(find.text('Ingresá un monto'), findsNothing);
      expect(find.text('El monto debe ser mayor a 0'), findsNothing);
      expect(
        find.text('Ingresá un monto válido (máx. 2 decimales)'),
        findsNothing,
      );
    });

    testWidgets('description field maxLength is 200', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.descendant(
          of: find.widgetWithText(TextFormField, 'Descripción (opcional)'),
          matching: find.byType(TextField),
        ),
      );
      expect(field.maxLength, 200);
    });
  });

  group('ExpenseFormView - double submit guard', () {
    testWidgets(
      'double-tap Guardar creates once and disables CTA while submitting',
      (tester) async {
        final ctrl = _CountingExpenseController();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              categoryControllerProvider.overrideWithValue(
                AsyncData<List<Category>>(_testCategories),
              ),
              expenseControllerProvider.overrideWith(() => ctrl),
            ],
            child: MaterialApp.router(
              routerConfig: _makeTestRouter(const ExpenseFormView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Fill a valid form: amount + category.
        await tester.enterText(find.byType(TextFormField).first, '100');
        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Food'));
        await tester.pumpAndSettle();

        // Two taps back-to-back, no pump between: the widget still shows the
        // enabled CTA, so both taps reach the controller.
        await tester.ensureVisible(find.text('Guardar gasto'));
        await tester.tap(find.text('Guardar gasto'));
        await tester.tap(find.text('Guardar gasto'));
        await tester.pump();

        // Real submitExpense guard rejected the re-entry.
        expect(ctrl.createCalls, 1);

        // CTA disabled + spinner while AsyncLoading.
        final cta = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
        expect(cta.onPressed, isNull);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        ctrl.release();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('form stays enabled with controller in initial AsyncLoading', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const ExpenseFormView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_testCategories),
            ),
            expenseControllerProvider.overrideWithValue(
              const AsyncLoading<List<Expense>>(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).first).enabled,
        isTrue,
      );
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNotNull,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('ExpenseFormView - category prefill', () {
    DropdownButtonFormField<int> dropdown(WidgetTester tester) =>
        tester.widget<DropdownButtonFormField<int>>(
          find.byType(DropdownButtonFormField<int>),
        );

    testWidgets('prefills matching category from initialCategoryId', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const ExpenseFormView(initialCategoryId: 2),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      expect(dropdown(tester).initialValue, 2);
      expect(find.text('Transport'), findsOneWidget);
    });

    testWidgets('ignores unknown initialCategoryId without crashing', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const ExpenseFormView(initialCategoryId: 9999),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(dropdown(tester).initialValue, isNull);
      expect(find.text('Seleccionar categoría'), findsOneWidget);
    });

    testWidgets('starts empty without initialCategoryId or expense', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      expect(dropdown(tester).initialValue, isNull);
    });

    // Regression: `category_dropdown.dart:67` must resolve `value` against the
    // FILTERED list. Before the guard, an id outside the visible kinds became
    // `initialValue` and DropdownButtonFormField threw an assertion.
    testWidgets(
      'ignores initialCategoryId whose kind is filtered out of the dropdown',
      (tester) async {
        // id 3 is an income category; the expense dropdown lists only
        // expense categories.
        await tester.pumpWidget(
          wrapTest(
            child: const ExpenseFormView(initialCategoryId: 3),
            overrides: [
              categoryControllerProvider.overrideWithValue(
                AsyncData<List<Category>>(_mixedCategories),
              ),
              expenseControllerProvider.overrideWithValue(
                const AsyncData<List<Expense>>([]),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(dropdown(tester).initialValue, isNull);
        expect(find.text('Seleccionar categoría'), findsOneWidget);
      },
    );

    testWidgets('edit mode prefills category from expense', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: ExpenseFormView(expense: _testExpense),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      expect(dropdown(tester).initialValue, 2);
      expect(find.text('Transport'), findsOneWidget);
    });

    testWidgets('didUpdateWidget re-prefills when initialCategoryId changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const ExpenseFormView(initialCategoryId: 1),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      expect(dropdown(tester).initialValue, 1);
      expect(find.text('Food'), findsOneWidget);

      // Same tree, new config -> didUpdateWidget fires, selection resets.
      await tester.pumpWidget(
        wrapTest(
          child: const ExpenseFormView(initialCategoryId: 2),
          overrides: _baseOverrides(),
        ),
      );
      await tester.pumpAndSettle();

      expect(dropdown(tester).initialValue, 2);
      expect(find.text('Transport'), findsOneWidget);
      expect(find.text('Food'), findsNothing);
    });
  });

  group('ExpenseFormView - navigation', () {
    // Router harness: /form is pushed on top of /start, so a successful
    // submit must `context.pop()` back to /start. If the view regressed to
    // `context.go(home)` this router has no /home route and the test fails.
    testWidgets('successful submit pops back to the previous route', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/start',
        routes: [
          GoRoute(
            path: '/start',
            builder: (_, _) => const Scaffold(body: Text('Start')),
          ),
          GoRoute(path: '/form', builder: (_, _) => const ExpenseFormView()),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_testCategories),
            ),
            expenseControllerProvider.overrideWith(
              _SuccessExpenseController.new,
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Completes when the route pops — must not be awaited here.
      unawaited(router.push('/form'));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo gasto'), findsOneWidget);

      // Valid form: amount + category.
      await tester.enterText(find.byType(TextFormField).first, '100');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Guardar gasto'));
      await tester.tap(find.text('Guardar gasto'));
      await tester.pumpAndSettle();

      // Popped back to the previous route; the form is gone.
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Nuevo gasto'), findsNothing);
    });
  });

  // Regression: the edit entry point used to push the form without `extra`,
  // so a prefilled expense submitted as a CREATE. `submitExpense` must reach
  // `updateExpense` (with the expense id) in edit mode and `createExpense` in
  // create mode.
  group('ExpenseFormView - submit routing', () {
    testWidgets('saving a prefilled expense updates it instead of creating', (
      tester,
    ) async {
      final ctrl = _RoutingExpenseController();
      await tester.pumpWidget(
        wrapTest(
          child: ExpenseFormView(expense: _testExpense),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_testCategories),
            ),
            expenseControllerProvider.overrideWith(() => ctrl),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar gasto'), findsOneWidget);

      await tester.ensureVisible(find.text('Guardar gasto'));
      await tester.tap(find.text('Guardar gasto'));
      await tester.pumpAndSettle();

      expect(ctrl.updatedIds, [_testExpense.id]);
      expect(ctrl.createCalls, 0);
    });

    testWidgets('saving a new expense creates it', (tester) async {
      final ctrl = _RoutingExpenseController();
      await tester.pumpWidget(
        wrapTest(
          child: const ExpenseFormView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_testCategories),
            ),
            expenseControllerProvider.overrideWith(() => ctrl),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '100');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Guardar gasto'));
      await tester.tap(find.text('Guardar gasto'));
      await tester.pumpAndSettle();

      expect(ctrl.createCalls, 1);
      expect(ctrl.updatedIds, isEmpty);
    });
  });

  // Regression: `_DateField` used `initialValue`, so the chosen date never
  // made it into the field. It must now show the picked date.
  group('ExpenseFormView - date field', () {
    testWidgets('picking another date updates the date field', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: const ExpenseFormView(), overrides: _baseOverrides()),
      );
      await tester.pumpAndSettle();

      final dateField = find.widgetWithText(TextFormField, 'Fecha');
      expect(tester.widget<TextFormField>(dateField).controller?.text, 'Hoy');

      await tester.ensureVisible(dateField);
      await tester.tap(dateField);
      await tester.pumpAndSettle();

      final picked = await pickPreviousDayInDatePicker(tester);

      expect(
        tester.widget<TextFormField>(dateField).controller?.text,
        formatHumanDate(picked),
      );
      expect(find.text('Hoy'), findsNothing);
    });
  });
}
