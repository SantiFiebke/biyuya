import 'package:equatable/equatable.dart';

/// Tipo de categoría: gasto o ingreso.
enum CategoryKind {
  /// Categoría de gasto — incluida en totales de gastos.
  expense('expense'),

  /// Categoría de ingreso — excluida de totales de gastos, incluida en ingresos.
  income('income');

  const CategoryKind(this.value);

  final String value;

  // ignore: sort_constructors_first — factory para migración desde JSON legacy.
  factory CategoryKind.fromJson(String? json) => json != null && json.isNotEmpty
      ? CategoryKind.values.firstWhere(
          (e) => e.value == json,
          orElse: () => CategoryKind.expense,
        )
      : CategoryKind.expense;

  String toJson() => value;
}

class Category extends Equatable {
  const Category({
    required this.id,
    required this.name,
    required this.householdId,
    required this.createdAt,
    this.color,
    this.icon,
    this.budgetAmount,
    this.kind,
  });

  final int id;
  final String name;
  final String? color;
  final String? icon;
  final int householdId;
  final DateTime createdAt;
  final double? budgetAmount;

  /// Tipo de categoría: expense o income.
  ///
  /// Null se trata como [CategoryKind.expense] (incluida en totales de gastos).
  final CategoryKind? kind;

  @override
  List<Object?> get props => [
    id,
    name,
    color,
    icon,
    householdId,
    createdAt,
    budgetAmount,
    kind,
  ];
}
