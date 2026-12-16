import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/auth_repository_provider.dart';
import 'package:biyuya/src/features/auth/provider/household_members_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multiple_result/multiple_result.dart' as mr;
import 'package:shared_preferences/shared_preferences.dart';

/// Serves the queued results in order; the last one repeats on further calls.
class _FakeAuthRepository extends Fake implements AuthRepositoryBase {
  new(this._results, {this.delay});

  final List<mr.Result<List<UserProfile>, AuthFailure>> _results;

  /// Held back so the cache-first test proves the cached list is served
  /// before the repository answers.
  final Future<void>? delay;
  int calls = 0;
  int? lastHouseholdId;

  @override
  Future<mr.Result<List<UserProfile>, AuthFailure>> getHouseholdMembers({
    required int householdId,
  }) async {
    calls++;
    lastHouseholdId = householdId;
    final result =
        _results[calls - 1 < _results.length ? calls - 1 : _results.length - 1];
    await delay;
    return result;
  }
}

class _FakeSession extends AuthSessionController {
  new(this._householdId);

  final String? _householdId;

  @override
  FutureOr<UserProfile?> build() => UserProfile(
    id: 'test-user-id',
    name: 'Test',
    lastName: 'User',
    householdId: _householdId,
  );
}

/// UserProfileModel and UserProfile are not `==` (Equatable compares
/// runtimeType); a cache-served list holds models, so compare props.
List<List<Object?>> _props(List<UserProfile> members) => [
  for (final member in members) member.props,
];

ProviderContainer _container({
  required String? householdId,
  required AuthRepositoryBase repository,
}) {
  final container = ProviderContainer(
    overrides: [
      authSessionControllerProvider.overrideWith(
        () => _FakeSession(householdId),
      ),
      authRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  const cached = <UserProfile>[
    UserProfile(id: 'a', name: 'Ana', lastName: 'Perez', householdId: '1'),
  ];

  const fresh = <UserProfile>[
    UserProfile(id: 'a', name: 'Ana', lastName: 'Perez', householdId: '1'),
    UserProfile(id: 'c', name: 'Caro', lastName: 'Diaz', householdId: '1'),
  ];

  const members = <UserProfile>[
    UserProfile(id: 'a', name: 'Ana', lastName: 'Perez', householdId: '1'),
    UserProfile(id: 'b', name: 'Beto', lastName: 'Gomez', householdId: '1'),
  ];

  group('householdMembersProvider', () {
    test('returns empty list when session has no householdId', () async {
      final repository = _FakeAuthRepository([
        const mr.Success<List<UserProfile>, AuthFailure>(<UserProfile>[]),
      ]);
      final container = _container(householdId: null, repository: repository);

      final result = await container.read(householdMembersProvider.future);

      expect(result, isEmpty);
      expect(repository.calls, 0);
    });

    test('returns members when householdId is present', () async {
      final repository = _FakeAuthRepository([
        const mr.Success<List<UserProfile>, AuthFailure>(members),
      ]);
      final container = _container(householdId: '1', repository: repository);

      final result = await container.read(householdMembersProvider.future);

      expect(result, members);
      expect(repository.calls, 1);
      expect(repository.lastHouseholdId, 1);
    });

    test('exposes AsyncError when repository returns a failure', () async {
      final repository = _FakeAuthRepository([
        const mr.Error<List<UserProfile>, AuthFailure>(AuthFailure('boom')),
      ]);
      final container = _container(householdId: '1', repository: repository)
        // Kick off the provider build and let async work settle.
        ..listen(householdMembersProvider, (_, _) {});
      await pumpEventQueue();

      final state = container.read(householdMembersProvider);
      expect(state.hasError, isTrue);
      expect(state.error, isA<StateError>());
    });
  });

  group('householdMembersProvider cache-first', () {
    test('serves the cached list without waiting for the repository', () async {
      await const HouseholdCache().saveMembers(1, cached);
      final never = Completer<void>();
      addTearDown(() {
        if (!never.isCompleted) {
          never.complete();
        }
      });
      final repository = _FakeAuthRepository([
        const mr.Success<List<UserProfile>, AuthFailure>(fresh),
      ], delay: never.future);
      final container = _container(householdId: '1', repository: repository)
        ..listen(householdMembersProvider, (_, _) {});

      expect(
        _props(await container.read(householdMembersProvider.future)),
        _props(cached),
      );
    });

    test('background refresh swaps the cached list when it differs', () async {
      await const HouseholdCache().saveMembers(1, cached);
      final repository = _FakeAuthRepository([
        const mr.Success<List<UserProfile>, AuthFailure>(fresh),
      ]);
      final container = _container(householdId: '1', repository: repository)
        ..listen(householdMembersProvider, (_, _) {});

      expect(
        _props(await container.read(householdMembersProvider.future)),
        _props(cached),
      );
      await pumpEventQueue();

      expect(
        _props(container.read(householdMembersProvider).value!),
        _props(fresh),
      );
      expect(
        _props((await const HouseholdCache().loadMembers(1))!),
        _props(fresh),
      );
      expect(repository.lastHouseholdId, 1);
    });

    test('a failed background refresh keeps the cached list', () async {
      await const HouseholdCache().saveMembers(1, cached);
      final repository = _FakeAuthRepository([
        const mr.Error<List<UserProfile>, AuthFailure>(AuthFailure('offline')),
      ]);
      final container = _container(householdId: '1', repository: repository)
        ..listen(householdMembersProvider, (_, _) {});

      expect(
        _props(await container.read(householdMembersProvider.future)),
        _props(cached),
      );
      await pumpEventQueue();

      final state = container.read(householdMembersProvider);
      expect(_props(state.value!), _props(cached));
      expect(state.hasError, isFalse);
      expect(
        _props((await const HouseholdCache().loadMembers(1))!),
        _props(cached),
      );
    });

    test('a cache entry for another household is ignored', () async {
      await const HouseholdCache().saveMembers(2, cached);
      final repository = _FakeAuthRepository([
        const mr.Success<List<UserProfile>, AuthFailure>(fresh),
      ]);
      final container = _container(householdId: '1', repository: repository)
        ..listen(householdMembersProvider, (_, _) {});

      expect(
        _props(await container.read(householdMembersProvider.future)),
        _props(fresh),
      );
      await pumpEventQueue();

      expect(
        _props(container.read(householdMembersProvider).value!),
        _props(fresh),
      );
      expect(
        _props((await const HouseholdCache().loadMembers(1))!),
        _props(fresh),
      );
    });
  });
}
