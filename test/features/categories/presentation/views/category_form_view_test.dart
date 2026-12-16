import 'dart:async';

import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/categories/presentation/views/category_form_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

final _testCategory = Category(
  id: 42,
  name: 'Food',
  householdId: 1,
  createdAt: DateTime(2025),
  color: '#4CAF50',
  icon: '63046',
);

/// Records submit args; returns false so the view skips `context.pop()`
/// (no GoRouter in the test wrapper).
class FakeCategoryController extends CategoryController {
  int submitCount = 0;
  String? lastName;
  double? lastBudgetAmount;
  CategoryKind? lastKind;
  Completer<bool>? submitGate;

  @override
  AsyncValue<List<Category>> build() => const AsyncData([]);

  @override
  Future<bool> submitCategory({
    required String name,
    String? color,
    String? icon,
    double? budgetAmount,
    int? categoryId,
    CategoryKind? kind,
  }) async {
    submitCount++;
    lastName = name;
    lastBudgetAmount = budgetAmount;
    lastKind = kind;
    final gate = submitGate;
    if (gate != null) {
      return await gate.future;
    }
    return false;
  }
}

List<Override> _withFake(FakeCategoryController fake) => [
  categoryControllerProvider.overrideWith(() => fake),
];

SegmentedButton<CategoryKind> _kindSelector(WidgetTester tester) =>
    tester.widget<SegmentedButton<CategoryKind>>(
      find.byType(SegmentedButton<CategoryKind>),
    );

