import 'package:biyuya/src/core/domain/failure.dart';
import 'package:biyuya/src/features/categories/domain/entities/category.dart';
import 'package:biyuya/src/features/reports/domain/entities/monthly_report.dart';
import 'package:biyuya/src/features/reports/domain/entities/weekly_report.dart';
import 'package:equatable/equatable.dart';
import 'package:multiple_result/multiple_result.dart';

class ReportFailure extends Equatable implements Failure {
  const ReportFailure(this.message);
  @override
  final String message;

  @override
  List<Object?> get props => [message];

  @override
  String toString() => message;
}

abstract interface class ReportRepositoryBase {
  /// Obtiene el reporte mensual de gastos del household
  Future<Result<MonthlyReport, ReportFailure>> getMonthlyReport({
    required int householdId,
    required int year,
    required int month,
    required List<Category> categories,
  });

  /// Obtiene el reporte semanal de gastos del household.
  ///
  /// [weekStart] es el primer día de la semana; la semana cubre
  /// `[weekStart, weekStart + 7 días)`.
  Future<Result<WeeklyReport, ReportFailure>> getWeeklyReport({
    required int householdId,
    required DateTime weekStart,
    required List<Category> categories,
  });
}
