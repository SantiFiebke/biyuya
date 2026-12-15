import 'dart:async';

import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/data/sync/income_sync_service.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multiple_result/multiple_result.dart';

/// In-memory [PendingIncomeStore] — no SharedPreferences.
class FakePendingIncomeStore extends PendingIncomeStore {
  FakePendingIncomeStore([List<Income> initial = const []])
    : _items = [...initial];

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

/// Fake repo with a pluggable [onCreate] handler and call log.
class FakeIncomeRepository implements IncomeRepositoryBase {
  final List<String?> createdClientIds = [];

  Result<Income, IncomeFailure> defaultResult = const Error(
    IncomeFailure('unexpected call'),
  );

  Future<Result<Income, IncomeFailure>> Function(String clientId)? onCreate;

  @override
  Future<Result<Income, IncomeFailure>> createIncome({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) {
    createdClientIds.add(clientId);
    final handler = onCreate;
    if (handler != null) {
      return handler(clientId!);
    }
    return Future.syncValue(defaultResult);
  }

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomes({
    required int householdId,
  }) async => const Success([]);

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async => const Success([]);

  @override
  Future<Result<Income, IncomeFailure>> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<void, IncomeFailure>> deleteIncome({required int id}) async =>
      const Success(null);

  @override
  Future<Result<Income?, IncomeFailure>> getIncomeById({
    required int id,
  }) async => const Error(IncomeFailure('not implemented'));

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async => const Error(IncomeFailure('not implemented'));
}

Income makePending({
  String? clientId = 'client-1',
  String? userUuid = 'user-1',
  double amount = 100,
}) {
  return Income(
    id: -1,
    amount: amount,
    date: DateTime(2026, 9, 15),
    householdId: 1,
    categoryId: 9,
    createdAt: DateTime(2026, 9, 15),
    clientId: clientId,
    userUuid: userUuid,
    syncStatus: IncomeSyncStatus.pending,
  );
}

void main() {
  late FakePendingIncomeStore store;
  late FakeIncomeRepository repo;
  late IncomeSyncService service;

  setUp(() {
    store = FakePendingIncomeStore();
    repo = FakeIncomeRepository()
      ..defaultResult = Success(makePending(clientId: 'ok'));
    service = IncomeSyncService(repo, store);
  });

  group('IncomeSyncService.flush', () {
    test('success: syncs all pending and empties store', () async {
      store = FakePendingIncomeStore([
        makePending(clientId: 'c1', userUuid: 'u1'),
        makePending(clientId: 'c2', userUuid: 'u1'),
      ]);
      service = IncomeSyncService(repo, store);

      final summary = await service.flush();

      expect(summary.synced, 2);
      expect(summary.failed, 0);
      expect(summary.errors, isEmpty);
      expect(store.items, isEmpty);
      expect(repo.createdClientIds, containsAll(['c1', 'c2']));
    });

    test('failure: item remains in store, error recorded', () async {
      store = FakePendingIncomeStore([makePending(clientId: 'c1')]);
      service = IncomeSyncService(repo, store);
      repo.defaultResult = const Error(IncomeFailure('network down'));

      final summary = await service.flush();

      expect(summary.synced, 0);
      expect(summary.failed, 1);
      expect(summary.errors, ['network down']);
      expect(store.items, hasLength(1));
      expect(store.items.single.clientId, 'c1');
    });

    test(
      'missing clientId/userUuid: skipped, remains, error recorded',
      () async {
        store = FakePendingIncomeStore([
          makePending(clientId: null),
          makePending(userUuid: null),
        ]);
        service = IncomeSyncService(repo, store);

        final summary = await service.flush();

        expect(summary.synced, 0);
        expect(summary.failed, 2);
        expect(summary.errors, everyElement(contains('sin clientId/userUuid')));
        expect(store.items, hasLength(2));
        expect(repo.createdClientIds, isEmpty);
      },
    );

    test(
      're-entrancy: concurrent flush returns empty, no double-process',
      () async {
        store = FakePendingIncomeStore([makePending(clientId: 'c1')]);
        service = IncomeSyncService(repo, store);

        final completer = Completer<Result<Income, IncomeFailure>>();
        repo.onCreate = (_) => completer.future;

        final first = service.flush();
        // Give the first flush a chance to reach createIncome.
        await Future<void>.delayed(Duration.zero);

        expect(service.isSyncing, isTrue);
        final second = await service.flush();
        expect(second.synced, 0);
        expect(second.failed, 0);
        expect(second.errors, isEmpty);

        completer.complete(Success(makePending(clientId: 'c1')));
        final firstSummary = await first;

        expect(firstSummary.synced, 1);
        expect(repo.createdClientIds, ['c1']);
        expect(store.items, isEmpty);
        expect(service.isSyncing, isFalse);
      },
    );

    test('empty outbox: no repo calls, empty summary', () async {
      final summary = await service.flush();

      expect(summary.synced, 0);
      expect(summary.failed, 0);
      expect(repo.createdClientIds, isEmpty);
    });
  });
}
