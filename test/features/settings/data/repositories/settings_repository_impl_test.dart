import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/data/models/user_settings_model.dart';
import 'package:biyuya/src/features/settings/data/repositories/settings_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _MockSupabaseClient extends Mock implements supabase.SupabaseClient {}

class _MockAuthClient extends Mock implements supabase.GoTrueClient {}

class _MockUser extends Mock implements supabase.User {}

class _MockQueryBuilder extends Mock implements supabase.SupabaseQueryBuilder {}

class _MockFilterBuilder extends Mock
    implements supabase.PostgrestFilterBuilder<supabase.PostgrestList> {}

class _MockMaybeSingleBuilder extends Mock
    implements supabase.PostgrestTransformBuilder<Map<String, dynamic>?> {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockSupabaseClient client;
  late _MockAuthClient auth;
  late SettingsRepositoryImpl repository;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    registerFallbackValue(<String, dynamic>{});
    client = _MockSupabaseClient();
    auth = _MockAuthClient();
    when(() => client.auth).thenReturn(auth);
    repository = SettingsRepositoryImpl(client);
  });

  void stubCurrentUser(String? userId) {
    if (userId == null) {
      when(() => auth.currentUser).thenReturn(null);
      return;
    }
    final user = _MockUser();
    when(() => user.id).thenReturn(userId);
    when(() => auth.currentUser).thenReturn(user);
  }

  void stubSettingsRow({
    required String userId,
    required Future<Map<String, dynamic>?> Function() response,
  }) {
    final queryBuilder = _MockQueryBuilder();
    final filterBuilder = _MockFilterBuilder();
    final transformBuilder = _MockMaybeSingleBuilder();
    when(() => client.from('user_settings')).thenAnswer((_) => queryBuilder);
    when(queryBuilder.select).thenAnswer((_) => filterBuilder);
    when(
      () => filterBuilder.eq('user_id', userId),
    ).thenAnswer((_) => filterBuilder);
    when(filterBuilder.maybeSingle).thenAnswer((_) => transformBuilder);
    when(
      () => transformBuilder.timeout(kNetworkTimeout),
    ).thenAnswer((_) => response());
  }

  group('SettingsRepositoryImpl.getSettings cache', () {
    test('network success returns settings and writes cache', () async {
      stubCurrentUser('user-1');
      stubSettingsRow(
        userId: 'user-1',
        response: () async => const <String, dynamic>{
          'debt_settlement_enabled': true,
          'month_projection_enabled': true,
        },
      );

      final result = await repository.getSettings();

      expect(result.isSuccess(), isTrue);
      final settings = result.when((s) => s, (_) => null);
      expect(settings!.debtSettlementEnabled, isTrue);
      expect(settings.monthProjectionEnabled, isTrue);

      final cached = await const SettingsCache().load('user-1');
      expect(cached, isNotNull);
      expect(cached!.debtSettlementEnabled, isTrue);
      expect(cached.monthProjectionEnabled, isTrue);
    });

    test('no signed-in user returns defaults without querying', () async {
      stubCurrentUser(null);

      final result = await repository.getSettings();

      expect(result.isSuccess(), isTrue);
      expect(result.when((s) => s, (_) => null), const UserSettingsModel());
      verifyNever(() => client.from(any()));
    });

    test(
      'network failure with cached settings for same user falls back',
      () async {
        const cached = UserSettingsModel(debtSettlementEnabled: true);
        await const SettingsCache().save('user-1', cached);
        stubCurrentUser('user-1');
        stubSettingsRow(
          userId: 'user-1',
          response: () =>
              Future<Map<String, dynamic>?>.error(Exception('offline')),
        );

        final result = await repository.getSettings();

        expect(result.isSuccess(), isTrue);
        expect(result.when((s) => s, (_) => null), cached);
      },
    );

    test('network failure ignores cache from another user_id', () async {
      await const SettingsCache().save(
        'other-user',
        const UserSettingsModel(debtSettlementEnabled: true),
      );
      stubCurrentUser('user-1');
      stubSettingsRow(
        userId: 'user-1',
        response: () =>
            Future<Map<String, dynamic>?>.error(Exception('offline')),
      );

      final result = await repository.getSettings();

      expect(result.isError(), isTrue);
    });

    test('network failure without cache returns error', () async {
      stubCurrentUser('user-1');
      stubSettingsRow(
        userId: 'user-1',
        response: () =>
            Future<Map<String, dynamic>?>.error(Exception('offline')),
      );

      final result = await repository.getSettings();

      expect(result.isError(), isTrue);
    });
  });

  group('SettingsRepositoryImpl.saveSettings cache', () {
    void stubUpsertSuccess() {
      final queryBuilder = _MockQueryBuilder();
      final filterBuilder = _MockFilterBuilder();
      when(() => client.from('user_settings')).thenAnswer((_) => queryBuilder);
      when(
        () => queryBuilder.upsert(any(), onConflict: 'user_id'),
      ).thenAnswer((_) => filterBuilder);
      when(
        () => filterBuilder.timeout(kNetworkTimeout),
      ).thenAnswer((_) async => const <Map<String, dynamic>>[]);
    }

    test('successful save updates the cache for the user', () async {
      stubCurrentUser('user-1');
      await const SettingsCache().save('user-1', const UserSettingsModel());
      stubUpsertSuccess();
      const updated = UserSettingsModel(
        debtSettlementEnabled: true,
        firstStepsDismissed: true,
      );

      final result = await repository.saveSettings(settings: updated);

      expect(result.isSuccess(), isTrue);
      expect(await const SettingsCache().load('user-1'), updated);
    });
  });
}
