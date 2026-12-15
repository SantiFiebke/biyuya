import 'dart:async';

import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/project_controller.dart';
import 'package:biyuya/src/features/projects/presentation/views/project_form_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/test_helpers.dart';

/// Records create/update arguments and returns success without the repository.
class _FakeProjectController extends ProjectController {
  final List<Project> created = [];
  final List<int> updatedIds = [];
  final List<String> updatedNames = [];
  final List<ProjectStatus> updatedStatuses = [];
  double? lastCreatedTarget;
  DateTime? lastCreatedDeadline;
  DateTime? lastUpdatedDeadline;

  @override
  AsyncValue<List<Project>> build() => const AsyncData([]);

  @override
  Future<bool> createProject({
    required String name,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async {
    lastCreatedTarget = targetAmount;
    lastCreatedDeadline = deadline;
    created.add(
      makeProject(
        id: 99,
        name: name,
        targetAmount: targetAmount,
        deadline: deadline,
        description: description,
      ),
    );
    return true;
  }

  @override
  Future<bool> updateProject({
    required int id,
    required String name,
    required ProjectStatus status,
    String? icon,
    String? color,
    double? targetAmount,
    DateTime? deadline,
    String? description,
  }) async {
    updatedIds.add(id);
    updatedNames.add(name);
    updatedStatuses.add(status);
    lastUpdatedDeadline = deadline;
    return true;
  }
}

final Project _editedProject = makeProject(
  id: 7,
  targetAmount: 1000,
  deadline: DateTime(2027, 3, 15),
  description: 'Playa',
  icon: '63046',
  color: '#4CAF50',
);

Override _controller(_FakeProjectController controller) =>
    projectControllerProvider.overrideWith(() => controller);

/// `/form` is pushed on top of `/start` so a successful submit can pop back.
GoRouter _router({Widget? form}) => GoRouter(
  initialLocation: '/start',
  routes: [
    GoRoute(
      path: '/start',
      builder: (_, _) => const Scaffold(body: Text('Start')),
    ),
    GoRoute(path: '/form', builder: (_, _) => form ?? const ProjectFormView()),
  ],
);

Widget _app(GoRouter router, _FakeProjectController controller) =>
    ProviderScope(
      overrides: [_controller(controller)],
      child: MaterialApp.router(routerConfig: router),
    );

/// Pumps the form directly with no pop wiring.
Future<void> _pumpForm(
  WidgetTester tester,
  _FakeProjectController controller, {
  Widget? child,
}) async {
  await tester.pumpWidget(
    wrapTest(
      child: child ?? const ProjectFormView(),
      overrides: [_controller(controller)],
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label).first;

TextEditingController _controllerOf(WidgetTester tester, String label) =>
    tester.widget<TextFormField>(_field(label)).controller!;

Future<void> _pumpPushedForm(
  WidgetTester tester,
  _FakeProjectController controller, {
  Widget? child,
}) async {
  final router = _router(form: child);
  addTearDown(router.dispose);
  await tester.pumpWidget(_app(router, controller));
  await tester.pumpAndSettle();

  unawaited(router.push('/form'));
  await tester.pumpAndSettle();
}

void main() {
  group('ProjectFormView create', () {
    testWidgets('renders create mode with title and CTA', (tester) async {
      await _pumpForm(tester, _FakeProjectController());

      expect(find.text('Nueva meta'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Crear meta'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
    });

    testWidgets('requires a name before creating', (tester) async {
      final controller = _FakeProjectController();
      await _pumpForm(tester, controller);

      await tester.ensureVisible(find.text('Crear meta'));
      await tester.tap(find.text('Crear meta'));
      await tester.pumpAndSettle();

      expect(find.text('Este campo es obligatorio'), findsOneWidget);
      expect(controller.created, isEmpty);
    });

    testWidgets('empty target creates a fondo libre goal', (tester) async {
      final controller = _FakeProjectController();
      await _pumpPushedForm(tester, controller);

      await tester.enterText(_field('Nombre'), 'Viaje');
      await tester.ensureVisible(find.text('Crear meta'));
      await tester.tap(find.text('Crear meta'));
      await tester.pumpAndSettle();

      expect(controller.created, hasLength(1));
      expect(controller.lastCreatedTarget, isNull);
      expect(controller.lastCreatedDeadline, isNull);
      expect(find.text('Meta creada'), findsOneWidget);
      // Popped back to the previous route.
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Nueva meta'), findsNothing);
    });

    testWidgets('rejects a zero target and does not submit', (tester) async {
      final controller = _FakeProjectController();
      await _pumpForm(tester, controller);

      await tester.enterText(_field('Nombre'), 'Viaje');
      await tester.enterText(_field('Monto objetivo (opcional)'), '0');
      await tester.ensureVisible(find.text('Crear meta'));
      await tester.tap(find.text('Crear meta'));
      await tester.pumpAndSettle();

      expect(find.text('El monto debe ser mayor a 0'), findsOneWidget);
      expect(controller.created, isEmpty);
    });

    testWidgets('persists a valid target', (tester) async {
      final controller = _FakeProjectController();
      await _pumpPushedForm(tester, controller);

      await tester.enterText(_field('Nombre'), 'Viaje');
      await tester.enterText(_field('Monto objetivo (opcional)'), '1500');
      await tester.ensureVisible(find.text('Crear meta'));
      await tester.tap(find.text('Crear meta'));
      await tester.pumpAndSettle();

      expect(controller.lastCreatedTarget, 1500);
    });

    testWidgets('cancel pops back without creating', (tester) async {
      final controller = _FakeProjectController();
      await _pumpPushedForm(tester, controller);

      await tester.ensureVisible(find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.text('Start'), findsOneWidget);
      expect(controller.created, isEmpty);
    });
  });

  group('ProjectFormView edit', () {
    testWidgets('prefills name, target, deadline and description', (
      tester,
    ) async {
      await _pumpForm(
        tester,
        _FakeProjectController(),
        child: ProjectFormView(project: _editedProject),
      );

      expect(find.text('Editar meta'), findsOneWidget);
      expect(_controllerOf(tester, 'Nombre').text, 'Vacaciones');
      expect(
        _controllerOf(tester, 'Monto objetivo (opcional)').text,
        '1.000,00',
      );
      expect(
        _controllerOf(tester, 'Fecha límite (opcional)').text,
        '15 de marzo 2027',
      );
      expect(_controllerOf(tester, 'Descripción (opcional)').text, 'Playa');
      expect(
        find.widgetWithText(ElevatedButton, 'Guardar cambios'),
        findsOneWidget,
      );
    });

    testWidgets('"Quitar fecha" clears the optional deadline', (tester) async {
      final controller = _FakeProjectController();
      await _pumpPushedForm(
        tester,
        controller,
        child: ProjectFormView(project: _editedProject),
      );

      expect(find.byTooltip('Quitar fecha'), findsOneWidget);

      await tester.tap(find.byTooltip('Quitar fecha'));
      await tester.pumpAndSettle();

      expect(_controllerOf(tester, 'Fecha límite (opcional)').text, isEmpty);
      expect(find.byTooltip('Quitar fecha'), findsNothing);

      await tester.ensureVisible(find.text('Guardar cambios'));
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();

      expect(controller.updatedIds, [7]);
      expect(controller.updatedNames, ['Vacaciones']);
      expect(controller.lastUpdatedDeadline, isNull);
    });

    testWidgets('saves, shows the snackbar and pops back', (tester) async {
      final controller = _FakeProjectController();
      await _pumpPushedForm(
        tester,
        controller,
        child: ProjectFormView(project: _editedProject),
      );

      await tester.ensureVisible(find.text('Guardar cambios'));
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();

      expect(controller.updatedIds, [7]);
      // Editar conserva el status del proyecto.
      expect(controller.updatedStatuses, [ProjectStatus.active]);
      expect(find.text('Meta actualizada'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Editar meta'), findsNothing);
    });
  });
}
