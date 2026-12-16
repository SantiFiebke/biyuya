import 'dart:async';

import 'package:biyuya/src/core/domain/entities/user_profile.dart';
import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/core/network/supabase_client_provider.dart';
import 'package:biyuya/src/features/auth/data/local/household_cache.dart';
import 'package:biyuya/src/features/auth/domain/entities/household_data.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_session_controller.dart';
import 'package:biyuya/src/features/auth/provider/household_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _MockSupabaseClient extends Mock implements supabase.SupabaseClient;

class _MockQueryBuilder extends Mock implements supabase.SupabaseQueryBuilder;

class _MockFilterBuilder extends Mock
    implements supabase.PostgrestFilterBuilder<supabase.PostgrestList>;

class _MockTransformBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<Map<String, dynamic>>;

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockSupabaseClient client;
  late ProviderContainer container;

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(Duration.zero);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    client = _MockSupabaseClient();
  });

  ProviderContainer createContainer({String? householdId = '1'}) {
    final container = ProviderContainer(
      overrides: [
        authSessionControllerProvider.overrideWith(
          () => _FakeSession(householdId),
        ),
        supabaseClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);
    return container..listen(householdNameProvider, (_, _) {});
  }

  void stubFetchRow(Map<String, dynamic> row) {
    final queryBuilder = _MockQueryBuilder();
    final filterBuilder = _MockFilterBuilder();
    final transformBuilder = _MockTransformBuilder();
    when(() => client.from('households')).thenAnswer((_) => queryBuilder);
    when(() => queryBuilder.select(any())).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.eq('id', 1)).thenAnswer((_) => filterBuilder);
    when(filterBuilder.single).thenAnswer((_) => transformBuilder);
    when(() => transformBuilder.timeout(kNetworkTimeout))
        .thenAnswer((_) async => row);
  }

  void stubRename() {
    final queryBuilder = _MockQueryBuilder();
    final filterBuilder = _MockFilterBuilder();
    when(() => client.from('households')).thenAnswer((_) => queryBuilder);
    when(() => queryBuilder.update(any<Map<String, dynamic>>()))
        .thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.eq('id', 1)).thenAnswer((_) => filterBuilder);
    when(() => filterBuilder.timeout(kNetworkTimeout))
        .thenAnswer((_) async => <Map<String, dynamic>>[]);
  }

  const cached = HouseholdData(name: 'Viejo', inviteCode: 'ABC');

  group('HouseholdName cache-first', () {
    test('returns null when the session has no household', () async {
      container = createContainer(householdId: null);

      expect(await container.read(householdNameProvider.future), isNull);
      verifyNever(() => client.from(any()));
    });

    test('serves the cached household before the remote answers', () async {
      await const HouseholdCache().saveHousehold(1, cached);
      stubFetchRow({'name': 'Nuevo', 'invite_code': 'ABC'});
      container = createContainer();

      expect(await container.read(householdNameProvider.future), cached);

      // Background refresh replaces the value once the remote answered.
      await pumpEventQueue();
      expect(
        container.read(householdNameProvider).value,
        const HouseholdData(name: 'Nuevo', inviteCode: 'ABC'),
      );
    });

    test('a failing refresh keeps the cached household', () async {
      await const HouseholdCache().saveHousehold(1, cached);
      when(() => client.from(any())).thenThrow(Exception('offline'));
      container = createContainer();

      expect(await container.read(householdNameProvider.future), cached);
      await pumpEventQueue();

      expect(container.read(householdNameProvider).value, cached);
      expect(await const HouseholdCache().loadHousehold(1), cached);
    });

    test('fetches and caches the household on a cache miss', () async {
      stubFetchRow({'name': 'Casa', 'invite_code': 'XYZ'});
      container = createContainer();

      expect(
        await container.read(householdNameProvider.future),
        const HouseholdData(name: 'Casa', inviteCode: 'XYZ'),
      );
      expect(
        await const HouseholdCache().loadHousehold(1),
        const HouseholdData(name: 'Casa', inviteCode: 'XYZ'),
      );
    });

    test('ignores a cache entry for another household', () async {
      await const HouseholdCache().saveHousehold(2, cached);
      stubFetchRow({'name': 'Casa', 'invite_code': null});
      container = createContainer();

      expect(
        await container.read(householdNameProvider.future),
        const HouseholdData(name: 'Casa'),
      );
    });
  });

  group('HouseholdName.updateName', () {
    test(
      'updates the cache before invalidating, keeping the invite code',
      () async {
        await const HouseholdCache().saveHousehold(1, cached);
        when(() => client.from(any())).thenThrow(Exception('offline'));
        container = createContainer();
        expect(await container.read(householdNameProvider.future), cached);

        stubRename();
        await container
            .read(householdNameProvider.notifier)
            .updateName('Nuevo');
        await pumpEventQueue();

        expect(
          await const HouseholdCache().loadHousehold(1),
          const HouseholdData(name: 'Nuevo', inviteCode: 'ABC'),
        );
        expect(
          container.read(householdNameProvider).value,
          const HouseholdData(name: 'Nuevo', inviteCode: 'ABC'),
        );
      },
    );

    test('does nothing without a household', () async {
      container = createContainer(householdId: null);

      await container.read(householdNameProvider.notifier).updateName('Nuevo');

      verifyNever(() => client.from(any()));
      expect(await const HouseholdCache().loadHousehold(1), isNull);
    });
  });
}
