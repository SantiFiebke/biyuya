import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/models/income_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IncomeModel.fromJson', () {
    test('parses correctly with all fields including profile name', () {
      final json = <String, dynamic>{
        'id': 1,
        'amount': 2500.50,
        'date': '2026-09-15T10:00:00.000Z',
        'description': 'Sueldo septiembre',
        'household_id': 42,
        'category_id': 9,
        'user_uuid': 'abc-123',
        'profiles': {'name': 'Ana'},
        'created_at': '2026-09-15T10:00:00.000Z',
        'client_id': 'client-1',
        'sync_status': 'pending',
      };

      final model = IncomeModel.fromJson(json);

      expect(model.id, 1);
      expect(model.amount, 2500.50);
      expect(model.date, DateTime.parse('2026-09-15T10:00:00.000Z'));
      expect(model.description, 'Sueldo septiembre');
      expect(model.householdId, 42);
      expect(model.categoryId, 9);
      expect(model.userUuid, 'abc-123');
      expect(model.userName, 'Ana');
      expect(model.createdAt, DateTime.parse('2026-09-15T10:00:00.000Z'));
      expect(model.clientId, 'client-1');
      expect(model.syncStatus, IncomeSyncStatus.pending);
    });

    test('handles null optional fields', () {
      final json = <String, dynamic>{
        'id': 2,
        'amount': 100.0,
        'date': '2026-06-01T00:00:00.000Z',
        'description': null,
        'household_id': 1,
        'category_id': 3,
        'user_uuid': null,
        'created_at': '2026-06-01T00:00:00.000Z',
      };

      final model = IncomeModel.fromJson(json);

      expect(model.description, isNull);
      expect(model.userUuid, isNull);
      expect(model.userName, isNull);
      expect(model.clientId, isNull);
      expect(model.amount, 100.0);
    });

    test('parses numeric amount correctly from int', () {
      final json = <String, dynamic>{
        'id': 3,
        'amount': 500,
        'date': '2026-07-10T12:00:00.000Z',
        'household_id': 10,
        'category_id': 5,
        'created_at': '2026-07-10T12:00:00.000Z',
      };

      final model = IncomeModel.fromJson(json);

      expect(model.amount, 500.0);
      expect(model.amount, isA<double>());
    });

    test('parses int id, householdId, categoryId from num (bigint)', () {
      final json = <String, dynamic>{
        'id': 9999999999,
        'amount': 10.5,
        'date': '2026-08-01T08:00:00.000Z',
        'household_id': 8888888888,
        'category_id': 7777777777,
        'created_at': '2026-08-01T08:00:00.000Z',
      };

      final model = IncomeModel.fromJson(json);

      expect(model.id, 9999999999);
      expect(model.householdId, 8888888888);
      expect(model.categoryId, 7777777777);
    });

    group('sync_status parsing', () {
      IncomeModel parse(Object? raw) => IncomeModel.fromJson(<String, dynamic>{
        'id': 1,
        'amount': 10,
        'date': '2026-08-01T08:00:00.000Z',
        'household_id': 1,
        'category_id': 1,
        'created_at': '2026-08-01T08:00:00.000Z',
        'sync_status': raw,
      });

      test('absent/unknown defaults to synced', () {
        expect(parse(null).syncStatus, IncomeSyncStatus.synced);
        expect(parse('weird').syncStatus, IncomeSyncStatus.synced);
      });

      test('parses pending and failed case-insensitively', () {
        expect(parse('pending').syncStatus, IncomeSyncStatus.pending);
        expect(parse('FAILED').syncStatus, IncomeSyncStatus.failed);
        expect(parse('synced').syncStatus, IncomeSyncStatus.synced);
      });
    });
  });

  group('IncomeModel.toJson', () {
    test('serializes the insert payload (no id/created_at)', () {
      final model = IncomeModel(
        id: 5,
        amount: 150.75,
        date: DateTime.parse('2026-09-01T14:30:00.000Z'),
        description: 'Utilities refund',
        householdId: 3,
        categoryId: 2,
        userUuid: 'user-99',
        clientId: 'client-9',
        createdAt: DateTime(2026),
      );

      final json = model.toJson();

      expect(json.containsKey('id'), isFalse);
      expect(json.containsKey('created_at'), isFalse);
      expect(json['amount'], 150.75);
      expect(json['date'], '2026-09-01T14:30:00.000Z');
      expect(json['description'], 'Utilities refund');
      expect(json['household_id'], 3);
      expect(json['category_id'], 2);
      expect(json['user_uuid'], 'user-99');
      expect(json['client_id'], 'client-9');
      // `sync_status` no es columna DB: el outbox lo persiste por su cuenta.
      expect(json.containsKey('sync_status'), isFalse);
    });

    test('toJson → fromJson round-trip keeps values, syncStatus defaults to '
        'synced', () {
      final original = IncomeModel(
        id: 7,
        amount: 42.5,
        date: DateTime(2026, 9, 10, 12),
        householdId: 1,
        categoryId: 4,
        createdAt: DateTime(2026),
        userUuid: 'u-1',
        clientId: 'c-1',
        syncStatus: IncomeSyncStatus.pending,
      );

      final restored = IncomeModel.fromJson({
        ...original.toJson(),
        'id': original.id,
        'created_at': original.createdAt.toIso8601String(),
      });

      expect(restored.amount, original.amount);
      expect(restored.date, original.date);
      expect(restored.householdId, original.householdId);
      expect(restored.categoryId, original.categoryId);
      expect(restored.clientId, original.clientId);
      // syncStatus no viaja por toJson/fromJson; la persistencia del outbox
      // está cubierta en test/features/incomes/data/sync/
      // income_sync_service_test.dart.
      expect(restored.syncStatus, IncomeSyncStatus.synced);
    });
  });

  group('Income.pending', () {
    test('negative id, pending status and clientId set', () {
      final income = Income.pending(
        amount: 100,
        date: DateTime(2026, 9),
        householdId: 1,
        categoryId: 2,
        clientId: 'client-1',
        userUuid: 'user-1',
      );

      expect(income.id, lessThan(0));
      expect(income.syncStatus, IncomeSyncStatus.pending);
      expect(income.clientId, 'client-1');
      expect(income.userUuid, 'user-1');
    });
  });
}
