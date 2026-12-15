import 'package:biyuya/src/features/categories/domain/entities/category.dart';

class CategoryModel extends Category {
  const CategoryModel({
    required super.id,
    required super.name,
    required super.householdId,
    required super.createdAt,
    super.color,
    super.icon,
    super.budgetAmount,
    super.kind,
  });

  factory CategoryModel.fromJson(Map<String, dynamic> json) {
    // `kind` ausente/desconocido ⇒ expense (nunca excluida de totales).
    final resolvedKind = _resolveKind(json['kind'] as String?);

    return CategoryModel(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String,
      color: json['color'] as String?,
      icon: json['icon'] as String?,
      householdId: (json['household_id'] as num).toInt(),
      createdAt: DateTime.parse(json['created_at'] as String),
      budgetAmount: (json['budget_amount'] as num?)?.toDouble(),
      kind: resolvedKind,
    );
  }

  /// Resolve the canonical [CategoryKind] for a row.
  ///
  /// Un `kind` válido se mapea tal cual; null o desconocido ⇒
  /// [CategoryKind.expense] (nunca excluida de totales).
  static CategoryKind _resolveKind(String? rawKind) {
    if (rawKind != null && rawKind.isNotEmpty) {
      return CategoryKind.fromJson(rawKind);
    }
    return CategoryKind.expense;
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'color': color,
      'icon': icon,
      'household_id': householdId,
      'budget_amount': budgetAmount,
      'kind': kind?.toJson(),
    };
  }
}
