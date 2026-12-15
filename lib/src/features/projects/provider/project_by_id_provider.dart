import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/provider/project_repository_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'project_by_id_provider.g.dart';

/// Un proyecto por id. Auto-dispose per-id cache.
///
/// `null` solo cuando el repositorio confirma que no existe (la UI muestra
/// "no encontrada"). Un fallo del repositorio se re-lanza como [StateError]
/// para que el provider emita `AsyncError` y el detalle muestre el error real
/// con reintento, en vez de mentir "no encontrada".
@riverpod
class ProjectById extends _$ProjectById {
  @override
  Future<Project?> build({required int id}) async {
    final repository = ref.watch(projectRepositoryProvider);
    final result = await repository.getProjectById(id: id);
    return result.when<Project?>(
      (data) => data,
      (failure) => throw StateError(failure.message),
    );
  }
}
