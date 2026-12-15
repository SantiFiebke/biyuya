import 'dart:convert';

import 'package:biyuya/src/features/projects/data/local/pending_contribution_store.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const store = PendingContributionStore();

  // Persisted key of the outbox: tests write raw blobs, not just via `save`.
  const rawKey = 'pending_contributions';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  ProjectContribution pendingContribution({
    required String clientId,
    double amount = 100.0,
    int householdId = 1,
    int projectId = 2,
    String? description = 'Aporte',
    int? incomeId,
    String? userUuid = 'user-1',
    String? userName = 'Ana',
  }) {
    return ProjectContribution.pending(
      amount: amount,
      date: DateTime(2026, 7, 15),
      householdId: householdId,
      projectId: projectId,
      clientId: clientId,
      description: description,
      incomeId: incomeId,
      userUuid: userUuid,
      userName: userName,
    );
  }

  group('PendingContributionStore', () {
    test('load returns empty list when nothing stored', () async {
      expect(await store.load(), isEmpty);
    });

    test(
      'add persists a contribution and load recovers it as pending',
      () async {
        await store.add(
          pendingContribution(clientId: 'client-1', amount: 42.5),
        );

        final loaded = await store.load();

        expect(loaded, hasLength(1));
        expect(loaded.single.clientId, 'client-1');
        expect(loaded.single.syncStatus, ContributionSyncStatus.pending);
        expect(loaded.single.amount, 42.5);
      },
    );

    test('add appends to the existing outbox', () async {
      await store.add(pendingContribution(clientId: 'client-1'));
      await store.add(pendingContribution(clientId: 'client-2'));

      final loaded = await store.load();
      expect(loaded.map((e) => e.clientId), ['client-1', 'client-2']);
    });

    test('add with the same clientId replaces the existing entry', () async {
      await store.add(pendingContribution(clientId: 'client-1', amount: 100));
      await store.add(pendingContribution(clientId: 'client-1', amount: 250));

      final loaded = await store.load();
      expect(loaded, hasLength(1));
      expect(loaded.single.clientId, 'client-1');
      expect(loaded.single.amount, 250);
    });

    test('an add followed by a remove does not resurrect the entry', () async {
      // Both mutations overlap without an intermediate await: the serialized
      // queue must land the remove after the add.
      final add = store.add(pendingContribution(clientId: 'client-1'));
      final remove = store.remove('client-1');
      await add;
      await remove;

      expect(await store.load(), isEmpty);
    });

    test('remove deletes only the matching clientId', () async {
      await store.add(pendingContribution(clientId: 'client-1'));
      await store.add(pendingContribution(clientId: 'client-2'));
      await store.add(pendingContribution(clientId: 'client-3'));

      await store.remove('client-2');

      final loaded = await store.load();
      expect(loaded.map((e) => e.clientId), ['client-1', 'client-3']);
    });

    test('remove unknown clientId leaves the store untouched', () async {
      await store.add(pendingContribution(clientId: 'client-1'));

      await store.remove('missing');

      expect(await store.load(), hasLength(1));
    });

    test('clear empties the store', () async {
      await store.add(pendingContribution(clientId: 'client-1'));
      await store.add(pendingContribution(clientId: 'client-2'));

      await store.clear();

      expect(await store.load(), isEmpty);
    });

    test('save overwrites the previously stored list', () async {
      await store.add(pendingContribution(clientId: 'old'));

      await store.save([
        pendingContribution(clientId: 'new-1'),
        pendingContribution(clientId: 'new-2'),
      ]);

      final loaded = await store.load();
      expect(loaded.map((e) => e.clientId), ['new-1', 'new-2']);
    });

    test('JSON round-trip preserves the full row', () async {
      final contribution = pendingContribution(
        clientId: 'client-round-trip',
        amount: 1234.56,
        householdId: 7,
        projectId: 3,
        description: 'Ahorro vacaciones',
        incomeId: 12,
        userUuid: 'user-9',
        userName: 'Beto',
      );

      await store.save([contribution]);
      final loaded = (await store.load()).single;

      expect(loaded.id, contribution.id);
      expect(loaded.clientId, contribution.clientId);
      expect(loaded.householdId, contribution.householdId);
      expect(loaded.projectId, contribution.projectId);
      expect(loaded.amount, contribution.amount);
      expect(loaded.date, contribution.date);
      expect(loaded.description, contribution.description);
      expect(loaded.incomeId, contribution.incomeId);
      expect(loaded.userUuid, contribution.userUuid);
      expect(loaded.userName, contribution.userName);
      expect(loaded.createdAt, contribution.createdAt);
      expect(loaded.syncStatus, contribution.syncStatus);
    });

    test(
      'load returns empty list on a corrupt blob instead of throwing',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(rawKey, 'not json');

        expect(await store.load(), isEmpty);
      },
    );

    test('load drops invalid entries and keeps the valid ones', () async {
      final validEntry = <String, Object?>{
        'id': -5,
        'client_id': 'client-valid',
        'household_id': 1,
        'project_id': 2,
        'amount': 100.0,
        'date': '2026-07-15T00:00:00.000',
        'description': 'Aporte',
        'income_id': null,
        'user_uuid': 'user-1',
        'user_name': 'Ana',
        'created_at': '2026-07-15T00:00:00.000',
        'sync_status': 'pending',
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        rawKey,
        jsonEncode([
          validEntry,
          // `id` as String → TypeError in _fromJson → entry discarded.
          {'id': 'not-a-number'},
        ]),
      );

      final loaded = await store.load();

      expect(loaded, hasLength(1));
      expect(loaded.single.clientId, 'client-valid');
      expect(loaded.single.amount, 100.0);
    });
  });
}
