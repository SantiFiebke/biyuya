import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/views/income_form_view.dart';
import 'package:biyuya/src/navigation/provider/navigation_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

final _testIncome = Income(
  id: 42,
  amount: 150.75,
  date: DateTime(2025, 6, 15),
  description: 'Freelance',
  householdId: 1,
  categoryId: 2,
  userUuid: 'user-1',
  createdAt: DateTime(2025, 6, 15),
);

/// Mixed fixture: expense + income. Only income must be listed.
final _mixedCategories = [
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

List<Override> _baseOverrides(List<Category> categories) => [
  categoryControllerProvider.overrideWithValue(
    AsyncData<List<Category>>(categories),
  ),
  incomeControllerProvider.overrideWithValue(const AsyncData<List<Income>>([])),
];

/// Fake that holds submit FAILING so the form stays on screen.
class _FailingIncomeController extends IncomeController {
  @override
  AsyncValue<List<Income>> build() => const AsyncData([]);

  @override
  Future<bool> submitIncome({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async => false;
}

/// Fake that SUCCEEDS so the view closes via `_close()`.
class _SuccessIncomeController extends IncomeController {
  @override
  AsyncValue<List<Income>> build() => const AsyncData([]);

  @override
  Future<bool> submitIncome({
    required double amount,
    required int categoryId,
    required DateTime date,
    String? description,
    int? incomeId,
  }) async => true;
}

/// Records the kind passed to `createCategory` and appends the new category
/// to state (the bottom sheet reads it back to resolve the new id).
class _RecordingCategoryController extends CategoryController {
  new(this._initial);

  final List<Category> _initial;
  CategoryKind? lastKind;
  int createCalls = 0;
  int _nextId = 100;

  @override
  AsyncValue<List<Category>> build() => AsyncData(List.of(_initial));

  @override
  Future<bool> createCategory({
    required String name,
    String? color,
    String? icon,
    double? budgetAmount,
    CategoryKind? kind,
  }) async {
    createCalls++;
    lastKind = kind;
    final next = List<Category>.of(state.value ?? const [])
      ..add(
        Category(
          id: _nextId++,
          name: name,
          householdId: 1,
          createdAt: DateTime(2025),
          color: color,
          icon: icon,
          budgetAmount: budgetAmount,
          kind: kind,
        ),
      );
    state = AsyncData(next);
    return true;
  }
}

Widget _wrap({required Widget child, List<Override> overrides = const []}) =>
    wrapTestRouted(
      child: child,
      location: '/incomes/new',
      overrides: overrides,
    );

DropdownButtonFormField<int> _dropdown(WidgetTester tester) =>
    tester.widget<DropdownButtonFormField<int>>(
      find.byType(DropdownButtonFormField<int>),
    );

void main() {
  group('IncomeFormView', () {
    testWidgets('renders create mode with correct title and button', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nuevo ingreso'), findsOneWidget);
      expect(find.text('Guardar ingreso'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
    });

    testWidgets('renders edit mode with correct title', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: IncomeFormView(income: _testIncome),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar ingreso'), findsOneWidget);
      expect(find.text('Guardar ingreso'), findsOneWidget);
    });

    testWidgets('pre-fills amount in edit mode', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: IncomeFormView(income: _testIncome),
          overrides: _baseOverrides(_mixedCategories),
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
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      final amountField = find.byType(TextFormField).first;
      TextEditingController controller() =>
          tester.widget<TextFormField>(amountField).controller!;

      await tester.enterText(amountField, '1500');
      await tester.pumpAndSettle();
      expect(controller().text, '1.500');
    });

    testWidgets('shows validation error for empty amount', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Guardar ingreso'));
      await tester.tap(find.text('Guardar ingreso'));
      await tester.pumpAndSettle();

      expect(find.text('Ingresá un monto'), findsOneWidget);
    });

    testWidgets('shows error for zero amount', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '0');
      await tester.ensureVisible(find.text('Guardar ingreso'));
      await tester.tap(find.text('Guardar ingreso'));
      await tester.pumpAndSettle();

      expect(find.text('El monto debe ser mayor a 0'), findsOneWidget);
    });

    testWidgets('shows date picker field', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fecha'), findsOneWidget);
      expect(find.byIcon(Icons.calendar_today), findsOneWidget);
    });

    testWidgets('description field maxLength is 200', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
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

    testWidgets('dropdown lists ONLY income categories', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();

      expect(find.text('Sueldo'), findsOneWidget);
      expect(find.text('Food'), findsNothing);
      expect(find.text('Transporte'), findsNothing);
      expect(find.text('Crear nueva categoría'), findsOneWidget);
    });

    // Regression: `category_dropdown.dart:67` must resolve `value` against the
    // FILTERED list. Before the guard, an id outside the visible kinds became
    // `initialValue` and DropdownButtonFormField threw an assertion.
    testWidgets(
      'ignores initialCategoryId whose kind is filtered out of the dropdown',
      (tester) async {
        // id 1 is an expense category; the income dropdown lists only income.
        await tester.pumpWidget(
          _wrap(
            child: const IncomeFormView(initialCategoryId: 1),
            overrides: _baseOverrides(_mixedCategories),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(_dropdown(tester).initialValue, isNull);
        expect(find.text('Seleccionar categoría'), findsOneWidget);
      },
    );

    testWidgets('inline category creation creates kind=income', (tester) async {
      final fake = _RecordingCategoryController(_mixedCategories);
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: [
            categoryControllerProvider.overrideWith(() => fake),
            incomeControllerProvider.overrideWithValue(
              const AsyncData<List<Income>>([]),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear nueva categoría'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva categoría'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre'),
        'Bono',
      );
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(fake.createCalls, 1);
      expect(fake.lastKind, CategoryKind.income);
      // New category auto-selected in the dropdown.
      expect(find.text('Bono'), findsOneWidget);
    });

    testWidgets('successful submit closes via navigation', (tester) async {
      final nav = FakeNavigator();
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_mixedCategories),
            ),
            incomeControllerProvider.overrideWith(_SuccessIncomeController.new),
            navigatorProvider.overrideWithValue(nav),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '100');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sueldo'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Guardar ingreso'));
      await tester.tap(find.text('Guardar ingreso'));
      await tester.pumpAndSettle();

      expect(nav.went, contains('/home'));
    });

    testWidgets('failed submit stays on the form with an error snackbar', (
      tester,
    ) async {
      final nav = FakeNavigator();
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncData<List<Category>>(_mixedCategories),
            ),
            incomeControllerProvider.overrideWith(_FailingIncomeController.new),
            navigatorProvider.overrideWithValue(nav),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, '100');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sueldo'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Guardar ingreso'));
      await tester.tap(find.text('Guardar ingreso'));
      await tester.pumpAndSettle();

      expect(find.text('Error al guardar el ingreso'), findsOneWidget);
      expect(find.text('Nuevo ingreso'), findsOneWidget);
      expect(nav.went, isEmpty);
    });

    // Regression: `_DateField` used `initialValue`, so a picked date never
    // replaced the initial 'Hoy'.
    testWidgets('picking another date updates the date field', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: const IncomeFormView(),
          overrides: _baseOverrides(_mixedCategories),
        ),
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
