import 'dart:convert';

import 'package:biyuya/src/features/incomes/data/local/pending_income_store.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const store = PendingIncomeStore();

  // Persisted key of the outbox: tests write raw blobs, not just via `save`.
  const rawKey = 'pending_incomes';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Income pendingIncome({
    String clientId = 'client-default',
    double amount = 100.0,
    String? description = 'Freelance',
    int householdId = 1,
    int categoryId = 2,
    String? userUuid = 'user-1',
    String? userName = 'Ana',
  }) {
    return Income(
      id: -7,
      amount: amount,
      date: DateTime(2026, 7, 15),
      description: description,
      householdId: householdId,
      categoryId: categoryId,
      userUuid: userUuid,
      userName: userName,
      createdAt: DateTime(2026, 7, 15, 10, 30),
      clientId: clientId,
      syncStatus: IncomeSyncStatus.pending,
    );
  }

  /// One entry as persisted by [_toJson], for raw-blob tests.
  Map<String, Object?> rawEntry({
    String clientId = 'client-valid',
    double amount = 42.5,
  }) {
    return <String, Object?>{
      'id': -7,
      'client_id': clientId,
      'amount': amount,
      'date': '2026-07-15T00:00:00.000',
      'description': 'Freelance',
      'household_id': 1,
      'category_id': 2,
      'user_uuid': 'user-1',
      'user_name': 'Ana',
      'created_at': '2026-07-15T10:30:00.000',
      'sync_status': 'pending',
    };
  }

  group('PendingIncomeStore', () {
    test('load returns empty list when nothing stored', () async {
      expect(await store.load(), isEmpty);
    });

    test('add persists an income and load recovers it as pending', () async {
      await store.add(pendingIncome(clientId: 'client-1', amount: 42.5));

      final loaded = await store.load();

      expect(loaded, hasLength(1));
      expect(loaded.single.clientId, 'client-1');
      expect(loaded.single.syncStatus, IncomeSyncStatus.pending);
      expect(loaded.single.amount, 42.5);
    });

    test('add appends incomes with different clientIds', () async {
      await store.add(pendingIncome(clientId: 'client-1'));
      await store.add(pendingIncome(clientId: 'client-2'));

      final loaded = await store.load();
      expect(loaded.map((e) => e.clientId), ['client-1', 'client-2']);
    });

    test('add with the same clientId replaces the existing entry', () async {
      await store.add(pendingIncome(clientId: 'client-1', amount: 100));
      await store.add(pendingIncome(clientId: 'client-1', amount: 250));

      final loaded = await store.load();
      expect(loaded, hasLength(1));
      expect(loaded.single.clientId, 'client-1');
      expect(loaded.single.amount, 250);
    });

    test('an add followed by a remove does not resurrect the entry', () async {
      // Both mutations overlap without an intermediate await: the serialized
      // queue must land the remove after the add.
      final add = store.add(pendingIncome(clientId: 'client-1'));
      final remove = store.remove('client-1');
      await add;
      await remove;

      expect(await store.load(), isEmpty);
    });

    test('remove deletes only the matching clientId', () async {
      await store.add(pendingIncome(clientId: 'client-1'));
      await store.add(pendingIncome(clientId: 'client-2'));
      await store.add(pendingIncome(clientId: 'client-3'));

      await store.remove('client-2');

      final loaded = await store.load();
      expect(loaded.map((e) => e.clientId), ['client-1', 'client-3']);
    });

    test('remove unknown clientId leaves the store untouched', () async {
      await store.add(pendingIncome(clientId: 'client-1'));

      await store.remove('missing');

      expect(await store.load(), hasLength(1));
    });

    test('clear empties the store', () async {
      await store.add(pendingIncome(clientId: 'client-1'));
      await store.add(pendingIncome(clientId: 'client-2'));

      await store.clear();

      expect(await store.load(), isEmpty);
    });

    test('save overwrites the previously stored list', () async {
      await store.add(pendingIncome(clientId: 'old'));

      await store.save([
        pendingIncome(clientId: 'new-1'),
        pendingIncome(clientId: 'new-2'),
      ]);

      final loaded = await store.load();
      expect(loaded.map((e) => e.clientId), ['new-1', 'new-2']);
    });

    test('JSON round-trip preserves the full row', () async {
      final income = pendingIncome(
        clientId: 'client-round-trip',
        amount: 1234.56,
        description: 'Sueldo extra',
        householdId: 7,
        categoryId: 3,
        userUuid: 'user-9',
        userName: 'Beto',
      );

      await store.save([income]);
      final loaded = (await store.load()).single;

      expect(loaded.id, income.id);
      expect(loaded.clientId, income.clientId);
      expect(loaded.householdId, income.householdId);
      expect(loaded.categoryId, income.categoryId);
      expect(loaded.amount, income.amount);
      expect(loaded.date, income.date);
      expect(loaded.description, income.description);
      expect(loaded.userUuid, income.userUuid);
      expect(loaded.userName, income.userName);
      expect(loaded.createdAt, income.createdAt);
      expect(loaded.syncStatus, income.syncStatus);
    });

    test(
      'load returns empty list on a corrupt blob instead of throwing',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(rawKey, 'not json');

        expect(await store.load(), isEmpty);
      },
    );

    test('load returns empty list when the blob is not a JSON list', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(rawKey, jsonEncode({'legacy': 'blob'}));

      expect(await store.load(), isEmpty);
    });

    test('load drops invalid entries and keeps the valid ones', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        rawKey,
        jsonEncode([
          rawEntry(),
          // `id` as String → TypeError in _fromJson → entry discarded.
          {'id': 'not-a-number'},
        ]),
      );

      final loaded = await store.load();

      expect(loaded, hasLength(1));
      expect(loaded.single.clientId, 'client-valid');
      expect(loaded.single.amount, 42.5);
    });

    test('load drops an entry with an unknown sync_status', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        rawKey,
        jsonEncode([
          rawEntry(clientId: 'client-ok'),
          {...rawEntry(clientId: 'client-bad'), 'sync_status': 'nope'},
        ]),
      );

      final loaded = await store.load();

      expect(loaded.map((e) => e.clientId), ['client-ok']);
    });
  });
}
