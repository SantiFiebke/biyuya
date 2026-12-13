import 'package:biyuya/src/features/auth/provider/auth_repository_provider.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_form_controller.g.dart';

@riverpod
class AuthFormController extends _$AuthFormController {
  @override
  AsyncValue<void> build() {
    return const AsyncData(null);
  }

  Future<void> login({required String email, required String password}) async {
    state = const AsyncLoading();

    final repository = ref.read(authRepositoryProvider);
    final result = await repository.signInWithEmailPassword(
      email: email,
      password: password,
    );

    _handleResult(result);
  }

  Future<void> register({
    required String email,
    required String password,
    required String name,
    required String lastName,
    required bool acceptedTerms,
  }) async {
    state = const AsyncLoading();

    final repository = ref.read(authRepositoryProvider);
    final result = await repository.signUpWithEmailPassword(
      email: email,
      password: password,
      name: name,
      lastName: lastName,
      acceptedTerms: acceptedTerms,
    );

    _handleResult(result);
  }

  void _handleResult<T, E>(Result<T, E> result) {
    result.when(
      (success) {
        state = const AsyncData(null);
      },
      (failure) {
        state = AsyncError(failure as Object, StackTrace.current);
      },
    );
  }
}
