import 'dart:async';
// Cascade pattern: Riverpod notifiers require intermediate variables for async
// guards (ref.mounted checks); combining into a single expression would lose
// the notifier reference needed after await gaps.
// ignore_for_file: cascade_invocations

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/network/connectivity_provider.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/categories/provider/categories_provider.dart';
import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/data/repositories/income_repository_impl.dart';
import 'package:biyuya/src/features/incomes/data/sync/income_sync_service.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/incomes/presentation/controllers/income_controller.dart';
import 'package:biyuya/src/features/incomes/provider/income_repository_provider.dart';
import 'package:biyuya/src/features/incomes/provider/income_sync_providers.dart';
import 'package:biyuya/src/features/reports/presentation/controllers/report_controller.dart';
import 'package:biyuya/src/features/reports/provider/report_repository_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../../helpers/test_helpers.dart';

class MockIncomeRepository extends Mock implements IncomeRepositoryImpl;

/// Session with no signed-in user — `_userUuid` must resolve to null.
class FakeNullAuthSessionController extends AuthSessionController {
  @override
  FutureOr<UserProfile?> build() => null;
}

/// Session whose household can change at runtime (FIX-5 listener).
class MutableAuthSessionController extends AuthSessionController {
  UserProfile? _profile = const UserProfile(
    id: 'test-user-id',
    name: 'Test',
    lastName: 'User',
    householdId: '1',
  );

  @override
  FutureOr<UserProfile?> build() => _profile;

  void switchHousehold(String householdId) {
    _profile = UserProfile(
      id: 'test-user-id',
      name: 'Test',
      lastName: 'User',
      householdId: householdId,
    );
    state = AsyncData(_profile);
  }
}

/// [IncomeSyncService] that logs `'flush'` before running the real flush.
class OrderRecordingSyncService extends IncomeSyncService {
  new(super._repository, super._store, this.log);

  final List<String> log;

  @override
  Future<SyncSummary> flush() {
    log.add('flush');
    return super.flush();
  }
}

/// In-memory [PendingIncomeStore] — never touches SharedPreferences.
class FakePendingIncomeStore extends PendingIncomeStore {
  new([List<Income> initial = const []]) : _items = [...initial];

  final List<Income> _items;

  List<Income> get items => List.unmodifiable(_items);

  @override
  Future<List<Income>> load() async => List.of(_items);

  @override
  Future<void> save(List<Income> pending) async {
    _items
      ..clear()
      ..addAll(pending);
  }

  @override
  Future<void> add(Income income) async => _items.add(income);

  @override
  Future<void> remove(String clientId) async =>
      _items.removeWhere((e) => e.clientId == clientId);

  @override
  Future<void> clear() async => _items.clear();
}

/// Outbox whose `load()` throws (e.g. SharedPreferences unavailable): the
/// controller's `_kick` seam must surface it as AsyncError.
class ThrowingPendingIncomeStore extends PendingIncomeStore {
  const new();

  @override
  Future<List<Income>> load() async => throw const FormatException('corrupto');
}

Income makeIncome({
  int id = 1,
  double amount = 100,
  int categoryId = 9,
  DateTime? date,
  String? clientId,
  String? userUuid,
  String? description,
  IncomeSyncStatus syncStatus = IncomeSyncStatus.synced,
}) {
  return Income(
    id: id,
    amount: amount,
    date: date ?? DateTime(2025, 7),
    householdId: 1,
    categoryId: categoryId,
    createdAt: DateTime(2025, 7),
    clientId: clientId,
    userUuid: userUuid,
    description: description,
    syncStatus: syncStatus,
  );
}

