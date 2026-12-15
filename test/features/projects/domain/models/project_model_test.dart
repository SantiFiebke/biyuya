import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/models/project_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProjectModel.fromJson', () {
    test('parses all fields', () {
      final model = ProjectModel.fromJson(const <String, dynamic>{
        'id': 7,
        'household_id': 42,
        'name': 'Vacaciones',
        'icon': 'beach',
        'color': '#ff0000',
        'target_amount': 1500.5,
        'deadline': '2026-12-31T00:00:00.000Z',
        'status': 'completed',
        'description': 'Viaje a la playa',
        'created_at': '2026-01-02T03:04:05.000Z',
      });

      expect(model.id, 7);
      expect(model.householdId, 42);
      expect(model.name, 'Vacaciones');
      expect(model.icon, 'beach');
      expect(model.color, '#ff0000');
      expect(model.targetAmount, 1500.5);
      expect(model.deadline, DateTime.parse('2026-12-31T00:00:00.000Z'));
      expect(model.status, ProjectStatus.completed);
      expect(model.description, 'Viaje a la playa');
      expect(model.createdAt, DateTime.parse('2026-01-02T03:04:05.000Z'));
    });

    test('handles null optional fields', () {
      final model = ProjectModel.fromJson(const <String, dynamic>{
        'id': 1,
        'household_id': 1,
        'name': 'Fondo libre',
        'icon': null,
        'color': null,
        'target_amount': null,
        'deadline': null,
        'status': null,
        'description': null,
        'created_at': '2026-01-01T00:00:00.000Z',
      });

      expect(model.icon, isNull);
      expect(model.color, isNull);
      expect(model.targetAmount, isNull);
      expect(model.deadline, isNull);
      expect(model.description, isNull);
      expect(model.status, ProjectStatus.active);
    });

    test('accepts an empty deadline as null', () {
      final model = ProjectModel.fromJson(const <String, dynamic>{
        'id': 1,
        'household_id': 1,
        'name': 'Sin fecha',
        'deadline': '',
        'created_at': '2026-01-01T00:00:00.000Z',
      });

      expect(model.deadline, isNull);
    });

    test('numeric target_amount int becomes double', () {
      final model = ProjectModel.fromJson(const <String, dynamic>{
        'id': 1,
        'household_id': 1,
        'name': 'Int target',
        'target_amount': 500,
        'created_at': '2026-01-01T00:00:00.000Z',
      });

      expect(model.targetAmount, 500.0);
      expect(model.targetAmount, isA<double>());
    });

    group('status fallback', () {
      ProjectModel parse(String? raw) =>
          ProjectModel.fromJson(<String, dynamic>{
            'id': 1,
            'household_id': 1,
            'name': 'P',
            'status': raw,
            'created_at': '2026-01-01T00:00:00.000Z',
          });

      test('unknown status falls back to active', () {
        expect(parse('weird').status, ProjectStatus.active);
      });

      test('absent status falls back to active', () {
        expect(parse(null).status, ProjectStatus.active);
      });

      test('known statuses parse', () {
        expect(parse('active').status, ProjectStatus.active);
        expect(parse('completed').status, ProjectStatus.completed);
        expect(parse('archived').status, ProjectStatus.archived);
      });
    });
  });

  group('ProjectModel.toJson', () {
    test('serializes the insert payload without sync_status', () {
      final model = ProjectModel(
        id: 5,
        householdId: 3,
        name: 'Auto',
        icon: 'car',
        color: '#00ff00',
        targetAmount: 3000,
        deadline: DateTime.parse('2027-01-01T00:00:00.000Z'),
        status: ProjectStatus.archived,
        description: 'Cambio de auto',
        createdAt: DateTime(2026),
      );

      final json = model.toJson();

      expect(json.containsKey('sync_status'), isFalse);
      expect(json.containsKey('id'), isFalse);
      expect(json.containsKey('created_at'), isFalse);
      expect(json['household_id'], 3);
      expect(json['name'], 'Auto');
      expect(json['icon'], 'car');
      expect(json['color'], '#00ff00');
      expect(json['target_amount'], 3000);
      expect(json['deadline'], '2027-01-01T00:00:00.000Z');
      expect(json['status'], 'archived');
      expect(json['description'], 'Cambio de auto');
    });

    test('toJson → fromJson round-trip', () {
      final original = ProjectModel(
        id: 9,
        householdId: 1,
        name: 'Round trip',
        targetAmount: 100.25,
        deadline: DateTime(2026, 6, 15),
        status: ProjectStatus.completed,
        createdAt: DateTime(2026),
      );

      final restored = ProjectModel.fromJson({
        ...original.toJson(),
        'id': original.id,
        'created_at': original.createdAt.toIso8601String(),
      });

      expect(restored, original);
    });
  });
}
