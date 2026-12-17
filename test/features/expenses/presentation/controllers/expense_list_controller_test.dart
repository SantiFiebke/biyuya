import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/presentation/controllers/category_controller.dart';
import 'package:biyuya/src/features/expenses/data/local/pending_expense_store.dart';
import 'package:biyuya/src/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_controller.dart';
import 'package:biyuya/src/features/expenses/presentation/controllers/expense_list_controller.dart';
import 'package:biyuya/src/features/expenses/provider/expense_repository_provider.dart';
import 'package:biyuya/src/features/expenses/provider/expense_sync_providers.dart';
import 'package:biyuya/src/features/reports/provider/report_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/test_helpers.dart';

class MockExpenseRepository extends Mock implements ExpenseRepositoryImpl;

/// In-memory [PendingExpenseStore] — never touches SharedPreferences.
class FakePendingExpenseStore extends PendingExpenseStore {
  new([List<Expense> initial = const []]) : _items = [...initial];

  final List<Expense> _items;

  @override
  Future<List<Expense>> load() async => List.of(_items);

  @override
  Future<void> save(List<Expense> pending) async {
    _items
      ..clear()
      ..addAll(pending);
  }

  @override
  Future<void> add(Expense expense) async => _items.add(expense);

  @override
  Future<void> remove(String clientId) async =>
      _items.removeWhere((e) => e.clientId == clientId);

  @override
  Future<void> clear() async => _items.clear();
}

/// Real deferred-delete logic with a window short enough to await in tests.
class ShortUndoExpenseController extends ExpenseController {
  @override
  Duration get undoWindow => const Duration(milliseconds: 30);
}

/// Recorded arguments of one `getExpensesPage` call.
class PageCall {
  const new({
    required this.householdId,
    required this.limit,
    required this.offset,
    this.categoryId,
    this.startDate,
    this.endDate,
    this.userUuid,
  });

  final int householdId;
  final int limit;
  final int offset;
  final int? categoryId;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? userUuid;
}

Expense expense({
  required int id,
  int categoryId = 1,
  DateTime? date,
  String? userUuid,
  String? clientId,
  ExpenseSyncStatus syncStatus = ExpenseSyncStatus.synced,
}) {
  return Expense(
    id: id,
    amount: 10,
    date: date ?? DateTime(2025, 7, (id % 28) + 1),
    householdId: 1,
    categoryId: categoryId,
    userUuid: userUuid,
    clientId: clientId,
    createdAt: DateTime(2025, 7),
    syncStatus: syncStatus,
  );
}

