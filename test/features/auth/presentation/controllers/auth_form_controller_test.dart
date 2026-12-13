import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_form_controller.dart';
import 'package:biyuya/src/features/auth/provider/auth_repository_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:multiple_result/multiple_result.dart';

class MockAuthRepository extends Mock implements AuthRepositoryBase {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockAuthRepository mockRepo;

  setUp(() {
    mockRepo = MockAuthRepository();
  });

  ProviderContainer createContainer() {
    return ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(mockRepo)],
    );
  }

  group('AuthFormController', () {
    // ── build ──────────────────────────────────────────────────────────────
    test('initial state is AsyncData(null)', () {
      final container = createContainer();
      addTearDown(container.dispose);

      final state = container.read(authFormControllerProvider);
      expect(state, isA<AsyncData<void>>());
    });

    // ── login ──────────────────────────────────────────────────────────────
    group('login', () {
      test(
        'sets loading during login, then AsyncData(null) on success',
        () async {
          final completer = Completer<void>();
          when(
            () => mockRepo.signInWithEmailPassword(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenAnswer((_) async {
            await completer.future;
            return const Success<UserProfile, AuthFailure>(
              UserProfile(id: '1', name: 'T', lastName: 'U'),
            );
          });

          final container = createContainer();
          addTearDown(container.dispose);

          final notifier = container.read(authFormControllerProvider.notifier);

          // Start login (async).
          final loginFuture = notifier.login(email: '[EMAIL]', password: 'p');

          // State should now be loading.
          final loadingState = container.read(authFormControllerProvider);
          expect(loadingState, isA<AsyncLoading<void>>());

          // Resolve the future.
          completer.complete();
          await loginFuture;

          // After success, state resets to AsyncData(null) so the button
          // becomes enabled again (the caller navigates elsewhere).
          final afterState = container.read(authFormControllerProvider);
          expect(afterState, isA<AsyncData<void>>());

          verify(
            () => mockRepo.signInWithEmailPassword(
              email: '[EMAIL]',
              password: 'p',
            ),
          ).called(1);
        },
      );

      test('sets AsyncError on failure', () async {
        when(
          () => mockRepo.signInWithEmailPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => const Error(AuthFailure('Invalid credentials')),
        );

        final container = createContainer();
        addTearDown(container.dispose);

        final notifier = container.read(authFormControllerProvider.notifier);
        await notifier.login(email: '[EMAIL]', password: 'wrong');

        final state = container.read(authFormControllerProvider);
        expect(state.hasError, isTrue);
        expect(state.error, isA<AuthFailure>());
      });

      test('error carries the failure object', () async {
        when(
          () => mockRepo.signInWithEmailPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => const Error(AuthFailure('Email already registered')),
        );

        final container = createContainer();
        addTearDown(container.dispose);

        final notifier = container.read(authFormControllerProvider.notifier);
        await notifier.login(email: '[EMAIL]', password: 'p');

        final state = container.read(authFormControllerProvider);
        expect(state, isA<AsyncError<void>>());
      });
    });

    // ── register ───────────────────────────────────────────────────────────
    group('register', () {
      test(
        'sets loading during registration, then AsyncData(null) on success',
        () async {
          final completer = Completer<void>();
          when(
            () => mockRepo.signUpWithEmailPassword(
              email: any(named: 'email'),
              password: any(named: 'password'),
              name: any(named: 'name'),
              lastName: any(named: 'lastName'),
              acceptedTerms: any(named: 'acceptedTerms'),
            ),
          ).thenAnswer((_) async {
            await completer.future;
            return const Success<UserProfile, AuthFailure>(
              UserProfile(id: '1', name: 'Jane', lastName: 'Doe'),
            );
          });

          final container = createContainer();
          addTearDown(container.dispose);

          final notifier = container.read(authFormControllerProvider.notifier);

          final regFuture = notifier.register(
            email: '[EMAIL]',
            password: 'pass123',
            name: 'Jane',
            lastName: 'Doe',
            acceptedTerms: true,
          );

          expect(
            container.read(authFormControllerProvider),
            isA<AsyncLoading<void>>(),
          );

          completer.complete();
          await regFuture;

          final state = container.read(authFormControllerProvider);
          expect(state, isA<AsyncData<void>>());
        },
      );

      test('sets AsyncError on registration failure', () async {
        when(
          () => mockRepo.signUpWithEmailPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
            name: any(named: 'name'),
            lastName: any(named: 'lastName'),
            acceptedTerms: any(named: 'acceptedTerms'),
          ),
        ).thenAnswer(
          (_) async => const Error(AuthFailure('Email already in use')),
        );

        final container = createContainer();
        addTearDown(container.dispose);

        final notifier = container.read(authFormControllerProvider.notifier);
        await notifier.register(
          email: '[EMAIL]',
          password: 'pass123',
          name: 'Jane',
          lastName: 'Doe',
          acceptedTerms: true,
        );

        final state = container.read(authFormControllerProvider);
        expect(state.hasError, isTrue);
        expect(state.error, isA<AuthFailure>());
      });
    });

    // ── email validation boundary ──────────────────────────────────────────
    group('email validation boundary', () {
      test(
        'controller accepts empty email – validation lives in UI layer',
        () async {
          when(
            () => mockRepo.signInWithEmailPassword(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenAnswer(
            (_) async => const Success<UserProfile, AuthFailure>(
              UserProfile(id: '1', name: '', lastName: ''),
            ),
          );

          final container = createContainer();
          addTearDown(container.dispose);

          final notifier = container.read(authFormControllerProvider.notifier);
          expect(
            () => notifier.login(email: '', password: 'pass'),
            returnsNormally,
          );
        },
      );

      test('controller accepts valid email format', () async {
        when(
          () => mockRepo.signInWithEmailPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => const Success<UserProfile, AuthFailure>(
            UserProfile(id: '1', name: 'X', lastName: 'Y'),
          ),
        );

        final container = createContainer();
        addTearDown(container.dispose);

        final notifier = container.read(authFormControllerProvider.notifier);
        expect(
          () => notifier.login(email: 'valid@example.com', password: 'pass'),
          returnsNormally,
        );
      });
    });
  });
}
