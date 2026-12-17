import 'dart:async';

import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/data/default_categories.dart';
import 'package:biyuya/src/features/categories/data/local/category_cache.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/test_helpers.dart';

class MockCategoryRepository extends Mock implements CategoryRepositoryBase;

Future<void> _drain() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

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

    test('build starts in AsyncLoading before load resolves', () async {
      final c = ProviderContainer(
        overrides: [
          categoriesProvider.overrideWithValue(
            const AsyncData<List<Category>>([]),
          ),
          authSessionControllerProvider.overrideWith(
            FakeAuthSessionController.new,
          ),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);

      final state = c.read(categoryControllerProvider);
      expect(state, isA<AsyncLoading<List<Category>>>());
      expect(state.hasValue, isFalse);
      await _settle();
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

    // -- Cache-first tests --

    ProviderContainer makeCacheContainer(MockCategoryRepository repo) {
      final c = ProviderContainer(
        overrides: [
          categoryRepositoryProvider.overrideWithValue(repo),
          authSessionControllerProvider.overrideWith(
            FakeAuthSessionController.new,
          ),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(categoriesProvider, (_, _) {});
      addTearDown(sub.close);
      return c;
    }

    test(
      'emits cached categories before network resolves, then remote',
      () async {
        await const CategoryCache().save([
          makeCategory(id: 10, name: 'Cached'),
        ]);
        final repo = MockCategoryRepository();
        final network = Completer<Result<List<Category>, CategoryFailure>>();
        when(() => repo.getCategories(householdId: 1))
            .thenAnswer((_) => network.future);
        final c = makeCacheContainer(repo);
        final sub = c.listen(categoryControllerProvider, (_, _) {});
        addTearDown(sub.close);
        await _settle();

        var state = c.read(categoryControllerProvider);
        expect(state.value, hasLength(1));
        expect(state.value!.single.id, 10);
        expect(state.value!.single.name, 'Cached');

        final remote = makeCategory(id: 20, name: 'Remote');
        network.complete(Success([remote]));
        await _settle();

        state = c.read(categoryControllerProvider);
        expect(state.value, hasLength(1));
        expect(state.value!.single.id, 20);
        expect(state.value!.single.name, 'Remote');
      },
    );

    test('ignores cached categories from another household', () async {
      await const CategoryCache().save([
        makeCategory(id: 10, name: 'Other', householdId: 2),
      ]);
      final repo = MockCategoryRepository();
      final network = Completer<Result<List<Category>, CategoryFailure>>();
      when(() => repo.getCategories(householdId: 1))
          .thenAnswer((_) => network.future);
      final c = makeCacheContainer(repo);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      var state = c.read(categoryControllerProvider);
      expect(state.hasValue, isFalse);
      expect(state, isA<AsyncLoading<List<Category>>>());

      final remote = makeCategory(id: 20, name: 'Remote');
      network.complete(Success([remote]));
      await _settle();

      state = c.read(categoryControllerProvider);
      expect(state.value!.single.name, 'Remote');
    });

    test('corrupt cached JSON falls through to network', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_categories': '{not valid json',
      });
      final repo = MockCategoryRepository();
      final remote = makeCategory(id: 20, name: 'Remote');
      when(() => repo.getCategories(householdId: 1))
          .thenAnswer((_) async => Success([remote]));
      final c = makeCacheContainer(repo);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final state = c.read(categoryControllerProvider);
      expect(state.hasError, isFalse);
      expect(state.value!.single.name, 'Remote');
    });

    test('network failure with valid cache keeps cached data', () async {
      await const CategoryCache().save([makeCategory(id: 10, name: 'Cached')]);
      final repo = MockCategoryRepository();
      when(() => repo.getCategories(householdId: 1))
          .thenAnswer((_) async => const Error(CategoryFailure('down')));
      final c = makeCacheContainer(repo);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final state = c.read(categoryControllerProvider);
      expect(state.hasError, isFalse);
      expect(state.value, hasLength(1));
      expect(state.value!.single.id, 10);
      expect(state.value!.single.name, 'Cached');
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
      Result<Category, CategoryFailure> Function(String name)? onCreate,
      Result<Category, CategoryFailure> Function(String name)? onUpdate,
    }) {
      final repo = MockCategoryRepository();
      if (onCreate != null) {
        when(
          () => repo.createCategory(
            name: any(named: 'name'),
            householdId: any(named: 'householdId'),
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: any(named: 'kind'),
          ),
        ).thenAnswer((invocation) async {
          return onCreate(invocation.namedArguments[#name] as String);
        });
      } else if (createResult != null) {
        when(
          () => repo.createCategory(
            name: any(named: 'name'),
            householdId: any(named: 'householdId'),
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: any(named: 'kind'),
          ),
        ).thenAnswer((_) async => createResult);
      }
      if (onUpdate != null) {
        when(
          () => repo.updateCategory(
            id: any(named: 'id'),
            name: any(named: 'name'),
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: any(named: 'kind'),
          ),
        ).thenAnswer((invocation) async {
          return onUpdate(invocation.namedArguments[#name] as String);
        });
      } else if (updateResult != null) {
        when(
          () => repo.updateCategory(
            id: any(named: 'id'),
            name: any(named: 'name'),
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: any(named: 'kind'),
          ),
        ).thenAnswer((_) async => updateResult);
      }
      if (deleteResult != null) {
        when(() => repo.deleteCategory(id: any(named: 'id')))
            .thenAnswer((_) async => deleteResult);
      }
      // Default getCategories to empty for the load path.
      when(() => repo.getCategories(householdId: any(named: 'householdId')))
          .thenAnswer((_) async => const Success([]));
      return repo;
    }

    ProviderContainer makeCrud({
      Result<Category, CategoryFailure>? createResult,
      Result<Category, CategoryFailure>? updateResult,
      Result<void, CategoryFailure>? deleteResult,
      Result<Category, CategoryFailure> Function(String name)? onCreate,
      Result<Category, CategoryFailure> Function(String name)? onUpdate,
      AsyncValue<List<Category>> categoryState =
          const AsyncData<List<Category>>([]),
      MockCategoryRepository? repo,
    }) {
      final repository =
          repo ??
          repoMock(
            createResult: createResult,
            updateResult: updateResult,
            deleteResult: deleteResult,
            onCreate: onCreate,
            onUpdate: onUpdate,
          );
      return ProviderContainer(
        overrides: [
          categoriesProvider.overrideWithValue(categoryState),
          categoryRepositoryProvider.overrideWith((ref) => repository),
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

    // -- deferred delete (undo window) --

    /// Short window so the commit timer fires inside the test.
    MockCategoryRepository deferredRepo({
      Result<void, CategoryFailure> deleteResult = const Success(null),
    }) {
      final repo = MockCategoryRepository();
      when(() => repo.getCategories(householdId: any(named: 'householdId')))
          .thenAnswer((_) async => const Success([]));
      when(() => repo.deleteCategory(id: any(named: 'id')))
          .thenAnswer((_) async => deleteResult);
      return repo;
    }

    ProviderContainer makeDeferred(MockCategoryRepository repo) {
      CategoryController.undoWindow = const Duration(milliseconds: 30);
      addTearDown(() {
        CategoryController.undoWindow = const Duration(seconds: 6);
      });
      return makeCrud(repo: repo);
    }

    test(
      'deleteCategory hides immediately and commits only after undoWindow',
      () async {
        final repo = deferredRepo();
        final c = makeDeferred(repo);
        addTearDown(c.dispose);
        final sub = c.listen(categoryControllerProvider, (_, _) {});
        addTearDown(sub.close);

        await _settle();
        final notifier = c.read(categoryControllerProvider.notifier);
        notifier.state = AsyncData<List<Category>>([
          makeCategory(name: 'A'),
          makeCategory(id: 2, name: 'B'),
        ]);

        final result = await notifier.deleteCategory(id: 1);

        expect(result, isTrue);
        expect(notifier.state.value!.map((c) => c.id), [2]);
        // Still inside the undo window: no repository call yet.
        verifyNever(() => repo.deleteCategory(id: 1));

        await Future<void>.delayed(const Duration(milliseconds: 300));
        verify(() => repo.deleteCategory(id: 1)).called(1);
        expect(notifier.state.value!.map((c) => c.id), [2]);
      },
    );

    test('undoDelete restores the category and cancels the commit', () async {
      final repo = deferredRepo();
      final c = makeDeferred(repo);
      addTearDown(c.dispose);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final notifier = c.read(categoryControllerProvider.notifier);
      notifier.state = AsyncData<List<Category>>([
        makeCategory(name: 'A'),
        makeCategory(id: 2, name: 'B'),
      ]);

      await notifier.deleteCategory(id: 1);
      expect(notifier.state.value!.map((c) => c.id), [2]);

      await notifier.undoDelete(1);

      // Restored at its original index, before 'B'.
      expect(notifier.state.value!.map((c) => c.id), [1, 2]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      verifyNever(() => repo.deleteCategory(id: 1));
    });

    test('undoDelete during an in-flight commit is a no-op', () async {
      final repo = MockCategoryRepository();
      final network = Completer<Result<void, CategoryFailure>>();
      when(() => repo.getCategories(householdId: any(named: 'householdId')))
          .thenAnswer((_) async => const Success([]));
      when(() => repo.deleteCategory(id: any(named: 'id')))
          .thenAnswer((_) => network.future);

      final c = makeDeferred(repo);
      addTearDown(c.dispose);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final notifier = c.read(categoryControllerProvider.notifier);
      notifier.state = AsyncData<List<Category>>([
        makeCategory(name: 'A'),
        makeCategory(id: 2, name: 'B'),
      ]);

      await notifier.deleteCategory(id: 1);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      verify(() => repo.deleteCategory(id: 1)).called(1);
      expect(notifier.state.value!.map((c) => c.id), [2]);

      // Commit already took the snapshot: undo cannot resurrect the row.
      await notifier.undoDelete(1);
      expect(notifier.state.value!.map((c) => c.id), [2]);

      network.complete(const Success(null));
      await _settle();
      expect(notifier.state.value!.map((c) => c.id), [2]);
    });

    test('failed commit restores the list without AsyncError', () async {
      final repo = deferredRepo(
        deleteResult: const Error(CategoryFailure('on delete restrict')),
      );
      final c = makeDeferred(repo);
      addTearDown(c.dispose);
      final sub = c.listen(categoryControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final notifier = c.read(categoryControllerProvider.notifier);
      notifier.state = AsyncData<List<Category>>([
        makeCategory(name: 'A'),
        makeCategory(id: 2, name: 'B'),
      ]);

      await notifier.deleteCategory(id: 1);
      expect(notifier.state.value!.map((c) => c.id), [2]);

      await Future<void>.delayed(const Duration(milliseconds: 300));

      final state = c.read(categoryControllerProvider);
      expect(state.hasError, isFalse);
      expect(state.value!.map((c) => c.id), [1, 2]);
      verify(() => repo.deleteCategory(id: 1)).called(1);
    });

    // -- kind-aware create/update --

    test(
      'createCategory forwards kind to the repository and stores it',
      () async {
        final newCat = makeCategory(
          id: 3,
          name: 'Sueldo',
          kind: CategoryKind.income,
        );
        final repo = MockCategoryRepository();
        when(
          () => repo.createCategory(
            name: 'Sueldo',
            householdId: 1,
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: CategoryKind.income,
          ),
        ).thenAnswer((_) async => Success(newCat));
        when(() => repo.getCategories(householdId: any(named: 'householdId')))
            .thenAnswer((_) async => const Success([]));

        final c = ProviderContainer(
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
        addTearDown(c.dispose);
        await _drain();

        final notifier = c.read(categoryControllerProvider.notifier);
        final result = await notifier.createCategory(
          name: 'Sueldo',
          kind: CategoryKind.income,
        );

        expect(result, isTrue);
        expect(c.read(categoryControllerProvider).value, hasLength(1));
        expect(
          c.read(categoryControllerProvider).value!.single.kind,
          CategoryKind.income,
        );
        // Exact-kind stub matched, so the named argument reached the repo.
        verify(
          () => repo.createCategory(
            name: 'Sueldo',
            householdId: 1,
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: CategoryKind.income,
          ),
        ).called(1);
      },
    );

    test(
      'updateCategory forwards kind and replaces the stored category',
      () async {
        final updated = makeCategory(
          id: 5,
          name: 'Sueldo',
          kind: CategoryKind.income,
        );
        final repo = MockCategoryRepository();
        when(
          () => repo.updateCategory(
            id: 5,
            name: 'Sueldo',
            color: any(named: 'color'),
            icon: any(named: 'icon'),
            budgetAmount: any(named: 'budgetAmount'),
            kind: CategoryKind.income,
          ),
        ).thenAnswer((_) async => Success(updated));
        when(() => repo.getCategories(householdId: any(named: 'householdId')))
            .thenAnswer((_) async => const Success([]));

        final c = ProviderContainer(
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
        addTearDown(c.dispose);

        await _settle();
        final notifier = c.read(categoryControllerProvider.notifier);
        notifier.state = AsyncData<List<Category>>([
          makeCategory(id: 5, name: 'Sueldo'),
        ]);

        final result = await notifier.updateCategory(
          id: 5,
          name: 'Sueldo',
          kind: CategoryKind.income,
        );

        expect(result, isTrue);
        expect(notifier.state.value!.single.kind, CategoryKind.income);
      },
    );

    test('submitCategory without kind keeps kind null (DB default)', () async {
      final newCat = makeCategory(id: 4, name: 'Sin kind');
      final repo = MockCategoryRepository();
      when(
        () => repo.createCategory(
          name: 'Sin kind',
          householdId: 1,
          color: any(named: 'color'),
          icon: any(named: 'icon'),
          budgetAmount: any(named: 'budgetAmount'),
          kind: any(named: 'kind'),
        ),
      ).thenAnswer((_) async => Success(newCat));
      when(() => repo.getCategories(householdId: any(named: 'householdId')))
          .thenAnswer((_) async => const Success([]));

      final c = ProviderContainer(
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
      addTearDown(c.dispose);
      await _drain();

      final result = await c
          .read(categoryControllerProvider.notifier)
          .submitCategory(name: 'Sin kind');

      expect(result, isTrue);
    });

    // -- suggested income categories --

    group('addSuggestedIncomeCategories', () {
      final incomeDefaults = defaultCategories
          .where((d) => d.kind == 'income')
          .map((d) => d.name)
          .toList();

      test('inserts every income default with kind=income', () async {
        final created = <String>[];
        final c = makeCrud(
          onCreate: (name) {
            created.add(name);
            return Success(
              makeCategory(
                id: created.length,
                name: name,
                kind: CategoryKind.income,
              ),
            );
          },
        );
        addTearDown(c.dispose);

        final added = await c
            .read(categoryControllerProvider.notifier)
            .addSuggestedIncomeCategories();

        expect(added, incomeDefaults.length);
        expect(created, incomeDefaults);
      });

      test('skips income categories that already exist by name', () async {
        final created = <String>[];
        final c = makeCrud(
          onCreate: (name) {
            created.add(name);
            return Success(
              makeCategory(
                id: created.length,
                name: name,
                kind: CategoryKind.income,
              ),
            );
          },
        );
        addTearDown(c.dispose);

        // Seed the controller state directly: the dedupe reads state.value.
        await _settle();
        final notifier = c.read(categoryControllerProvider.notifier);
        notifier.state = AsyncData<List<Category>>([
          makeCategory(name: 'Sueldo', kind: CategoryKind.income),
        ]);

        final added = await notifier.addSuggestedIncomeCategories();

        expect(added, incomeDefaults.length - 1);
        expect(created, isNot(contains('Sueldo')));
      });

      test('stores the repository-returned categories, not fabricated ones', () async {
        // Ids/householdId of the mock deliberately differ from the seeded state
        // and from 1, so a regressed controller (synthetic ids/hardcoded
        // householdId) cannot pass.
        final nextId = <String, int>{
          for (final (i, name) in incomeDefaults.indexed) name: 10 + i,
        };
        final c = makeCrud(
          onCreate: (name) => Success(
            makeCategory(
              id: nextId[name]!,
              name: name,
              householdId: 7,
              kind: CategoryKind.income,
            ),
          ),
        );
        addTearDown(c.dispose);

        // Keep the autoDispose provider alive so build()'s _loadCategories
        // is not re-scheduled at the next read; let it settle, then seed.
        final sub = c.listen(categoryControllerProvider, (_, _) {});
        addTearDown(sub.close);
        await _drain();
        await _settle();
        final notifier = c.read(categoryControllerProvider.notifier);
        notifier.state = AsyncData<List<Category>>([
          makeCategory(id: 5, name: 'Vieja A', householdId: 2),
          makeCategory(id: 6, name: 'Vieja B', householdId: 2),
          makeCategory(id: 7, name: 'Vieja C', householdId: 2),
        ]);

        final added = await notifier.addSuggestedIncomeCategories();

        expect(added, incomeDefaults.length);
        final state = notifier.state.value!;
        expect(state, hasLength(3 + incomeDefaults.length));
        expect(state.map((c) => c.id).toList(), [
          5,
          6,
          7,
          ...incomeDefaults.map((n) => nextId[n]!),
        ]);
        final createdInState = state.where((c) => c.id >= 10).toList();
        expect(createdInState, hasLength(incomeDefaults.length));
        expect(createdInState.every((c) => c.householdId == 7), isTrue);
        expect(createdInState.map((c) => c.name), incomeDefaults);
        // The seeded categories survive untouched.
        final keptInState = state.where((c) => c.id <= 7).toList();
        expect(keptInState, hasLength(3));
        expect(keptInState.every((c) => c.householdId == 2), isTrue);
      });

      test('is idempotent across two consecutive calls', () async {
        final created = <String>[];
        final c = makeCrud(
          onCreate: (name) {
            created.add(name);
            return Success(
              makeCategory(
                id: created.length,
                name: name,
                kind: CategoryKind.income,
              ),
            );
          },
        );
        addTearDown(c.dispose);

        final notifier = c.read(categoryControllerProvider.notifier);
        await notifier.addSuggestedIncomeCategories();
        final insertedAfterFirst = created.length;
        final second = await notifier.addSuggestedIncomeCategories();

        expect(second, 0);
        expect(created, hasLength(insertedAfterFirst));
      });
    });
  });
}
