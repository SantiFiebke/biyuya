import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/models/project_contribution_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProjectContributionModel.fromJson', () {
    test('parses all fields with the joined profile name', () {
      final model = ProjectContributionModel.fromJson(const <String, dynamic>{
        'id': 11,
        'household_id': 42,
        'project_id': 7,
        'amount': 250.75,
        'date': '2026-09-15T10:00:00.000Z',
        'description': 'Aporte mensual',
        'income_id': 33,
        'user_uuid': 'abc-123',
        'profiles': {'name': 'Ana'},
        'created_at': '2026-09-15T10:01:00.000Z',
        'client_id': 'client-1',
        'sync_status': 'pending',
      });

      expect(model.id, 11);
      expect(model.householdId, 42);
      expect(model.projectId, 7);
      expect(model.amount, 250.75);
      expect(model.date, DateTime.parse('2026-09-15T10:00:00.000Z'));
      expect(model.description, 'Aporte mensual');
      expect(model.incomeId, 33);
      expect(model.userUuid, 'abc-123');
      expect(model.userName, 'Ana');
      expect(model.createdAt, DateTime.parse('2026-09-15T10:01:00.000Z'));
      expect(model.clientId, 'client-1');
      expect(model.syncStatus, ContributionSyncStatus.pending);
    });

    test('handles nulls: no profiles, no income_id, no client_id', () {
      final model = ProjectContributionModel.fromJson(const <String, dynamic>{
        'id': 12,
        'household_id': 1,
        'project_id': 2,
        'amount': -30,
        'date': '2026-06-01T00:00:00.000Z',
        'description': null,
        'income_id': null,
        'user_uuid': null,
        'profiles': null,
        'created_at': '2026-06-01T00:00:00.000Z',
        'client_id': null,
      });

      expect(model.description, isNull);
      expect(model.incomeId, isNull);
      expect(model.userUuid, isNull);
      expect(model.userName, isNull);
      expect(model.clientId, isNull);
      expect(model.syncStatus, ContributionSyncStatus.synced);
      expect(model.amount, -30.0);
      expect(model.amount, isA<double>());
    });

    test('profiles without a name yields a null userName', () {
      final model = ProjectContributionModel.fromJson(const <String, dynamic>{
        'id': 1,
        'household_id': 1,
        'project_id': 1,
        'amount': 10,
        'date': '2026-06-01T00:00:00.000Z',
        'profiles': <String, dynamic>{'name': null},
        'created_at': '2026-06-01T00:00:00.000Z',
      });

      expect(model.userName, isNull);
    });

    test('sync_status parses case-insensitively, unknown → synced', () {
      ProjectContributionModel parse(String? raw) =>
          ProjectContributionModel.fromJson(<String, dynamic>{
            'id': 1,
            'household_id': 1,
            'project_id': 1,
            'amount': 10,
            'date': '2026-06-01T00:00:00.000Z',
            'created_at': '2026-06-01T00:00:00.000Z',
            'sync_status': raw,
          });

      expect(parse(null).syncStatus, ContributionSyncStatus.synced);
      expect(parse('synced').syncStatus, ContributionSyncStatus.synced);
      expect(parse('PENDING').syncStatus, ContributionSyncStatus.pending);
      expect(parse('weird').syncStatus, ContributionSyncStatus.synced);
    });
  });

  group('ProjectContributionModel.toJson', () {
    test('serializes the insert payload without sync_status', () {
      final model = ProjectContributionModel(
        id: 5,
        householdId: 3,
        projectId: 2,
        amount: 150.5,
        date: DateTime.parse('2026-09-01T14:30:00.000Z'),
        description: 'Retiro',
        incomeId: 8,
        userUuid: 'user-99',
        clientId: 'client-9',
        createdAt: DateTime(2026),
      );

      final json = model.toJson();

      expect(json.containsKey('sync_status'), isFalse);
      expect(json.containsKey('id'), isFalse);
      expect(json.containsKey('created_at'), isFalse);
      expect(json.containsKey('user_name'), isFalse);
      // profiles(name) is a join, never written back.
      expect(json.containsKey('profiles'), isFalse);
      expect(json['household_id'], 3);
      expect(json['project_id'], 2);
      expect(json['amount'], 150.5);
      expect(json['date'], '2026-09-01T14:30:00.000Z');
      expect(json['description'], 'Retiro');
      expect(json['income_id'], 8);
      expect(json['user_uuid'], 'user-99');
      expect(json['client_id'], 'client-9');
    });

    test('toJson → fromJson round-trip keeps values', () {
      final original = ProjectContributionModel(
        id: 7,
        householdId: 1,
        projectId: 4,
        amount: 42.5,
        date: DateTime(2026, 9, 10, 12),
        createdAt: DateTime(2026),
        userUuid: 'u-1',
        clientId: 'c-1',
        incomeId: 3,
        syncStatus: ContributionSyncStatus.pending,
      );

      final restored = ProjectContributionModel.fromJson({
        ...original.toJson(),
        'id': original.id,
        'created_at': original.createdAt.toIso8601String(),
      });

      // syncStatus is not part of the insert payload → comes back as synced.
      expect(original.syncStatus, ContributionSyncStatus.pending);
      expect(restored, isNot(original));
      expect(restored.amount, original.amount);
      expect(restored.date, original.date);
      expect(restored.projectId, original.projectId);
      expect(restored.incomeId, original.incomeId);
      expect(restored.clientId, original.clientId);
      expect(restored.userUuid, original.userUuid);
      expect(restored.syncStatus, ContributionSyncStatus.synced);
    });
  });

  group('ProjectContribution.pending', () {
    test('negative id, pending status and clientId set', () {
      final pending = ProjectContribution.pending(
        amount: 100,
        date: DateTime(2026, 9),
        householdId: 1,
        projectId: 2,
        clientId: 'client-1',
        description: 'Offline',
        incomeId: 5,
        userUuid: 'user-1',
        userName: 'Ana',
      );

      expect(pending.id, lessThan(0));
      expect(pending.householdId, 1);
      expect(pending.projectId, 2);
      expect(pending.amount, 100);
      expect(pending.syncStatus, ContributionSyncStatus.pending);
      expect(pending.clientId, 'client-1');
      expect(pending.userUuid, 'user-1');
      expect(pending.userName, 'Ana');
      expect(pending.description, 'Offline');
      expect(pending.incomeId, 5);
    });
  });
}
