import 'package:biyuya/src/core/domain/failure.dart';
import 'package:biyuya/src/features/incomes/domain/entities/income.dart';
import 'package:equatable/equatable.dart';
import 'package:multiple_result/multiple_result.dart';

class IncomeFailure extends Equatable implements Failure {
  const IncomeFailure(this.message);

  @override
  final String message;

  @override
  List<Object?> get props => [message];

  @override
  String toString() => message;
}

abstract interface class IncomeRepositoryBase {
  /// Obtiene todos los ingresos del household del usuario
  Future<Result<List<Income>, IncomeFailure>> getIncomes({
    required int householdId,
  });

  /// Obtiene ingresos de un mes específico del household
  Future<Result<List<Income>, IncomeFailure>> getIncomesByMonth({
    required int householdId,
    required int year,
    required int month,
  });

  /// Obtiene una página de ingresos del household (server-side pagination),
  /// ordenada por fecha descendente, con filtros opcionales.
  Future<Result<List<Income>, IncomeFailure>> getIncomesPage({
    required int householdId,
    required int limit,
    required int offset,
    int? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? userUuid,
  });

  /// Crea un nuevo ingreso
  Future<Result<Income, IncomeFailure>> createIncome({
    required double amount,
    required DateTime date,
    required int householdId,
    required int categoryId,
    required String userUuid,
    String? description,
    String? clientId,
  });

  /// Actualiza un ingreso existente
  Future<Result<Income, IncomeFailure>> updateIncome({
    required int id,
    required double amount,
    required DateTime date,
    required int categoryId,
    String? description,
  });

  /// Elimina un ingreso
  Future<Result<void, IncomeFailure>> deleteIncome({required int id});

  /// Obtiene un ingreso por su ID (para vistas de detalle individuales).
  Future<Result<Income?, IncomeFailure>> getIncomeById({required int id});
}