void main() {
  group('CategoryFormView', () {
    testWidgets('renders create mode with correct title and button', (
      tester,
    ) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(find.text('Nueva categoría'), findsOneWidget);
      expect(find.text('Crear'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
    });

    testWidgets('renders edit mode with correct title and button', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(child: CategoryFormView(category: _testCategory)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar categoría'), findsOneWidget);
      expect(find.text('Guardar'), findsOneWidget);
    });

    testWidgets('pre-fills name in edit mode', (tester) async {
      await tester.pumpWidget(
        wrapTest(child: CategoryFormView(category: _testCategory)),
      );
      await tester.pumpAndSettle();

      final field = tester.widget<TextFormField>(
        find.byType(TextFormField).first,
      );
      expect(field.controller?.text, 'Food');
    });

    testWidgets('shows validation error for empty name', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(find.text('Ingresá un nombre'), findsOneWidget);
    });

    testWidgets('shows validation error for name shorter than 2 chars', (
      tester,
    ) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      final nameField = find.byType(TextFormField).at(0);
      final formFinder = find.byType(Form);
      await tester.enterText(nameField, 'A');
      final formState = tester.state<FormState>(formFinder);
      final isValid = formState.validate();
      expect(isValid, isFalse);

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(isValid, isFalse);
    });

    testWidgets('shows color picker section', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(find.text('Color'), findsOneWidget);
      expect(find.byType(ColorPickerRow), findsOneWidget);
    });

    testWidgets('shows icon picker grid', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(find.text('Ícono'), findsOneWidget);
      expect(find.byType(IconPickerGrid), findsOneWidget);
    });

    testWidgets('shows saved icon outside preset set as selected in grid', (
      tester,
    ) async {
      final category = Category(
        id: 42,
        name: 'Salud',
        householdId: 1,
        createdAt: DateTime(2025),
        color: '#4CAF50',
        icon: Icons.local_hospital.codePoint.toString(),
      );

      await tester.pumpWidget(
        wrapTest(child: CategoryFormView(category: category)),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byIcon(Icons.local_hospital),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final theme = Theme.of(tester.element(find.byType(IconPickerGrid)));

      final outsideIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(IconPickerGrid),
          matching: find.byIcon(Icons.local_hospital),
        ),
      );
      expect(outsideIcon.color, theme.colorScheme.primary);

      final fallbackIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(IconPickerGrid),
          matching: find.byIcon(Icons.category),
        ),
      );
      expect(fallbackIcon.color, isNot(theme.colorScheme.primary));
    });

    testWidgets('no validation error with valid name', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Groceries');
      await tester.pumpAndSettle();

      expect(find.text('Ingresá un nombre'), findsNothing);
      expect(find.text('Mínimo 2 caracteres'), findsNothing);
    });

    // -- Kind selector (replaces the legacy "Cuenta como gasto" switch) --

    testWidgets('shows the Gasto | Ingreso kind selector, no legacy switch', (
      tester,
    ) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(find.text('Tipo'), findsOneWidget);
      expect(find.byType(SegmentedButton<CategoryKind>), findsOneWidget);
      expect(find.text('Gasto'), findsOneWidget);
      expect(find.text('Ingreso'), findsOneWidget);
      expect(find.text('Ahorro'), findsNothing);

      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Cuenta como gasto'), findsNothing);
    });

    testWidgets('defaults to kind == expense for a new category', (
      tester,
    ) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(_kindSelector(tester).selected, {CategoryKind.expense});
    });

    testWidgets('submitting without changing kind passes kind=expense', (
      tester,
    ) async {
      final fake = FakeCategoryController();
      await tester.pumpWidget(
        wrapTest(child: const CategoryFormView(), overrides: _withFake(fake)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Food');
      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(fake.submitCount, 1);
      expect(fake.lastKind, CategoryKind.expense);
    });

    testWidgets('selecting Ingreso hides the budget field', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(find.text('Límite mensual (ARS)'), findsOneWidget);

      await tester.tap(find.text('Ingreso'));
      await tester.pumpAndSettle();

      expect(_kindSelector(tester).selected, {CategoryKind.income});
      expect(find.text('Límite mensual (ARS)'), findsNothing);
    });

    testWidgets('selecting Ingreso and submitting passes kind=income', (
      tester,
    ) async {
      final fake = FakeCategoryController();
      await tester.pumpWidget(
        wrapTest(child: const CategoryFormView(), overrides: _withFake(fake)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Sueldo');
      await tester.tap(find.text('Ingreso'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(fake.submitCount, 1);
      expect(fake.lastKind, CategoryKind.income);
      expect(fake.lastBudgetAmount, isNull);
    });

    // Regression: `budgetAmount` must be dropped for income even when the
    // edited category already had one. Reverting `category_form_view.dart:126`
    // (`effectiveKind == income ? null : budgetAmount`) makes this fail with
    // lastBudgetAmount == 1500.
    testWidgets(
      'editing an expense category with a budget nulls it on Ingreso',
      (tester) async {
        final fake = FakeCategoryController();
        final category = Category(
          id: 42,
          name: 'Food',
          householdId: 1,
          createdAt: DateTime(2025),
          color: '#4CAF50',
          icon: '63046',
          budgetAmount: 1500,
        );

        await tester.pumpWidget(
          wrapTest(
            child: CategoryFormView(category: category),
            overrides: _withFake(fake),
          ),
        );
        await tester.pumpAndSettle();

        // Precondition: the budget is prefilled, so it must survive to submit
        // unless the view deliberately drops it.
        final budgetText = tester
            .widget<TextFormField>(find.byType(TextFormField).at(1))
            .controller!
            .text;
        expect(FormValidators.parseAmount(budgetText), 1500.0);

        await tester.tap(find.text('Ingreso'));
        await tester.pumpAndSettle();
        expect(find.text('Límite mensual (ARS)'), findsNothing);

        await tester.ensureVisible(find.text('Guardar'));
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();

        expect(fake.submitCount, 1);
        expect(fake.lastKind, CategoryKind.income);
        expect(fake.lastBudgetAmount, isNull);
      },
    );

    // Regression: the selector used `SizedBox(width: double.maxFinite)` and
    // overflowed the Row on narrow phones. Fixed to plain children.
    group('Kind selector small-screen layout regression', () {
      for (final width in [320.0, 360.0]) {
        testWidgets('does not overflow at ${width.toInt()}px', (tester) async {
          tester.view.physicalSize = Size(width, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(SegmentedButton<CategoryKind>), findsOneWidget);

          await tester.tap(find.text('Ingreso'));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        });
      }
    });

    // -- Budget field (expense categories only) --

    testWidgets('renders Límite mensual field', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      expect(find.text('Límite mensual (ARS)'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
    });

    testWidgets('budget field formats thousands live', (tester) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      final budgetField = find.byType(TextFormField).at(1);

      await tester.enterText(budgetField, '1500');
      await tester.pump();
      expect(
        tester.widget<TextFormField>(budgetField).controller?.text,
        '1.500',
      );

      await tester.enterText(budgetField, '1234,56');
      await tester.pump();
      expect(
        tester.widget<TextFormField>(budgetField).controller?.text,
        '1.234,56',
      );
    });

    testWidgets('pre-fills formatted budget in edit mode', (tester) async {
      final category = Category(
        id: 42,
        name: 'Food',
        householdId: 1,
        createdAt: DateTime(2025),
        color: '#4CAF50',
        icon: '63046',
        budgetAmount: 1500.5,
      );

      await tester.pumpWidget(
        wrapTest(child: CategoryFormView(category: category)),
      );
      await tester.pumpAndSettle();

      final budgetField = tester.widget<TextFormField>(
        find.byType(TextFormField).at(1),
      );
      expect(budgetField.controller?.text, '1.500,50');
    });

    testWidgets('submits parsed budgetAmount from valid value', (tester) async {
      final fake = FakeCategoryController();
      await tester.pumpWidget(
        wrapTest(child: const CategoryFormView(), overrides: _withFake(fake)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Food');
      await tester.enterText(find.byType(TextFormField).at(1), '1500,50');
      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(fake.submitCount, 1);
      expect(fake.lastName, 'Food');
      expect(fake.lastBudgetAmount, 1500.5);
    });

    testWidgets('submits null budgetAmount when field empty', (tester) async {
      final fake = FakeCategoryController();
      await tester.pumpWidget(
        wrapTest(child: const CategoryFormView(), overrides: _withFake(fake)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Food');
      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(fake.submitCount, 1);
      expect(fake.lastBudgetAmount, isNull);
    });

    testWidgets('shows error and does not submit for zero budget', (
      tester,
    ) async {
      final fake = FakeCategoryController();
      await tester.pumpWidget(
        wrapTest(child: const CategoryFormView(), overrides: _withFake(fake)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Food');
      await tester.enterText(find.byType(TextFormField).at(1), '0');
      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();

      expect(find.text('El monto debe ser mayor a 0'), findsOneWidget);
      expect(fake.submitCount, 0);
    });
  });

  group('CategoryFormView saving-state regression', () {
    // Regression: the enabled flag was inverted (`enabled: _saving`), so idle
    // forms were read-only and a saving form stayed editable.
    testWidgets('fields are enabled when the controller is idle', (
      tester,
    ) async {
      await tester.pumpWidget(wrapTest(child: const CategoryFormView()));
      await tester.pumpAndSettle();

      final nameField = tester.widget<TextFormField>(
        find.byType(TextFormField).at(0),
      );
      final budgetField = tester.widget<TextFormField>(
        find.byType(TextFormField).at(1),
      );

      expect(nameField.enabled, isTrue);
      expect(budgetField.enabled, isTrue);
    });

    testWidgets('fields are disabled while submit is in flight', (
      tester,
    ) async {
      final fake = FakeCategoryController()..submitGate = Completer<bool>();
      await tester.pumpWidget(
        wrapTest(child: const CategoryFormView(), overrides: _withFake(fake)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Food');
      await tester.ensureVisible(find.text('Crear'));
      await tester.tap(find.text('Crear'));
      await tester.pump();

      expect(fake.submitCount, 1);
      final nameField = tester.widget<TextFormField>(
        find.byType(TextFormField).at(0),
      );
      final budgetField = tester.widget<TextFormField>(
        find.byType(TextFormField).at(1),
      );
      expect(nameField.enabled, isFalse);
      expect(budgetField.enabled, isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );

      fake.submitGate!.complete(false);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).at(0)).enabled,
        isTrue,
      );
    });

    testWidgets('fields stay enabled with controller in initial AsyncLoading', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryFormView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              const AsyncLoading<List<Category>>(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).at(0)).enabled,
        isTrue,
      );
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).at(1)).enabled,
        isTrue,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
}
