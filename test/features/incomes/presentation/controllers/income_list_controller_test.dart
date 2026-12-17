import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/provider/categories_provider.dart';
import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/data/repositories/income_repository_impl.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_list_controller.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:biyuya/src/features/reports/provider/report_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

class MockIncomeRepository extends Mock implements IncomeRepositoryImpl;

/// In-memory [PendingIncomeStore] — never touches SharedPreferences.
class FakePendingIncomeStore extends PendingIncomeStore {
  new([List<Income> initial = const []]) : _items = [...initial];

  final List<Income> _items;

  @override
  Future<List<Income>> load() async => List.of(_items);

  @override
  Future<void> save(List<Income> pending) async {
    _items
      ..clear()
      ..addAll(pending);
  }

  @override
  Future<void> add(Income expense) async => _items.add(expense);

  @override
  Future<void> remove(String clientId) async =>
      _items.removeWhere((e) => e.clientId == clientId);

  @override
  Future<void> clear() async => _items.clear();
}

/// Outbox whose `load()` throws: `refresh()` is kicked unawaited, so the seam
/// must expose the failure in `state.error` instead of swallowing it.
class ThrowingPendingIncomeStore extends PendingIncomeStore {
  const new();

  @override
  Future<List<Income>> load() async => throw const FormatException('corrupto');
}

/// Income controller that reports an open undo window for [id], without
/// scheduling any real timer.
class PendingDeleteIncomeController extends IncomeController {
  new(this.id);

  final int id;

  @override
  AsyncValue<List<Income>> build() => const AsyncData<List<Income>>([]);

  @override
  Set<int> get pendingDeleteIds => {id};
}

/// Recorded arguments of one `getIncomesPage` call.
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

