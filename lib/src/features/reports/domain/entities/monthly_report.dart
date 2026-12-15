import 'package:biyuya/src/features/reports/domain/entities/category_breakdown.dart';
import 'package:equatable/equatable.dart';

class MonthlyReport extends Equatable {
  const MonthlyReport({
    required this.total,
    required this.previousTotal,
    required this.variation,
    required this.categoryBreakdowns,
    required this.year,
    required this.month,
    this.incomeTotal = 0,
    this.incomeBreakdowns = const [],
  });

  final double total;
  final double previousTotal;
  final double variation; // percentage change vs previous month
  final List<CategoryBreakdown> categoryBreakdowns;
  final int year;
  final int month;

  /// Ingresos computables del mes (categorías kind == income).
  final double incomeTotal;

  /// Desglose de [incomeTotal] por categoría (`isExpense: false`).
  final List<CategoryBreakdown> incomeBreakdowns;

  /// Neto del mes: ingresos menos gastos (puede ser negativo).
  double get net => incomeTotal - total;

  bool get hasPreviousData => previousTotal > 0;
  bool get isIncrease => variation > 0;

  @override
  List<Object?> get props => [
    total,
    previousTotal,
    variation,
    categoryBreakdowns,
    year,
    month,
    incomeTotal,
    incomeBreakdowns,
  ];
}
