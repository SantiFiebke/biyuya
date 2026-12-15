import 'package:biyuya/src/core/network/supabase_client_provider.dart';
import 'package:biyuya/src/features/incomes/data/repositories/income_repository_impl.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'income_repository_provider.g.dart';

@riverpod
IncomeRepositoryBase incomeRepository(Ref ref) {
  final supabaseClient = ref.watch(supabaseClientProvider);
  return IncomeRepositoryImpl(supabaseClient);
}