Income income({
  required int id,
  int categoryId = 9,
  DateTime? date,
  String? userUuid,
  String? clientId,
  double amount = 10,
  IncomeSyncStatus syncStatus = IncomeSyncStatus.synced,
}) {
  return Income(
    id: id,
    amount: amount,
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

  late MockIncomeRepository repo;
  late MockReportRepository reportRepo;
  late FakePendingIncomeStore store;
  late List<PageCall> calls;
  late List<Income> serverItems;
  late IncomeFailure? failure;
  late ProviderContainer container;
  late ProviderSubscription<IncomeListState> listListener;

  ProviderContainer createContainer({
    PendingIncomeStore? pendingStore,
    Override? controllerOverride,
  }) {
    return ProviderContainer(
      overrides: [
        incomeRepositoryProvider.overrideWithValue(repo),
        reportRepositoryProvider.overrideWithValue(reportRepo),
        authSessionControllerProvider.overrideWith(
          FakeAuthSessionController.new,
        ),
        pendingIncomeStoreProvider.overrideWithValue(pendingStore ?? store),
        // ReportController resolves categories via categoriesProvider.
        categoriesProvider.overrideWithValue(
          const AsyncData<List<Category>>([]),
        ),
        // Static stream: avoids the reconnect retrySync racing assertions.
        isOnlineProvider.overrideWith((ref) => Stream<bool>.value(false)),
        ?controllerOverride,
      ],
    );
  }

  setUp(() async {
    repo = MockIncomeRepository();
    store = FakePendingIncomeStore();
    calls = [];
    serverItems = [];
    failure = null;

    // Fake server: records every call, applies filters + range like the real
    // Supabase query (eq/gte/lte + order desc + range(offset, offset+limit)).
    when(
      () => repo.getIncomesPage(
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

    // IncomeController auto-load / _reloadMerge default to an empty month.
    when(
      () => repo.getIncomesByMonth(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
      ),
    ).thenAnswer((_) async => const Success([]));

    // Sync flush fails (offline): the pending income stays in the outbox.
    when(
      () => repo.createIncome(
        amount: any(named: 'amount'),
        date: any(named: 'date'),
        householdId: any(named: 'householdId'),
        categoryId: any(named: 'categoryId'),
        userUuid: any(named: 'userUuid'),
        description: any(named: 'description'),
        clientId: any(named: 'clientId'),
      ),
    ).thenAnswer((_) async => const Error(IncomeFailure('offline')));

    // _invalidateDerived() refreshes the report after createIncome; keep the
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
    listListener = container.listen(incomeListControllerProvider, (_, _) {});
    // Let the automatic initial refresh (empty server) settle.
    await settle();
  });

  tearDown(() {
    listListener.close();
    container.dispose();
  });

  /// Refresh against the current [serverItems] and let it settle.
  Future<IncomeListState> refreshInto() async {
    calls.clear();
    await container.read(incomeListControllerProvider.notifier).refresh();
    await settle();
    // ignore: async_return_with_no_await — read() is sync; rule false-positive.
    return container.read(incomeListControllerProvider);
  }

  group('IncomeListController pagination', () {
    test(
      'first full page loads pageSize items, hasMore=true, query args',
      () async {
        serverItems = List.generate(40, (i) => income(id: i + 1));

        final state = await refreshInto();

        expect(state.items, hasLength(IncomeListController.pageSize));
        expect(state.hasMore, isTrue);
        expect(state.isLoadingMore, isFalse);
        expect(state.error, isNull);

        expect(calls, hasLength(1));
        final call = calls.single;
        expect(call.householdId, 1);
        expect(call.limit, IncomeListController.pageSize);
        expect(call.offset, 0);
        expect(call.categoryId, isNull);
        expect(call.startDate, isNull);
        expect(call.endDate, isNull);
        expect(call.userUuid, isNull);
      },
    );

    test('short first page sets hasMore=false', () async {
      serverItems = List.generate(5, (i) => income(id: i + 1));

      final state = await refreshInto();

      expect(state.items, hasLength(5));
      expect(state.hasMore, isFalse);
    });

    test('loadMore appends the next page and stops on a short page', () async {
      serverItems = List.generate(35, (i) => income(id: i + 1));

      final first = await refreshInto();
      expect(first.items, hasLength(IncomeListController.pageSize));
      expect(first.hasMore, isTrue);

      final notifier = container.read(incomeListControllerProvider.notifier);
      await notifier.loadMore();
      await settle();

      final state = container.read(incomeListControllerProvider);
      expect(state.items, hasLength(35));
      expect(state.hasMore, isFalse);
      expect(state.isLoadingMore, isFalse);
      expect(state.items.first.id, 1);
      expect(state.items.last.id, 35);

      expect(calls, hasLength(2));
      expect(calls.last.offset, IncomeListController.pageSize);
      expect(calls.last.limit, IncomeListController.pageSize);
    });

    test('loadMore is a no-op when hasMore=false', () async {
      serverItems = List.generate(3, (i) => income(id: i + 1));

      final state = await refreshInto();
      expect(state.hasMore, isFalse);

      await container.read(incomeListControllerProvider.notifier).loadMore();
      await settle();

      expect(calls, hasLength(1));
      expect(container.read(incomeListControllerProvider).items, hasLength(3));
    });

    test('refresh resets offset to 0 after loadMore', () async {
      serverItems = List.generate(40, (i) => income(id: i + 1));

      await refreshInto();
      final notifier = container.read(incomeListControllerProvider.notifier);
      await notifier.loadMore();
      await settle();
      expect(calls.last.offset, IncomeListController.pageSize);

      await notifier.refresh();
      await settle();

      expect(calls.last.offset, 0);
      final state = container.read(incomeListControllerProvider);
      expect(state.items, hasLength(IncomeListController.pageSize));
      expect(state.hasMore, isTrue);
    });

    test('load failure surfaces error and keeps list empty', () async {
      failure = const IncomeFailure('boom');

      final state = await refreshInto();

      expect(state.error, isA<IncomeFailure>());
      expect(state.items, isEmpty);
    });
  });

  group('IncomeListController filters', () {
    test(
      'setFilters(categoryId) reloads from offset 0 with the filter',
      () async {
        serverItems = [
          for (var i = 1; i <= 40; i++)
            income(id: i, categoryId: i.isEven ? 2 : 1),
        ];

        final initial = await refreshInto();
        expect(initial.items, hasLength(IncomeListController.pageSize));

        await container
            .read(incomeListControllerProvider.notifier)
            .setFilters(categoryId: 2);
        await settle();

        final state = container.read(incomeListControllerProvider);
        expect(state.items, hasLength(20));
        expect(state.items.every((e) => e.categoryId == 2), isTrue);
        expect(calls.last.offset, 0);
        expect(calls.last.categoryId, 2);
      },
    );

    test(
      'setFilters passes date range and userUuid through to the query',
      () async {
        serverItems = [income(id: 1, userUuid: 'user-9')];

        await refreshInto();

        final start = DateTime(2025, 7);
        final end = DateTime(2025, 7, 31, 23, 59, 59);
        await container
            .read(incomeListControllerProvider.notifier)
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
        serverItems = [income(id: 1)];

        await refreshInto();

        final notifier = container.read(incomeListControllerProvider.notifier);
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

  group('IncomeListController hideRow', () {
    test(
      'hideRow removes the row synchronously without touching filters',
      () async {
        serverItems = [income(id: 1), income(id: 2), income(id: 3)];
        await refreshInto();
        final notifier = container.read(incomeListControllerProvider.notifier);
        await notifier.setFilters(
          categoryId: 9,
          startDate: DateTime(2025, 7),
          endDate: DateTime(2025, 7, 31),
        );
        await settle();
        final before = container.read(incomeListControllerProvider);

        notifier.hideRow(2);

        final after = container.read(incomeListControllerProvider);
        expect(after.items.map((e) => e.id), [1, 3]);
        expect(after.categoryId, before.categoryId);
        expect(after.startDate, before.startDate);
        expect(after.endDate, before.endDate);
        expect(after.offset, before.offset);
        expect(after.hasMore, before.hasMore);
      },
    );

    test(
      'restoreRow reinserts the row sorted by date desc, no duplicates',
      () async {
        serverItems = [
          income(id: 1, date: DateTime(2025, 7, 10)),
          income(id: 2, date: DateTime(2025, 7, 12)),
        ];
        await refreshInto();

        container.read(incomeListControllerProvider.notifier).hideRow(2);
        expect(
          container.read(incomeListControllerProvider).items.map((e) => e.id),
          [1],
        );

        final restored = income(id: 2, date: DateTime(2025, 7, 12));
        container.read(incomeListControllerProvider.notifier)
          ..restoreRow(restored)
          // Idempotente: restaurar el mismo id no lo duplica.
          ..restoreRow(restored);
        expect(
          container.read(incomeListControllerProvider).items.map((e) => e.id),
          [2, 1],
        );
      },
    );

    test('deleteIncome hides the list row even when state lacks it', () async {
      serverItems = [income(id: 1), income(id: 2)];
      await refreshInto();
      container.listen(incomeControllerProvider, (_, _) {});
      await settle();
      expect(container.read(incomeControllerProvider).value, isEmpty);

      final ok = await container
          .read(incomeControllerProvider.notifier)
          .deleteIncome(id: 1);

      expect(ok, isTrue);
      expect(
        container.read(incomeListControllerProvider).items.map((e) => e.id),
        [2],
      );
    });
  });

  group('IncomeController preserves list filters', () {
    test('delete, undo and create keep range/category/offset', () async {
      serverItems = [income(id: 1), income(id: 2)];
      final listNotifier = container.read(
        incomeListControllerProvider.notifier,
      );
      await listNotifier.setFilters(
        categoryId: 9,
        startDate: DateTime(2025, 7),
        endDate: DateTime(2025, 7, 31),
      );
      await settle();

      container.listen(incomeControllerProvider, (_, _) {});
      await settle();
      final incomeNotifier = container.read(incomeControllerProvider.notifier)
        ..state = AsyncData<List<Income>>([
          income(id: 1, date: DateTime(2025, 7, 10)),
        ]);

      void expectFiltersPreserved() {
        final state = container.read(incomeListControllerProvider);
        expect(state.categoryId, 9);
        expect(state.startDate, DateTime(2025, 7));
        expect(state.endDate, DateTime(2025, 7, 31));
        expect(calls.last.categoryId, 9);
        expect(calls.last.startDate, DateTime(2025, 7));
        expect(calls.last.endDate, DateTime(2025, 7, 31));
        expect(calls.last.offset, 0);
      }

      await incomeNotifier.deleteIncome(id: 1);
      await settle();
      expectFiltersPreserved();

      await incomeNotifier.undoDelete(1);
      await settle();
      expectFiltersPreserved();

      final created = await incomeNotifier.createIncome(
        amount: 42,
        date: DateTime(2025, 7, 20),
        categoryId: 9,
      );
      expect(created, isTrue);
      await settle();
      expectFiltersPreserved();
    });
  });

  group('IncomeListController pending outbox', () {
    test('pending incomes are prepended and deduped by clientId', () async {
      final pending = income(
        id: -1,
        clientId: 'c1',
        syncStatus: IncomeSyncStatus.pending,
      );
      await store.add(pending);
      // Server already holds the synced row for the same clientId.
      serverItems = [
        income(id: 100, clientId: 'c1'),
        for (var i = 2; i <= 31; i++) income(id: i),
      ];

      final state = await refreshInto();

      // 30 page rows - 1 duplicate + 1 pending prepended.
      expect(state.items, hasLength(30));
      expect(state.items.first.clientId, 'c1');
      expect(state.items.first.id, -1);
      expect(state.items.where((e) => e.clientId == 'c1'), hasLength(1));
      expect(state.hasMore, isTrue);
    });

    test('refresh excludes a row whose undo window is still open', () async {
      listListener.close();
      container.dispose();
      container = createContainer(
        controllerOverride: incomeControllerProvider.overrideWith(
          () => PendingDeleteIncomeController(2),
        ),
      );
      listListener = container.listen(incomeListControllerProvider, (_, _) {});
      final incomeSub = container.listen(incomeControllerProvider, (_, _) {});
      addTearDown(incomeSub.close);
      await settle();

      serverItems = [income(id: 1), income(id: 2)];

      final state = await refreshInto();

      // Server still returns row 2 (commit deferred), but the pending id is
      // filtered so it cannot reappear during the undo window.
      expect(state.items.map((e) => e.id), [1]);
    });

    test(
      'a throwing outbox surfaces in state.error instead of being swallowed',
      () async {
        listListener.close();
        container.dispose();
        container = createContainer(
          pendingStore: const ThrowingPendingIncomeStore(),
        );
        listListener = container.listen(
          incomeListControllerProvider,
          (_, _) {},
        );
        await settle();

        expect(
          container.read(incomeListControllerProvider).error,
          isA<FormatException>(),
        );
      },
    );
  });

  group('IncomeController.createIncome refreshes the list', () {
    test('pending income shows up after createIncome', () async {
      // Keep the autoDispose income controller alive while it submits.
      container.listen(incomeControllerProvider, (_, _) {});
      final created = await container
          .read(incomeControllerProvider.notifier)
          .createIncome(
            amount: 42.5,
            date: DateTime(2025, 7, 20),
            categoryId: 2,
            description: 'Café',
          );
      expect(created, isTrue);
      await settle();

      // The invalidate rebuilds the list, which fetches page 0 and merges the
      // outbox.
      final state = container.read(incomeListControllerProvider);
      expect(state.items, hasLength(1));
      final item = state.items.single;
      expect(item.amount, 42.5);
      expect(item.categoryId, 2);
      expect(item.description, 'Café');
      expect(item.syncStatus, IncomeSyncStatus.pending);
      expect(item.clientId, isNotNull);
      expect(item.householdId, 1);
      expect(item.userUuid, 'test-user-id');
    });
  });

  group('IncomeListController filter reset on invalidate', () {
    test(
      'fresh build() after invalidate queries with default filters',
      () async {
        serverItems = List.generate(5, (i) => income(id: i + 1));

        final first = await refreshInto();
        expect(first.items, hasLength(5));
        expect(calls.single.categoryId, isNull);

        // Load a filter set into the surviving notifier instance.
        await container
            .read(incomeListControllerProvider.notifier)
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

        // Rebuild: build() returns a fresh default state.
        calls.clear();
        container.invalidate(incomeListControllerProvider);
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
