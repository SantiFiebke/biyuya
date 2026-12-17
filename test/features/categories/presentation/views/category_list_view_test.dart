import 'package:biyuya/src/features/categories/data/default_categories.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/categories/presentation/views/category_list_view.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

class _RecordingCategoryController extends CategoryController {
  new(this._initial);

  final List<Category> _initial;
  final List<int> deletedIds = [];
  final List<int> undoneIds = [];
  final Map<int, Category> _removed = {};

  @override
  AsyncValue<List<Category>> build() => AsyncData(_initial);

  @override
  Future<bool> deleteCategory({required int id}) async {
    deletedIds.add(id);
    final current = state.value ?? [];
    final index = current.indexWhere((c) => c.id == id);
    if (index != -1) {
      _removed[id] = current[index];
    }
    state = AsyncData(current.where((c) => c.id != id).toList());
    return true;
  }

  @override
  Future<void> undoDelete(int id) async {
    undoneIds.add(id);
    final restored = _removed.remove(id);
    if (restored != null) {
      state = AsyncData([...state.value ?? [], restored]);
    }
  }
}

List<Override> _dataOverrides(List<Category> categories) => [
  categoryControllerProvider.overrideWithValue(
    AsyncData<List<Category>>(categories),
  ),
];

/// Applies the suggested income categories to [state] like the real
/// controller should, so the view can re-render the banner away.
class _SuggestionApplyingController extends CategoryController {
  new(this._initial);

  final List<Category> _initial;

  @override
  AsyncValue<List<Category>> build() => AsyncData(_initial);

  @override
  Future<int> addSuggestedIncomeCategories() async {
    final existing = state.value ?? const <Category>[];
    final next = List<Category>.of(existing);
    var id = 100;
    for (final def in defaultCategories.where((d) => d.kind == 'income')) {
      next.add(
        Category(
          id: id++,
          name: def.name,
          householdId: 1,
          createdAt: DateTime(2025),
          color: def.color,
          icon: def.icon.toString(),
          kind: CategoryKind.income,
        ),
      );
    }
    state = AsyncData(next);
    return defaultCategories.where((d) => d.kind == 'income').length;
  }
}

