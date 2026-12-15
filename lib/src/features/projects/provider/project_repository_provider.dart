import 'package:biyuya/src/core/network/supabase_client_provider.dart';
import 'package:biyuya/src/features/projects/data/repositories/project_repository_impl.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'project_repository_provider.g.dart';

@riverpod
ProjectRepositoryBase projectRepository(Ref ref) {
  final supabaseClient = ref.watch(supabaseClientProvider);
  return ProjectRepositoryImpl(supabaseClient);
}
