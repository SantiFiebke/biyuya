import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/settings/data/local/settings_cache.dart';
import 'package:biyuya/src/features/settings/data/models/user_settings_model.dart';
import 'package:biyuya/src/features/settings/domain/entities/user_settings.dart';
import 'package:biyuya/src/features/settings/domain/repositories/settings_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class SettingsRepositoryImpl implements SettingsRepositoryBase {
  const SettingsRepositoryImpl(
    this._client, [
    this._cache = const SettingsCache(),
  ]);

  final supabase.SupabaseClient _client;
  final SettingsCache _cache;

  @override
  Future<Result<UserSettings, SettingsFailure>> getSettings() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      return Success(UserSettingsModel.defaults());
    }

    try {
      final data = await _client
          .from('user_settings')
          .select()
          .eq('user_id', uid)
          .maybeSingle()
          .timeout(kNetworkTimeout);

      final settings = data == null
          ? UserSettingsModel.defaults()
          : UserSettingsModel.fromJson(data);
      await _cache.save(uid, settings);
      return Success(settings);
    } on Exception catch (e) {
      final cached = await _cache.load(uid);
      if (cached != null) {
        return Success(cached);
      }
      return Error(SettingsFailure('Error al obtener la configuración: $e'));
    }
  }

  @override
  Future<Result<void, SettingsFailure>> saveSettings({
    required UserSettings settings,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      return const Error(
        SettingsFailure('No hay sesión activa para guardar la configuración.'),
      );
    }

    try {
      await _client
          .from('user_settings')
          .upsert({
            'user_id': uid,
            'debt_settlement_enabled': settings.debtSettlementEnabled,
            'month_projection_enabled': settings.monthProjectionEnabled,
            'debt_settlement_explainer_seen':
                settings.debtSettlementExplainerSeen,
            'month_projection_explainer_seen':
                settings.monthProjectionExplainerSeen,
            'first_steps_dismissed': settings.firstStepsDismissed,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }, onConflict: 'user_id')
          .timeout(kNetworkTimeout);
      await _cache.save(uid, settings);
      return const Success(null);
    } on Exception catch (e) {
      return Error(SettingsFailure('Error al guardar la configuración: $e'));
    }
  }
}