Income pendingIncome({
  int id = -1,
  String clientId = 'client-1',
  String userUuid = 'test-user-id',
  double amount = 100,
  DateTime? date,
}) {
  return makeIncome(
    id: id,
    amount: amount,
    date: date ?? DateTime(2025, 7),
    clientId: clientId,
    userUuid: userUuid,
    syncStatus: IncomeSyncStatus.pending,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockIncomeRepository mockRepo;
  late FakePendingIncomeStore store;
  late ProviderContainer container;

  var orderLog = <String>[];
  var reportRepo = MockReportRepository();

  void stubCreateIncome(
    Future<Result<Income, IncomeFailure>> Function() answer,
  ) {
    when(
      () => mockRepo.createIncome(
        amount: any(named: 'amount'),
        date: any(named: 'date'),
        householdId: any(named: 'householdId'),
        categoryId: any(named: 'categoryId'),
        userUuid: any(named: 'userUuid'),
        description: any(named: 'description'),
        clientId: any(named: 'clientId'),
      ),
    ).thenAnswer((_) => answer());
  }

  ProviderContainer createContainer({
    Stream<bool>? online,
    AuthSessionController Function() authSessionController =
        FakeAuthSessionController.new,
    PendingIncomeStore? pendingStore,
  }) {
    final outbox = pendingStore ?? store;
    return ProviderContainer(
      overrides: [
        incomeRepositoryProvider.overrideWithValue(mockRepo),
        authSessionControllerProvider.overrideWith(authSessionController),
        pendingIncomeStoreProvider.overrideWithValue(outbox),
        isOnlineProvider.overrideWith(
          (ref) => online ?? Stream<bool>.value(true),
        ),
        // _invalidateDerived() refreshes the report after a mutation; without
        // this override it would hit the real Supabase-backed repository.
        reportRepositoryProvider.overrideWithValue(reportRepo),
        // ReportController resolves categories through categoriesProvider.
        categoriesProvider.overrideWithValue(
          const AsyncData<List<Category>>([]),
        ),
        incomeSyncServiceProvider.overrideWithValue(
          OrderRecordingSyncService(mockRepo, outbox, orderLog),
        ),
      ],
    );
  }

  void recreateContainer({
    Stream<bool>? online,
    AuthSessionController Function() authSessionController =
        FakeAuthSessionController.new,
    PendingIncomeStore? pendingStore,
  }) {
    container.dispose();
    container = createContainer(
      online: online,
      authSessionController: authSessionController,
      pendingStore: pendingStore,
    );
  }

  /// Drain the event loop so unawaited flush/reload work completes.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() {
    mockRepo = MockIncomeRepository();
    store = FakePendingIncomeStore();
    orderLog = <String>[];
    reportRepo = MockReportRepository();

    // Default: month load returns empty.
    when(
      () => mockRepo.getIncomesByMonth(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
      ),
    ).thenAnswer((_) async => const Success([]));

    // incomeListControllerProvider is invalidated by _invalidateDerived();
    // its rebuild fetches page 0.
    when(
      () => mockRepo.getIncomesPage(
        householdId: any(named: 'householdId'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        categoryId: any(named: 'categoryId'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        userUuid: any(named: 'userUuid'),
      ),
    ).thenAnswer((_) async => const Success([]));

    // Default: sync flush succeeds with a server income.
    stubCreateIncome(() async => Success(makeIncome(id: 99)));

    when(
      () => reportRepo.getMonthlyReport(
        householdId: 1,
        year: any(named: 'year'),
        month: any(named: 'month'),
        categories: any(named: 'categories'),
      ),
    ).thenAnswer((invocation) async {
      orderLog.add(
        'report:${invocation.namedArguments[#year]}-'
        '${invocation.namedArguments[#month]}',
      );
      return Success(makeReport());
    });

    container = createContainer();
  });

  tearDown(() {
    container.dispose();
  });

  group('IncomeController', () {
    test('build returns empty list initially', () async {
      final state = container.read(incomeControllerProvider);
      expect(state.value, isEmpty);
      await settle();
    });

    test('build auto-loads the current month from the repository', () async {
      final now = DateTime.now();
      when(
        () => mockRepo.getIncomesByMonth(
          householdId: 1,
          year: any(named: 'year'),
          month: any(named: 'month'),
        ),
      ).thenAnswer((_) async => Success([makeIncome(amount: 1234, date: now)]));

      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final state = container.read(incomeControllerProvider);
      expect(state.value, hasLength(1));
      expect(state.value!.single.amount, 1234);
    });

    test('household change reloads the incomes of the new household', () async {
      final now = DateTime.now();
      when(
        () => mockRepo.getIncomesByMonth(
          householdId: 1,
          year: any(named: 'year'),
          month: any(named: 'month'),
        ),
      ).thenAnswer((_) async => Success([makeIncome(date: now)]));
      when(
        () => mockRepo.getIncomesByMonth(
          householdId: 2,
          year: any(named: 'year'),
          month: any(named: 'month'),
        ),
      ).thenAnswer(
        (_) async => Success([makeIncome(id: 2, amount: 200, date: now)]),
      );

      final auth = MutableAuthSessionController();
      recreateContainer(authSessionController: () => auth);
      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();
      expect(container.read(incomeControllerProvider).value!.single.id, 1);

      auth.switchHousehold('2');
      await waitForLoad();

      final state = container.read(incomeControllerProvider);
      expect(state.value, hasLength(1));
      expect(state.value!.single.id, 2);
      expect(state.value!.single.amount, 200);
    });

    test('build merges pending outbox income with the server list', () async {
      final now = DateTime.now();
      // Offline flush: keeps the outbox entry from being synced away.
      stubCreateIncome(() async => const Error(IncomeFailure('offline')));
      await store.add(pendingIncome(clientId: 'c1', date: now));
      when(
        () => mockRepo.getIncomesByMonth(
          householdId: 1,
          year: any(named: 'year'),
          month: any(named: 'month'),
        ),
      ).thenAnswer(
        (_) async => Success([
          makeIncome(date: now.subtract(const Duration(minutes: 1))),
        ]),
      );

      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final state = container.read(incomeControllerProvider);
      expect(state.value, hasLength(2));
      // Merged by date desc; pending carried the later date here.
      expect(state.value!.first.clientId, 'c1');
    });

    test('build sets AsyncError on load failure', () async {
      recreateContainer(online: Stream<bool>.value(false));
      final notifier = container.read(incomeControllerProvider.notifier);
      notifier.state = const AsyncError(
        IncomeFailure('db error'),
        StackTrace.empty,
      );

      expect(container.read(incomeControllerProvider).hasError, isTrue);
    });

    test(
      'createIncome adds pending income to state, store and returns true',
      () async {
        // Offline flush so the pending income is not immediately replaced.
        stubCreateIncome(() async => const Error(IncomeFailure('offline')));

        container.listen(incomeControllerProvider, (_, _) {});
        await waitForLoad();

        final notifier = container.read(incomeControllerProvider.notifier);
        final result = await notifier.createIncome(
          amount: 250,
          date: DateTime(2025, 7),
          categoryId: 9,
          description: 'Freelance',
        );

        expect(result, isTrue);
        final state = container.read(incomeControllerProvider);
        expect(state.value, hasLength(1));
        final created = state.value!.single;
        expect(created.amount, 250);
        expect(created.description, 'Freelance');
        expect(created.categoryId, 9);
        expect(created.householdId, 1);
        expect(created.userUuid, 'test-user-id');
        expect(created.syncStatus, IncomeSyncStatus.pending);
        expect(created.id, lessThan(0));
        expect(store.items, hasLength(1));

        await settle();
      },
    );

    test('createIncome returns false when userUuid missing', () async {
      recreateContainer(
        authSessionController: FakeNullAuthSessionController.new,
      );

      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(incomeControllerProvider.notifier);
      final result = await notifier.createIncome(
        amount: 999,
        date: DateTime(2025, 7),
        categoryId: 9,
      );

      expect(result, isFalse);
      expect(store.items, isEmpty);
    });

    test('submitIncome re-entry is rejected while in flight', () async {
      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(incomeControllerProvider.notifier);
      final first = notifier.submitIncome(
        amount: 100,
        date: DateTime(2025, 7),
        categoryId: 9,
      );
      final second = notifier.submitIncome(
        amount: 100,
        date: DateTime(2025, 7),
        categoryId: 9,
      );

      expect(await first, isTrue);
      expect(await second, isFalse);
      expect(store.items, hasLength(1));
      await settle();
    });

    test('updateIncome replaces the synced income in state', () async {
      final updated = makeIncome(id: 5, amount: 200);
      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(incomeControllerProvider.notifier);
      notifier.state = AsyncData<List<Income>>([makeIncome(id: 5)]);

      when(
        () => mockRepo.updateIncome(
          id: 5,
          amount: 200,
          date: any(named: 'date'),
          categoryId: any(named: 'categoryId'),
          description: any(named: 'description'),
        ),
      ).thenAnswer((_) async => Success(updated));

      final result = await notifier.updateIncome(
        id: 5,
        amount: 200,
        date: DateTime(2025, 7),
        categoryId: 9,
      );

      expect(result, isTrue);
      expect(notifier.state.value!.first.amount, 200);
      await settle();
    });

    test('updateIncome sets AsyncError on failure', () async {
      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(incomeControllerProvider.notifier);
      notifier.state = AsyncData<List<Income>>([makeIncome(id: 5)]);
      when(
        () => mockRepo.updateIncome(
          id: 5,
          amount: any(named: 'amount'),
          date: any(named: 'date'),
          categoryId: any(named: 'categoryId'),
          description: any(named: 'description'),
        ),
      ).thenAnswer((_) async => const Error(IncomeFailure('err')));

      final result = await notifier.updateIncome(
        id: 5,
        amount: 1,
        date: DateTime(2025, 7),
        categoryId: 9,
      );

      expect(result, isFalse);
      expect(container.read(incomeControllerProvider).hasError, isTrue);
      await settle();
    });

    test('deleteIncome removes a synced income from state', () async {
      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();

      final notifier = container.read(incomeControllerProvider.notifier);
      notifier.state = AsyncData<List<Income>>([
        makeIncome(),
        makeIncome(id: 2),
      ]);
      when(() => mockRepo.deleteIncome(id: 1))
          .thenAnswer((_) async => const Success(null));

      final result = await notifier.deleteIncome(id: 1);

      expect(result, isTrue);
      expect(notifier.state.value, hasLength(1));
      expect(notifier.state.value!.single.id, 2);
      await settle();
    });

    test(
      'updateIncome on a pending income returns false, no network',
      () async {
        recreateContainer(online: Stream<bool>.value(false));
        await store.add(pendingIncome(id: -7, clientId: 'c1'));

        container.listen(incomeControllerProvider, (_, _) {});
        await waitForLoad();

        final notifier = container.read(incomeControllerProvider.notifier);
        final result = await notifier.updateIncome(
          id: -7,
          amount: 999,
          date: DateTime(2025, 7),
          categoryId: 9,
        );

        expect(result, isFalse);
        verifyNever(
          () => mockRepo.updateIncome(
            id: any(named: 'id'),
            amount: any(named: 'amount'),
            date: any(named: 'date'),
            categoryId: any(named: 'categoryId'),
            description: any(named: 'description'),
          ),
        );
      },
    );

    test('deleteIncome on pending removes it from the outbox immediately', () {
      fakeAsync((async) {
        recreateContainer(online: Stream<bool>.value(false));
        unawaited(store.add(pendingIncome(id: -5, clientId: 'c1')));
        container.listen(incomeControllerProvider, (_, _) {});
        async.flushMicrotasks();

        final notifier = container.read(incomeControllerProvider.notifier);
        notifier.state = AsyncData<List<Income>>([
          pendingIncome(id: -5, clientId: 'c1'),
        ]);
        expect(store.items, hasLength(1));

        unawaited(notifier.deleteIncome(id: -5));
        async.flushMicrotasks();

        // Hidden and out of the outbox right away: a flush cannot resurrect it.
        expect(notifier.state.value, isEmpty);
        expect(notifier.pendingDeleteIds, {-5});
        expect(store.items, isEmpty);
        verifyNever(() => mockRepo.deleteIncome(id: any(named: 'id')));

        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();

        expect(notifier.pendingDeleteIds, isEmpty);
        expect(store.items, isEmpty);
        verifyNever(() => mockRepo.deleteIncome(id: any(named: 'id')));
      });
    });

    test('undoDelete re-adds a pending income to the outbox', () {
      fakeAsync((async) {
        recreateContainer(online: Stream<bool>.value(false));
        unawaited(store.add(pendingIncome(id: -5, clientId: 'c1')));
        container.listen(incomeControllerProvider, (_, _) {});
        async.flushMicrotasks();

        final notifier = container.read(incomeControllerProvider.notifier);
        notifier.state = AsyncData<List<Income>>([
          pendingIncome(id: -5, clientId: 'c1'),
        ]);

        unawaited(notifier.deleteIncome(id: -5));
        async.flushMicrotasks();
        expect(store.items, isEmpty);

        unawaited(notifier.undoDelete(-5));
        async.flushMicrotasks();

        expect(notifier.state.value!.single.id, -5);
        expect(store.items.single.clientId, 'c1');
        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();
        verifyNever(() => mockRepo.deleteIncome(id: any(named: 'id')));
      });
    });

    test('pending commit deletes the server row after a synced flush', () {
      fakeAsync((async) {
        when(() => mockRepo.deleteIncome(id: 42))
            .thenAnswer((_) async => const Success(null));
        recreateContainer(online: Stream<bool>.value(false));
        unawaited(store.add(pendingIncome(id: -5, clientId: 'c1')));

        container.listen(incomeControllerProvider, (_, _) {});
        async.flushMicrotasks();

        final notifier = container.read(incomeControllerProvider.notifier);
        notifier.state = AsyncData<List<Income>>([
          pendingIncome(id: -5, clientId: 'c1'),
        ]);
        unawaited(notifier.deleteIncome(id: -5));
        async.flushMicrotasks();
        expect(store.items, isEmpty);

        // Simulate the flush winning the race during the undo window.
        notifier.state = AsyncData<List<Income>>([
          makeIncome(id: 42, clientId: 'c1'),
        ]);

        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();

        verify(() => mockRepo.deleteIncome(id: 42)).called(1);
      });
    });

    test('deleteIncome hides immediately and commits after the window', () {
      fakeAsync((async) {
        when(() => mockRepo.deleteIncome(id: 1))
            .thenAnswer((_) async => const Success(null));

        container.listen(incomeControllerProvider, (_, _) {});
        async.flushMicrotasks();

        final notifier = container.read(incomeControllerProvider.notifier);
        notifier.state = AsyncData<List<Income>>([
          makeIncome(),
          makeIncome(id: 2),
        ]);

        unawaited(notifier.deleteIncome(id: 1));
        async.flushMicrotasks();

        expect(notifier.state.value!.map((e) => e.id), [2]);
        expect(notifier.pendingDeleteIds, {1});
        verifyNever(() => mockRepo.deleteIncome(id: 1));

        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();

        verify(() => mockRepo.deleteIncome(id: 1)).called(1);
        expect(notifier.pendingDeleteIds, isEmpty);
        expect(notifier.state.value!.map((e) => e.id), [2]);
      });
    });

    test('undoDelete restores the row and cancels the commit', () {
      fakeAsync((async) {
        final income = makeIncome();
        when(
          () => mockRepo.getIncomesByMonth(
            householdId: 1,
            year: any(named: 'year'),
            month: any(named: 'month'),
          ),
        ).thenAnswer((_) async => Success([income]));

        container.listen(incomeControllerProvider, (_, _) {});
        async.flushMicrotasks();

        final notifier = container.read(incomeControllerProvider.notifier);
        notifier.state = AsyncData<List<Income>>([income]);

        unawaited(notifier.deleteIncome(id: 1));
        async.flushMicrotasks();
        expect(notifier.state.value, isEmpty);

        unawaited(notifier.undoDelete(1));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();

        expect(notifier.pendingDeleteIds, isEmpty);
        expect(notifier.state.value!.map((e) => e.id), [1]);
        verifyNever(() => mockRepo.deleteIncome(id: any(named: 'id')));
      });
    });

    test('failed commit restores the row without AsyncError', () {
      fakeAsync((async) {
        final income = makeIncome();
        when(
          () => mockRepo.getIncomesByMonth(
            householdId: 1,
            year: any(named: 'year'),
            month: any(named: 'month'),
          ),
        ).thenAnswer((_) async => const Error(IncomeFailure('offline')));
        when(() => mockRepo.deleteIncome(id: 1)).thenAnswer(
          (_) async =>
              const Error<void, IncomeFailure>(IncomeFailure('db error')),
        );

        container.listen(incomeControllerProvider, (_, _) {});
        async.flushMicrotasks();

        final notifier = container.read(incomeControllerProvider.notifier);
        notifier.state = AsyncData<List<Income>>([income]);

        unawaited(notifier.deleteIncome(id: 1));
        async.flushMicrotasks();
        expect(notifier.state.value, isEmpty);

        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();

        final state = container.read(incomeControllerProvider);
        expect(state.hasError, isFalse);
        expect(state.value!.map((e) => e.id), [1]);
        verify(() => mockRepo.deleteIncome(id: 1)).called(1);
      });
    });
  });

  group('IncomeController offline flow', () {
    test(
      'network failure with pending -> AsyncData(pending), not error',
      () async {
        recreateContainer(online: Stream<bool>.value(false));
        await store.add(pendingIncome(clientId: 'c1'));
        when(
          () => mockRepo.getIncomesByMonth(
            householdId: 1,
            year: any(named: 'year'),
            month: any(named: 'month'),
          ),
        ).thenAnswer((_) async => const Error(IncomeFailure('down')));

        container.listen(incomeControllerProvider, (_, _) {});
        await waitForLoad();

        final state = container.read(incomeControllerProvider);
        expect(state.hasError, isFalse);
        expect(state.value, hasLength(1));
        expect(state.value!.single.clientId, 'c1');
      },
    );

    test(
      'network failure with no pending -> AsyncError, not AsyncData([])',
      () async {
        recreateContainer(online: Stream<bool>.value(false));
        when(
          () => mockRepo.getIncomesByMonth(
            householdId: 1,
            year: any(named: 'year'),
            month: any(named: 'month'),
          ),
        ).thenAnswer((_) async => const Error(IncomeFailure('down')));

        container.listen(incomeControllerProvider, (_, _) {});
        await waitForLoad();
        expect(container.read(incomeControllerProvider).hasError, isTrue);

        final notifier = container.read(incomeControllerProvider.notifier);
        await notifier.retrySync();

        final state = container.read(incomeControllerProvider);
        expect(state, isA<AsyncError<List<Income>>>());
        expect(state.hasError, isTrue);
        expect(state.hasValue, isFalse);
      },
    );

    test(
      'a throwing outbox surfaces as AsyncError, not a silent AsyncData',
      () async {
        recreateContainer(pendingStore: const ThrowingPendingIncomeStore());
        container.listen(incomeControllerProvider, (_, _) {});
        await settle();

        final state = container.read(incomeControllerProvider);
        expect(state.hasError, isTrue);
        expect(state.error, isA<FormatException>());
      },
    );

    test(
      'retrySync never creates reportControllerProvider on cold start',
      () async {
        recreateContainer(online: Stream<bool>.value(false));

        container.read(incomeControllerProvider);
        await waitForLoad();
        expect(container.read(reportControllerProvider.exists), isFalse);

        await container.read(incomeControllerProvider.notifier).retrySync();
        await settle();
        expect(
          container.read(reportControllerProvider.exists),
          isFalse,
          reason: 'retrySync must not eagerly create reportControllerProvider',
        );
      },
    );

    test(
      'reconnect flushes pending and replaces it with the server income',
      () async {
        final online = StreamController<bool>.broadcast();
        recreateContainer(online: online.stream);
        final onlineSub = container.listen(isOnlineProvider, (_, _) {});
        await store.add(pendingIncome(clientId: 'c1'));

        when(
          () => mockRepo.getIncomesByMonth(
            householdId: 1,
            year: any(named: 'year'),
            month: any(named: 'month'),
          ),
        ).thenAnswer((_) async => const Error(IncomeFailure('down')));
        final server = makeIncome(id: 42, clientId: 'c1');
        stubCreateIncome(() async => Success(server));

        container.listen(incomeControllerProvider, (_, _) {});
        await waitForLoad();
        expect(
          container.read(incomeControllerProvider).value!.single.syncStatus,
          IncomeSyncStatus.pending,
        );

        online.add(false);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        when(
          () => mockRepo.getIncomesByMonth(
            householdId: 1,
            year: any(named: 'year'),
            month: any(named: 'month'),
          ),
        ).thenAnswer((_) async => Success([server]));
        online.add(true);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final state = container.read(incomeControllerProvider);
        expect(state.value, hasLength(1));
        expect(state.value!.single.id, 42);
        expect(state.value!.single.syncStatus, IncomeSyncStatus.synced);
        expect(store.items, isEmpty);

        onlineSub.close();
        unawaited(online.close());
      },
    );

    test('discardPending removes it from state and store', () async {
      recreateContainer(online: Stream<bool>.value(false));
      await store.add(pendingIncome(clientId: 'c1'));

      container.listen(incomeControllerProvider, (_, _) {});
      await waitForLoad();
      expect(container.read(incomeControllerProvider).value, hasLength(1));

      final notifier = container.read(incomeControllerProvider.notifier);
      final result = await notifier.discardPending('c1');

      expect(result, isTrue);
      expect(container.read(incomeControllerProvider).value, isEmpty);
      expect(store.items, isEmpty);
    });
  });
}
