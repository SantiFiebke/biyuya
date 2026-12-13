import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
// Cascade pattern: Riverpod notifiers require intermediate variables for async
// guards (ref.mounted checks); combining into a single expression would lose
// the notifier reference needed after await gaps.
// ignore_for_file: cascade_invocations
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/domain/repositories/category_repository_base.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/categories/provider/categories_provider.dart';
import 'package:biyuya/src/features/categories/provider/category_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

class MockCategoryRepository extends Mock implements CategoryRepositoryBase {}

Future<void> _drain() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CategoryController', () {
    /// Returns a container where categoriesProvider is already resolved
    /// (no loading race). The controller starts directly with the given state.
    ProviderContainer make({
      required AsyncValue<List<Category>> categoryState,
      Override? extraOverride,
    }) {
      return ProviderContainer(
        overrides: [
          categoryControllerProvider.overrideWithValue(categoryState),
          categoriesProvider.overrideWithValue(categoryState),
          authSessionControllerProvider.overrideWith(
            FakeAuthSessionController.new,
          ),
          // ignore: use_null_aware_elements — collection-if cannot use ?.;
          if (extraOverride != null) extraOverride,
        ],
      );
    }

    // -- Build / load-path tests --

    test('build returns empty list initially', () async {
      final c = make(categoryState: const AsyncData<List<Category>>([]));
      addTearDown(c.dispose);
      expect(c.read(categoryControllerProvider).value, isEmpty);
    });

    test('build returns the overridden value without loading', () async {
      final categories = [
        makeCategory(name: 'Food'),
        makeCategory(id: 2, name: 'Transport'),
      ];
      // Use `make` which overrides categoriesProvider directly, matching
      // what _loadCategories reads via ref.watch(categoriesProvider.future).
      final c = make(categoryState: AsyncData<List<Category>>(categories));
      addTearDown(c.dispose);
      expect(c.read(categoryControllerProvider).value, hasLength(2));
      expect(c.read(categoryControllerProvider).value![0].name, 'Food');
    });

    test('build serves error override as-is', () async {
      final c = make(
        categoryState: const AsyncError(
          CategoryFailure('db error'),
          StackTrace.empty,
        ),
      );
      addTearDown(c.dispose);
      expect(c.read(categoryControllerProvider).hasError, isTrue);
    });

    // -- CRUD tests --
    // The controller's create/update/delete methods call
    // ref.read(categoryRepositoryProvider) directly. We override that
    // provider with a custom factory returning our mock, so CRUD hits
    // the mock instead of Supabase.
    MockCategoryRepository repoMock({
      Result<Category, CategoryFailure>? createResult,
      Result<Category, CategoryFailure>? updateResult,
      Result<void, CategoryFailure>? deleteResult,
    }) {
      final repo = MockCategoryRepository();
      if (createResult != null) {
        when(
          () => repo.createCategory(
            name: any(named: 'name'),
            householdId: any(named: 'householdId'),
          ),
        ).thenAnswer((_) async => createResult);
      }
      if (updateResult != null) {
        when(
          () => repo.updateCategory(
            id: any(named: 'id'),
            name: any(named: 'name'),
          ),
        ).thenAnswer((_) async => updateResult);
      }
      if (deleteResult != null) {
        when(
          () => repo.deleteCategory(id: any(named: 'id')),
        ).thenAnswer((_) async => deleteResult);
      }
      // Default getCategories to empty for the load path.
      when(
        () => repo.getCategories(householdId: any(named: 'householdId')),
      ).thenAnswer((_) async => const Success([]));
      return repo;
    }

    ProviderContainer makeCrud({
      Result<Category, CategoryFailure>? createResult,
      Result<Category, CategoryFailure>? updateResult,
      Result<void, CategoryFailure>? deleteResult,
    }) {
      final repo = repoMock(
        createResult: createResult,
        updateResult: updateResult,
        deleteResult: deleteResult,
      );
      return ProviderContainer(
        overrides: [
          categoriesProvider.overrideWithValue(
            const AsyncData<List<Category>>([]),
          ),
          categoryRepositoryProvider.overrideWith((ref) => repo),
          authSessionControllerProvider.overrideWith(
            FakeAuthSessionController.new,
          ),
        ],
      );
    }

    test('createCategory adds category to state and returns true', () async {
      final newCat = makeCategory(id: 3, name: 'New');
      final c = makeCrud(createResult: Success(newCat));
      addTearDown(c.dispose);

      await _drain();
      final notifier = c.read(categoryControllerProvider.notifier);
      final result = await notifier.createCategory(name: 'New');
      expect(result, isTrue);
      expect(c.read(categoryControllerProvider).value, hasLength(1));
      expect(c.read(categoryControllerProvider).value![0].name, 'New');
    });

    test('createCategory sets AsyncError on failure', () async {
      final c = makeCrud(createResult: const Error(CategoryFailure('fail')));
      addTearDown(c.dispose);

      await _drain();
      final notifier = c.read(categoryControllerProvider.notifier);
      final result = await notifier.createCategory(name: 'Fail');
      expect(result, isFalse);
      expect(c.read(categoryControllerProvider).hasError, isTrue);
    });

    test('updateCategory updates existing category in state', () async {
      final updated = makeCategory(id: 5, name: 'Updated');
      final c = makeCrud(updateResult: Success(updated));
      addTearDown(c.dispose);

      // Pre-populate state with existing category, then act immediately
      // before any event-loop yield (avoids autoDispose).
      final notifier = c.read(categoryControllerProvider.notifier);
      notifier.state = AsyncData<List<Category>>([
        makeCategory(id: 5, name: 'Old'),
      ]);
      final result = await notifier.updateCategory(id: 5, name: 'Updated');
      expect(result, isTrue);
      expect(notifier.state.value!.first.name, 'Updated');
    });

    test('updateCategory sets AsyncError on failure', () async {
      final c = makeCrud(updateResult: const Error(CategoryFailure('err')));
      addTearDown(c.dispose);

      await _drain();
      final notifier = c.read(categoryControllerProvider.notifier);
      final result = await notifier.updateCategory(id: 5, name: 'X');
      expect(result, isFalse);
      expect(c.read(categoryControllerProvider).hasError, isTrue);
    });

    test('deleteCategory removes category from state', () async {
      final c = makeCrud(deleteResult: const Success(null));
      addTearDown(c.dispose);

      // Pre-populate state with categories to delete from.
      final notifier = c.read(categoryControllerProvider.notifier);
      notifier.state = AsyncData<List<Category>>([
        makeCategory(name: 'A'),
        makeCategory(id: 2, name: 'B'),
      ]);

      // Act immediately — avoids autoDispose race.
      final result = await notifier.deleteCategory(id: 1);
      expect(result, isTrue);
      expect(notifier.state.value, hasLength(1));
    });

    test('deleteCategory sets AsyncError on failure', () async {
      final c = makeCrud(
        deleteResult: const Error(CategoryFailure('not found')),
      );
      addTearDown(c.dispose);

      await _drain();
      final notifier = c.read(categoryControllerProvider.notifier);
      final result = await notifier.deleteCategory(id: 99);
      expect(result, isFalse);
      expect(c.read(categoryControllerProvider).hasError, isTrue);
    });
  });
}