/// Gives the repo round-trips (all `async`) a couple of event-loop turns.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockExpenseRepository repo;
  late MockReportRepository reportRepo;
  late FakePendingExpenseStore store;
  late List<PageCall> calls;
  late List<Expense> serverItems;
  late ExpenseFailure? failure;
  late ProviderContainer container;
  late ProviderSubscription<ExpenseListState> listListener;

  ProviderContainer createContainer({
    ExpenseController Function()? expenseControllerFactory,
  }) {
    return ProviderContainer(
      overrides: [
        expenseRepositoryProvider.overrideWithValue(repo),
        reportRepositoryProvider.overrideWithValue(reportRepo),
        authSessionControllerProvider.overrideWith(
          FakeAuthSessionController.new,
        ),
        pendingExpenseStoreProvider.overrideWithValue(store),
        // _emitExpenses reads categories for the featured chips.
        categoryControllerProvider.overrideWithValue(
          AsyncData([
            makeCategory(name: 'Food'),
            makeCategory(id: 2, name: 'Transport'),
          ]),
        ),
        // Static stream: avoids the reconnect retrySync racing assertions.
        isOnlineProvider.overrideWith((ref) => Stream<bool>.value(false)),
        if (expenseControllerFactory != null)
          expenseControllerProvider.overrideWith(expenseControllerFactory),
      ],
    );
  }

  /// Container with the deferred-delete controller on a 30ms window.
  Future<void> recreateWithShortUndo() async {
    listListener.close();
    container.dispose();
    container = createContainer(
      expenseControllerFactory: ShortUndoExpenseController.new,
    );
    listListener = container.listen(expenseListControllerProvider, (_, _) {});
    await settle();
  }

  setUp(() async {
    repo = MockExpenseRepository();
    store = FakePendingExpenseStore();
    calls = [];
    serverItems = [];
    failure = null;

    // Fake server: records every call, applies filters + range like the real
    // Supabase query (eq/gte/lte + order desc + range(offset, offset+limit)).
    when(
      () => repo.getExpensesPage(
        householdId: any(named: 'householdId'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        categoryId: any(named: 'categoryId'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        userUuid: any(named: 'userUuid'),
      ),
    ).thenAnswer((invocation) async {
      final args = invocation.namedArguments;
      final call = PageCall(
        householdId: args[#householdId] as int,
        limit: args[#limit] as int,
        offset: args[#offset] as int,
        categoryId: args[#categoryId] as int?,
        startDate: args[#startDate] as DateTime?,
        endDate: args[#endDate] as DateTime?,
        userUuid: args[#userUuid] as String?,
      );
      calls.add(call);

      final error = failure;
      if (error != null) {
        return Error(error);
      }

      final filtered = serverItems.where((e) {
        if (call.categoryId != null && e.categoryId != call.categoryId) {
          return false;
        }
        if (call.userUuid != null && e.userUuid != call.userUuid) {
          return false;
        }
        if (call.startDate != null && e.date.isBefore(call.startDate!)) {
          return false;
        }
        if (call.endDate != null && e.date.isAfter(call.endDate!)) {
          return false;
        }
        return true;
      }).toList();
      return Success(filtered.skip(call.offset).take(call.limit).toList());
    });

    // ExpenseController auto-load / _reloadMerge default to an empty month.
    when(
      () => repo.getExpensesByMonth(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
      ),
    ).thenAnswer((_) async => const Success([]));

    // Sync flush fails (offline): the pending expense stays in the outbox.
    when(
      () => repo.createExpense(
        amount: any(named: 'amount'),
        date: any(named: 'date'),
        householdId: any(named: 'householdId'),
        categoryId: any(named: 'categoryId'),
        userUuid: any(named: 'userUuid'),
        description: any(named: 'description'),
        clientId: any(named: 'clientId'),
      ),
    ).thenAnswer((_) async => const Error(ExpenseFailure('offline')));

    // _emitExpenses writes the native widget total via SharedPreferences.
    SharedPreferences.setMockInitialValues({});

    // _invalidateDerived() refreshes the report after createExpense; keep the
    // real Supabase-backed report repository out.
    reportRepo = MockReportRepository();
    when(
      () => reportRepo.getMonthlyReport(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
        categories: any(named: 'categories'),
      ),
    ).thenAnswer((_) async => Success(makeReport()));

    container = createContainer();

    // Keep the autoDispose list controller alive across async chains.
    listListener = container.listen(expenseListControllerProvider, (_, _) {});
    // Let the automatic initial refresh (empty server) settle, so tests start
    // from a clean call log and state.
    await settle();
  });

  tearDown(() {
    listListener.close();
    container.dispose();
  });

  /// Refresh against the current [serverItems] and let it settle.
  Future<ExpenseListState> refreshInto() async {
    calls.clear();
    await container.read(expenseListControllerProvider.notifier).refresh();
    await settle();
    // ignore: async_return_with_no_await — read() is sync; rule false-positive.
    return container.read(expenseListControllerProvider);
  }

  group('ExpenseListController pagination', () {
    test(
      'first full page loads pageSize items, hasMore=true, query args',
      () async {
        serverItems = List.generate(40, (i) => expense(id: i + 1));

        final state = await refreshInto();

        expect(state.items, hasLength(ExpenseListController.pageSize));
        expect(state.hasMore, isTrue);
        expect(state.isLoadingMore, isFalse);
        expect(state.error, isNull);
        expect(state.hasLoadedOnce, isTrue);

        expect(calls, hasLength(1));
        final call = calls.single;
        expect(call.householdId, 1);
        expect(call.limit, ExpenseListController.pageSize);
        expect(call.offset, 0);
        expect(call.categoryId, isNull);
        expect(call.startDate, isNull);
        expect(call.endDate, isNull);
        expect(call.userUuid, isNull);
      },
    );

    test('short first page sets hasMore=false', () async {
      serverItems = List.generate(5, (i) => expense(id: i + 1));

      final state = await refreshInto();

      expect(state.items, hasLength(5));
      expect(state.hasMore, isFalse);
    });

    test('loadMore appends the next page and stops on a short page', () async {
      serverItems = List.generate(35, (i) => expense(id: i + 1));

      final first = await refreshInto();
      expect(first.items, hasLength(ExpenseListController.pageSize));
      expect(first.hasMore, isTrue);

      final notifier = container.read(expenseListControllerProvider.notifier);
      await notifier.loadMore();
      await settle();

      final state = container.read(expenseListControllerProvider);
      expect(state.items, hasLength(35));
      expect(state.hasMore, isFalse);
      expect(state.isLoadingMore, isFalse);
      expect(state.items.first.id, 1);
      expect(state.items.last.id, 35);

      // One call from refreshInto + one from loadMore.
      expect(calls, hasLength(2));
      expect(calls.last.offset, ExpenseListController.pageSize);
      expect(calls.last.limit, ExpenseListController.pageSize);
    });

    test('loadMore is a no-op when hasMore=false', () async {
      serverItems = List.generate(3, (i) => expense(id: i + 1));

      final state = await refreshInto();
      expect(state.hasMore, isFalse);

      await container.read(expenseListControllerProvider.notifier).loadMore();
      await settle();

      // loadMore added no query on top of refreshInto's single call.
      expect(calls, hasLength(1));
      expect(container.read(expenseListControllerProvider).items, hasLength(3));
    });

    test('refresh resets offset to 0 after loadMore', () async {
      serverItems = List.generate(40, (i) => expense(id: i + 1));

      await refreshInto();
      final notifier = container.read(expenseListControllerProvider.notifier);
      await notifier.loadMore();
      await settle();
      expect(calls.last.offset, ExpenseListController.pageSize);

      await notifier.refresh();
      await settle();

      expect(calls.last.offset, 0);
      final state = container.read(expenseListControllerProvider);
      expect(state.items, hasLength(ExpenseListController.pageSize));
      expect(state.hasMore, isTrue);
    });

    test('load failure surfaces error and keeps list empty', () async {
      failure = const ExpenseFailure('boom');

      final state = await refreshInto();

      expect(state.error, isA<ExpenseFailure>());
      expect(state.items, isEmpty);
      expect(state.hasLoadedOnce, isTrue);
    });

    test('hasLoadedOnce stays false during initial load, true after refresh', () async {
      // Force a rebuild: build() returns the fresh state (hasLoadedOnce false)
      // and schedules the first refresh as a microtask.
      container.invalidate(expenseListControllerProvider);
      final initial = container.read(expenseListControllerProvider);
      expect(initial.hasLoadedOnce, isFalse);

      await settle();

      final loaded = container.read(expenseListControllerProvider);
      expect(loaded.hasLoadedOnce, isTrue);
    });
  });

  group('ExpenseListController filters', () {
    test('setFilters(categoryId) reloads from offset 0 with the '
        'filter', () async {
      serverItems = [
        for (var i = 1; i <= 40; i++)
          expense(id: i, categoryId: i.isEven ? 2 : 1),
      ];

      final initial = await refreshInto();
      expect(initial.items, hasLength(ExpenseListController.pageSize));

      await container
          .read(expenseListControllerProvider.notifier)
          .setFilters(categoryId: 2);
      await settle();

      final state = container.read(expenseListControllerProvider);
      expect(state.items, hasLength(20));
      expect(state.items.every((e) => e.categoryId == 2), isTrue);
      expect(calls.last.offset, 0);
      expect(calls.last.categoryId, 2);
    });

    test(
      'setFilters passes date range and userUuid through to the query',
      () async {
        serverItems = [expense(id: 1, userUuid: 'user-9')];

        await refreshInto();

        final start = DateTime(2025, 7);
        final end = DateTime(2025, 7, 31, 23, 59, 59);
        await container
            .read(expenseListControllerProvider.notifier)
            .setFilters(startDate: start, endDate: end, userUuid: 'user-9');
        await settle();

        final call = calls.last;
        expect(call.startDate, start);
        expect(call.endDate, end);
        expect(call.userUuid, 'user-9');
        expect(call.offset, 0);
      },
    );

    test(
      'clearFilters removes category, dates and user from the query',
      () async {
        serverItems = [expense(id: 1)];

        await refreshInto();

        final notifier = container.read(expenseListControllerProvider.notifier);
        await notifier.setFilters(categoryId: 2, userUuid: 'u');
        await settle();
        await notifier.clearFilters();
        await settle();

        final call = calls.last;
        expect(call.categoryId, isNull);
        expect(call.startDate, isNull);
        expect(call.endDate, isNull);
        expect(call.userUuid, isNull);
        expect(call.offset, 0);
      },
    );
  });

  group('ExpenseListController pending outbox', () {
    test('pending expenses are prepended and deduped by clientId', () async {
      final pending = expense(
        id: -1,
        clientId: 'c1',
        syncStatus: ExpenseSyncStatus.pending,
      );
      await store.add(pending);
      // Server already holds the synced row for the same clientId.
      serverItems = [
        expense(id: 100, clientId: 'c1'),
        for (var i = 2; i <= 31; i++) expense(id: i),
      ];

      final state = await refreshInto();

      // 30 page rows - 1 duplicate + 1 pending prepended.
      expect(state.items, hasLength(30));
      expect(state.items.first.clientId, 'c1');
      expect(state.items.first.id, -1);
      expect(state.items.where((e) => e.clientId == 'c1'), hasLength(1));
      expect(state.hasMore, isTrue);
    });
  });

  group('ExpenseListController filter preservation (TEST-001)', () {
    test('updateExpense refreshes the list with the active filters', () async {
      serverItems = [
        expense(id: 1, userUuid: 'user-1', date: DateTime(2025, 7, 5)),
        expense(
          id: 2,
          categoryId: 2,
          userUuid: 'user-1',
          date: DateTime(2025, 7, 10),
        ),
        expense(
          id: 3,
          categoryId: 2,
          userUuid: 'user-2',
          date: DateTime(2025, 7, 15),
        ),
      ];
      final start = DateTime(2025, 7);
      final end = DateTime(2025, 7, 31, 23, 59, 59);

      final notifier = container.read(expenseListControllerProvider.notifier);
      await notifier.setFilters(
        categoryId: 2,
        startDate: start,
        endDate: end,
        userUuid: 'user-1',
      );
      await settle();
      expect(calls.last.categoryId, 2);
      expect(calls.last.startDate, start);
      expect(calls.last.endDate, end);
      expect(calls.last.userUuid, 'user-1');

      when(
        () => repo.updateExpense(
          id: any(named: 'id'),
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          categoryId: any(named: 'categoryId'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => Success(
          expense(
            id: 2,
            categoryId: 2,
            userUuid: 'user-1',
            date: DateTime(2025, 7, 10),
          ),
        ),
      );

      container.listen(expenseControllerProvider, (_, _) {});
      calls.clear();
      final ok = await container
          .read(expenseControllerProvider.notifier)
          .updateExpense(
            id: 2,
            amount: 99,
            date: DateTime(2025, 7, 10),
            categoryId: 2,
          );
      expect(ok, isTrue);
      await settle();

      // The controller refreshed the existing list controller instead of
      // invalidating it, so the user's filters survive.
      final state = container.read(expenseListControllerProvider);
      expect(state.categoryId, 2);
      expect(state.startDate, start);
      expect(state.endDate, end);
      expect(state.userUuid, 'user-1');

      expect(calls, isNotEmpty);
      final call = calls.last;
      expect(call.categoryId, 2);
      expect(call.startDate, start);
      expect(call.endDate, end);
      expect(call.userUuid, 'user-1');
      expect(call.offset, 0);
      expect(call.limit, ExpenseListController.pageSize);
    });

    test('deleteExpense refreshes the list with the active filters', () async {
      serverItems = [
        expense(id: 1, userUuid: 'user-1', date: DateTime(2025, 7, 5)),
        expense(
          id: 2,
          categoryId: 2,
          userUuid: 'user-1',
          date: DateTime(2025, 7, 10),
        ),
        expense(
          id: 3,
          categoryId: 2,
          userUuid: 'user-2',
          date: DateTime(2025, 7, 15),
        ),
      ];
      final start = DateTime(2025, 7);
      final end = DateTime(2025, 7, 31, 23, 59, 59);

      final notifier = container.read(expenseListControllerProvider.notifier);
      await notifier.setFilters(
        categoryId: 2,
        startDate: start,
        endDate: end,
        userUuid: 'user-1',
      );
      await settle();

      when(() => repo.deleteExpense(id: any(named: 'id')))
          .thenAnswer((invocation) async {
            final id = invocation.namedArguments[#id] as int;
            serverItems.removeWhere((e) => e.id == id);
            return const Success(null);
          });

      container.listen(expenseControllerProvider, (_, _) {});
      // Seed the controller so the row exists to hide: deleteExpense is a no-op
      // for ids missing from its state and would not refresh the list.
      container
          .read(expenseControllerProvider.notifier)
          .state = AsyncData<List<Expense>>([
        expense(
          id: 2,
          categoryId: 2,
          userUuid: 'user-1',
          date: DateTime(2025, 7, 10),
        ),
      ]);
      calls.clear();
      final ok = await container
          .read(expenseControllerProvider.notifier)
          .deleteExpense(id: 2);
      expect(ok, isTrue);
      await settle();

      final state = container.read(expenseListControllerProvider);
      expect(state.categoryId, 2);
      expect(state.startDate, start);
      expect(state.endDate, end);
      expect(state.userUuid, 'user-1');

      expect(calls, isNotEmpty);
      final call = calls.last;
      expect(call.categoryId, 2);
      expect(call.startDate, start);
      expect(call.endDate, end);
      expect(call.userUuid, 'user-1');
      expect(call.offset, 0);
      expect(call.limit, ExpenseListController.pageSize);
    });
  });

  group('ExpenseListController hide/restore rows', () {
    test(
      'hideRow removes the row synchronously without touching filters',
      () async {
        serverItems = [expense(id: 1), expense(id: 2), expense(id: 3)];
        await refreshInto();
        final notifier = container.read(expenseListControllerProvider.notifier);
        await notifier.setFilters(
          categoryId: 1,
          startDate: DateTime(2025, 7),
          endDate: DateTime(2025, 7, 31),
        );
        await settle();
        final before = container.read(expenseListControllerProvider);

        notifier.hideRow(2);

        final after = container.read(expenseListControllerProvider);
        expect(after.items.map((e) => e.id), [1, 3]);
        expect(after.categoryId, before.categoryId);
        expect(after.startDate, before.startDate);
        expect(after.endDate, before.endDate);
        expect(after.offset, before.offset);
        expect(after.hasMore, before.hasMore);
      },
    );

    test('restoreRow reinserts the row in date-descending order', () async {
      serverItems = [expense(id: 1), expense(id: 3)];
      await refreshInto();
      container
          .read(expenseListControllerProvider.notifier)
          .restoreRow(expense(id: 2));

      final state = container.read(expenseListControllerProvider);
      expect(state.items.map((e) => e.id), [3, 2, 1]);
    });

    test('deleteExpense without a state row hides it and commits by id after the window', () async {
      serverItems = [expense(id: 1), expense(id: 2)];
      await recreateWithShortUndo();
      await refreshInto();
      when(() => repo.deleteExpense(id: 1)).thenAnswer((_) async {
        serverItems.removeWhere((e) => e.id == 1);
        return const Success(null);
      });
      container.listen(expenseControllerProvider, (_, _) {});
      await settle();
      expect(
        container.read(expenseControllerProvider).value,
        isEmpty,
        reason: 'month load returns no rows in this fixture',
      );

      final notifier = container.read(expenseControllerProvider.notifier);
      final ok = await notifier.deleteExpense(id: 1);

      expect(ok, isTrue);
      expect(notifier.pendingDeleteIds, {1});
      expect(
        container.read(expenseListControllerProvider).items.map((e) => e.id),
        [2],
      );
      verifyNever(() => repo.deleteExpense(id: any(named: 'id')));

      await Future<void>.delayed(const Duration(milliseconds: 300));
      await settle();

      verify(() => repo.deleteExpense(id: 1)).called(1);
      expect(notifier.pendingDeleteIds, isEmpty);
      expect(
        container.read(expenseListControllerProvider).items.map((e) => e.id),
        [2],
      );
    });

    test(
      'undoDelete without a snapshot cancels the commit and refreshes the row',
      () async {
        serverItems = [expense(id: 1), expense(id: 2)];
        await recreateWithShortUndo();
        await refreshInto();
        container.listen(expenseControllerProvider, (_, _) {});
        await settle();

        final notifier = container.read(expenseControllerProvider.notifier);
        await notifier.deleteExpense(id: 1);
        expect(
          container.read(expenseListControllerProvider).items.map((e) => e.id),
          [2],
        );

        notifier.undoDelete(1);
        await settle();

        expect(notifier.pendingDeleteIds, isEmpty);
        expect(
          container.read(expenseListControllerProvider).items.map((e) => e.id),
          [1, 2],
        );

        await Future<void>.delayed(const Duration(milliseconds: 300));
        verifyNever(() => repo.deleteExpense(id: any(named: 'id')));
      },
    );

    test(
      'failed commit without a snapshot keeps AsyncData and refreshes the row',
      () async {
        serverItems = [expense(id: 1), expense(id: 2)];
        await recreateWithShortUndo();
        await refreshInto();
        when(() => repo.deleteExpense(id: 1)).thenAnswer(
          (_) async =>
              const Error<void, ExpenseFailure>(ExpenseFailure('offline')),
        );
        container.listen(expenseControllerProvider, (_, _) {});
        await settle();

        final notifier = container.read(expenseControllerProvider.notifier);
        await notifier.deleteExpense(id: 1);
        expect(
          container.read(expenseListControllerProvider).items.map((e) => e.id),
          [2],
        );

        await Future<void>.delayed(const Duration(milliseconds: 300));
        await settle();

        verify(() => repo.deleteExpense(id: 1)).called(1);
        final state = container.read(expenseControllerProvider);
        expect(state.hasError, isFalse);
        expect(state.hasValue, isTrue);
        expect(
          container.read(expenseListControllerProvider).items.map((e) => e.id),
          [1, 2],
        );
      },
    );
  });

  group('ExpenseListController pending delete filtering', () {
    test('refresh excludes rows with an open undo window', () async {
      serverItems = [expense(id: 1), expense(id: 2)];

      container.listen(expenseControllerProvider, (_, _) {});
      await settle();
      when(() => repo.deleteExpense(id: any(named: 'id')))
          .thenAnswer((_) async => const Success(null));
      container.read(expenseControllerProvider.notifier).state =
          AsyncData<List<Expense>>([expense(id: 1), expense(id: 2)]);

      await container
          .read(expenseControllerProvider.notifier)
          .deleteExpense(id: 1);

      final state = await refreshInto();

      // The server still returns row 1 (commit is deferred), but the pending
      // id is filtered so the row cannot reappear during the undo window.
      expect(state.items.map((e) => e.id), [2]);
    });
  });

  group('ExpenseController.createExpense refreshes the list (TEST-001)', () {
    // Regression: creating an expense did not invalidate
    // expenseListControllerProvider, so the list view stayed stale.
    test('pending expense shows up after createExpense', () async {
      // Keep the autoDispose expense controller alive while it submits.
      container.listen(expenseControllerProvider, (_, _) {});
      final created = await container
          .read(expenseControllerProvider.notifier)
          .createExpense(
            amount: 42.5,
            date: DateTime(2025, 7, 20),
            categoryId: 2,
            description: 'Café',
          );
      expect(created, isTrue);
      await settle();

      // The controller refreshes the existing list controller (preserving
      // filters/pagination); page 0 re-merges the outbox.
      final state = container.read(expenseListControllerProvider);
      expect(state.items, hasLength(1));
      final item = state.items.single;
      expect(item.amount, 42.5);
      expect(item.categoryId, 2);
      expect(item.description, 'Café');
      expect(item.syncStatus, ExpenseSyncStatus.pending);
      expect(item.clientId, isNotNull);
      expect(item.householdId, 1);
      expect(item.userUuid, 'test-user-id');
    });
  });

  group('ExpenseListController filter reset on invalidate (TEST-002)', () {
    // Regression: the notifier instance survives invalidate, so build() must
    // reset the filter fields. refresh() alone never clears them — if the
    // build() reset goes away, stale account filters leak into the next
    // session's query.
    test(
      'fresh build() after invalidate queries with default filters',
      () async {
        serverItems = List.generate(5, (i) => expense(id: i + 1));

        final first = await refreshInto();
        expect(first.items, hasLength(5));
        expect(calls.single.categoryId, isNull);

        // Load a filter set into the surviving notifier instance.
        await container
            .read(expenseListControllerProvider.notifier)
            .setFilters(
              categoryId: 7,
              startDate: DateTime(2025, 7),
              endDate: DateTime(2025, 7, 31),
              userUuid: 'other-user',
            );
        await settle();
        final filtered = calls.last;
        expect(filtered.categoryId, 7);
        expect(filtered.userUuid, 'other-user');
        expect(filtered.startDate, isNotNull);
        expect(filtered.endDate, isNotNull);

        // Same trigger the signOut/_resetSessionState path uses. The keep-alive
        // listener rebuilds eagerly with default filters.
        calls.clear();
        container.invalidate(expenseListControllerProvider);
        await settle();

        expect(
          calls,
          hasLength(1),
          reason: 'rebuild should refresh page 0 exactly once',
        );
        final fresh = calls.single;
        expect(fresh.categoryId, isNull, reason: 'stale categoryId leaked');
        expect(fresh.startDate, isNull, reason: 'stale startDate leaked');
        expect(fresh.endDate, isNull, reason: 'stale endDate leaked');
        expect(fresh.userUuid, isNull, reason: 'stale userUuid leaked');
        expect(fresh.offset, 0, reason: 'pagination not reset');
      },
    );
  });
}
