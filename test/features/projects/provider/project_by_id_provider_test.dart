import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

import '../../../helpers/test_helpers.dart';

void main() {
  late MockProjectRepository repository;

  setUp(() {
    repository = MockProjectRepository();
  });

  ProviderContainer createContainer({int projectId = 7}) {
    final container = ProviderContainer(
      overrides: [projectRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    container.listen(projectByIdProvider(id: projectId), (_, _) {});
    return container;
  }

  group('ProjectById', () {
    test('returns the project when found', () async {
      final project = makeProject(id: 7, name: 'Auto');
      when(
        () => repository.getProjectById(id: 7),
      ).thenAnswer((_) async => Success(project));

      final container = createContainer();
      final result = await container.read(projectByIdProvider(id: 7).future);

      expect(result, project);
    });

    test('returns null when the repository reports not found', () async {
      when(
        () => repository.getProjectById(id: 7),
      ).thenAnswer((_) async => const Success<Project?, ProjectFailure>(null));

      final container = createContainer();
      final result = await container.read(projectByIdProvider(id: 7).future);

      expect(result, isNull);
    });

    test('throws StateError on repository error', () async {
      when(() => repository.getProjectById(id: 7)).thenAnswer(
        (_) async =>
            const Error<Project?, ProjectFailure>(ProjectFailure('db error')),
      );

      final container = createContainer();

      await expectLater(
        container.read(projectByIdProvider(id: 7).future),
        throwsA(isA<StateError>()),
      );
    });
  });
}