void main() {
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (methodCall) async => null,
        );
  });

  group('CategoryListView', () {
    testWidgets('renders list of categories', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: _dataOverrides(_testCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Categorías'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Transport'), findsOneWidget);
      expect(find.byType(CategoryTile), findsNWidgets(2));
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('shows EmptyView when no categories', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: _dataOverrides(const []),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sin categorías'), findsOneWidget);
      expect(
        find.text('Creá una categoría para clasificar tus gastos'),
        findsOneWidget,
      );
      expect(find.text('Crear categoría'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Crear categoría'),
        findsOneWidget,
      );
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('shows ErrorView on error', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: [
            categoryControllerProvider.overrideWithValue(
              AsyncError<List<Category>>(Exception('boom'), StackTrace.empty),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No se pudieron cargar las categorías'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('shows FAB with add icon', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: _dataOverrides(_testCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('shows edit IconButton per tile', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: _dataOverrides(_testCategories),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('tapping tile body invokes onEdit and keeps trailing button', (
      tester,
    ) async {
      var editCalls = 0;

      await tester.pumpWidget(
        wrapTest(
          child: CategoryTile(
            category: _testCategories.first,
            onEdit: () => editCalls++,
            onDelete: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.widgetWithIcon(IconButton, Icons.edit_outlined),
        findsOneWidget,
      );

      await tester.tap(find.byType(ListTile));
      await tester.pump();

      expect(editCalls, 1);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('swipe deletes directly with an undo snackbar', (tester) async {
      final fake = _RecordingCategoryController(_testCategories);
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: [categoryControllerProvider.overrideWith(() => fake)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pumpAndSettle();

      // No confirmation dialog: the row is hidden right away.
      expect(find.text('Eliminar categoría'), findsNothing);
      expect(fake.deletedIds, [1]);
      expect(find.text('Categoría eliminada'), findsOneWidget);
      expect(find.text('Deshacer'), findsOneWidget);
      expect(find.text('Food'), findsNothing);
      expect(find.text('Transport'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets(
      'delete IconButton in trailing deletes directly and records the id',
      (tester) async {
        final fake = _RecordingCategoryController(_testCategories);
        await tester.pumpWidget(
          wrapTest(
            child: const CategoryListView(),
            overrides: [categoryControllerProvider.overrideWith(() => fake)],
          ),
        );
        await tester.pumpAndSettle();

        // Scoped to first tile + IconButton so Dismissible's background
        // Icons.delete never matches.
        final deleteButton = find.descendant(
          of: find.byType(CategoryTile).first,
          matching: find.widgetWithIcon(IconButton, Icons.delete),
        );
        expect(deleteButton, findsOneWidget);

        await tester.tap(deleteButton);
        await tester.pumpAndSettle();

        expect(find.text('Eliminar categoría'), findsNothing);
        expect(fake.deletedIds, [1]);
        expect(find.text('Categoría eliminada'), findsOneWidget);
        expect(find.text('Food'), findsNothing);
        expect(find.text('Transport'), findsOneWidget);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    testWidgets('tapping Deshacer restores the deleted category', (
      tester,
    ) async {
      final fake = _RecordingCategoryController(_testCategories);
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: [categoryControllerProvider.overrideWith(() => fake)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('Food'), findsNothing);

      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();

      expect(fake.undoneIds, [1]);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Transport'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('CategoryListView sections and suggestions', () {
    final mixed = [
      Category(
        id: 1,
        name: 'Food',
        householdId: 1,
        createdAt: DateTime(2025),
        kind: CategoryKind.expense,
      ),
      Category(
        id: 3,
        name: 'Sueldo',
        householdId: 1,
        createdAt: DateTime(2025),
        kind: CategoryKind.income,
      ),
    ];

    testWidgets('renders Gastos and Ingresos sections', (tester) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: _dataOverrides(mixed),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gastos'), findsOneWidget);
      expect(find.text('Ingresos'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Sueldo'), findsOneWidget);
      expect(find.textContaining('Ahorro'), findsNothing);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('shows suggested income banner when income cats are missing', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: _dataOverrides(_testCategories),
        ),
      );
      await tester.pumpAndSettle();

      // None of the 5 income defaults exist yet.
      expect(
        find.text('Agregar 5 categorías de ingreso sugeridas'),
        findsOneWidget,
      );
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('applying suggestions shows a snackbar and hides the banner', (
      tester,
    ) async {
      final fake = _SuggestionApplyingController(_testCategories);
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: [categoryControllerProvider.overrideWith(() => fake)],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Agregar 5 categorías de ingreso sugeridas'),
        findsOneWidget,
      );

      await tester.tap(find.text('Agregar 5 categorías de ingreso sugeridas'));
      await tester.pumpAndSettle();

      expect(find.text('5 categorías agregadas'), findsOneWidget);
      expect(
        find.textContaining('categorías de ingreso sugeridas'),
        findsNothing,
      );
      expect(find.text('Ingresos'), findsOneWidget);
      expect(find.text('Sueldo'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 30)));

    // Regression: the Ingresos section dropped `onDelete`. Without it the
    // trailing delete button disappears (or does nothing) and the list goes
    // green anyway.
    testWidgets('delete IconButton on an income tile records the delete', (
      tester,
    ) async {
      final fake = _RecordingCategoryController(mixed);
      await tester.pumpWidget(
        wrapTest(
          child: const CategoryListView(),
          overrides: [categoryControllerProvider.overrideWith(() => fake)],
        ),
      );
      await tester.pumpAndSettle();

      final incomeTile = find.widgetWithText(ListTile, 'Sueldo');
      final deleteButton = find.descendant(
        of: incomeTile,
        matching: find.widgetWithIcon(IconButton, Icons.delete),
      );
      expect(deleteButton, findsOneWidget);

      await tester.ensureVisible(deleteButton);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();

      expect(fake.deletedIds, [3]);
      expect(find.text('Categoría eliminada'), findsOneWidget);
      expect(find.text('Sueldo'), findsNothing);
    }, timeout: const Timeout(Duration(seconds: 30)));
  });
}
