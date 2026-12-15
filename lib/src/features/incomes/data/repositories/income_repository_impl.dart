import 'package:biyuya/src/core/network/network_timeout.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:biyuya/src/features/incomes/domain/models/income_model.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:multiple_result/multiple_result.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class IncomeRepositoryImpl implements IncomeRepositoryBase {
  const IncomeRepositoryImpl(this._client);

  final supabase.SupabaseClient _client;

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomes({
    required int householdId,
  }) async {
    try {
      final data = await _client
          .from('incomes')
          .select('*, profiles(name)')
          .eq('household_id', householdId)
          .order('date')
          .timeout(kNetworkTimeout);

      final incomes = data.map(IncomeModel.fromJson).toList();
      return Success(incomes);
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al obtener ingresos: $e'));
    }
  }

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  }) async {
    try {
      final startDate = DateTime(year, month);
      final endDate = DateTime(year, month + 1, 0, 23, 59, 59);

      final data = await _client
          .from('incomes')
          .select('*, profiles(name)')
          .eq('household_id', householdId)
          .gte('date', startDate.toIso8601String())
          .lte('date', endDate.toIso8601String())
          .order('date')
          .timeout(kNetworkTimeout);

      final incomes = data.map(IncomeModel.fromJson).toList();
      return Success(incomes);
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al obtener ingresos del mes: $e'));
    }
  }

  @override
  Future<Result<List<Income>, IncomeFailure>> getIncomesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  }) async {
    try {
      var query = _client
          .from('incomes')
          .select('*, profiles(name)')
          .eq('household_id', householdId);

      if (categoryId != null) {
        query = query.eq('category_id', categoryId);
      }
      if (startDate != null) {
        query = query.gte('date', startDate.toIso8601String());
      }
      if (endDate != null) {
        query = query.lte('date', endDate.toIso8601String());
      }
      if (userUuid != null) {
        query = query.eq('user_uuid', userUuid);
      }

      final data = await query
          .order('date', ascending: false)
          .range(offset, offset + limit - 1)
          .timeout(kNetworkTimeout);

      final incomes = data.map(IncomeModel.fromJson).toList();
      return Success(incomes);
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al obtener página de ingresos: $e'));
    }
  }

  @override
  Future<Result<Income, IncomeFailure>> createIncome({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  }) async {
    try {
      final data = await _client
          .from('incomes')
          .upsert({
            'amount': amount,
            'date': date.toIso8601String(),
            'description': description,
            'household_id': householdId,
            'category_id': categoryId,
            'user_uuid': userUuid,
            'client_id': clientId,
          }, onConflict: 'client_id')
          .select('*, profiles(name)')
          .single()
          .timeout(kNetworkTimeout);

      return Success(IncomeModel.fromJson(data));
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al crear ingreso: $e'));
    }
  }

  @override
  Future<Result<Income, IncomeFailure>> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  }) async {
    try {
      final data = await _client
          .from('incomes')
          .update({
            'amount': amount,
            'date': date.toIso8601String(),
            'description': description,
            'category_id': categoryId,
            'last_modified_at': DateTime.now().toIso8601String(),
          })
          .eq('id', id)
          .select('*, profiles(name)')
          .single()
          .timeout(kNetworkTimeout);

      return Success(IncomeModel.fromJson(data));
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al actualizar ingreso: $e'));
    }
  }

  @override
  Future<Result<void, IncomeFailure>> deleteIncome({required int id}) async {
    try {
      await _client
          .from('incomes')
          .delete()
          .eq('id', id)
          .timeout(kNetworkTimeout);
      return const Success(null);
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al eliminar ingreso: $e'));
    }
  }

  @override
  Future<Result<Income?, IncomeFailure>> getIncomeById({
    required int id,
  }) async {
    try {
      final data = await _client
          .from('incomes')
          .select('*, profiles(name)')
          .eq('id', id)
          .maybeSingle()
          .timeout(kNetworkTimeout);

      if (data == null) {
        return const Success(null);
      }
      return Success(IncomeModel.fromJson(data));
    } on Exception catch (e) {
      return Error(IncomeFailure('Error al obtener ingreso: $e'));
    }
  }
}
