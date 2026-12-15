import 'package:material_ui/material_ui.dart';

/// Categorías por defecto sembradas al crear un hogar.
///
/// Los iconos se resuelven desde la clase Icons de Flutter para que los
/// codePoints sean siempre correctos; se envían al RPC `create_household`
/// como strings decimales.
class DefaultCategory {
  const DefaultCategory({
    required this.name,
    required this.color,
    required this.icon,
    this.kind,
  });

  final String name;
  final String color;
  final int icon;
  final String? kind;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'color': color,
    'icon': icon.toString(),
    'kind': kind,
  };
}

final List<DefaultCategory> defaultCategories = <DefaultCategory>[
  // --- Gastos ---
  DefaultCategory(
    name: 'Alimentos',
    color: '#F44336',
    icon: Icons.restaurant.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Transporte',
    color: '#2196F3',
    icon: Icons.directions_bus.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Vivienda',
    color: '#9C27B0',
    icon: Icons.home.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Servicios',
    color: '#FF9800',
    icon: Icons.bolt.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Salud',
    color: '#4CAF50',
    icon: Icons.medical_services.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Ocio',
    color: '#E91E63',
    icon: Icons.sports_esports.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Educación',
    color: '#3F51B5',
    icon: Icons.school.codePoint,
    kind: 'expense',
  ),
  DefaultCategory(
    name: 'Otros',
    color: '#607D8B',
    icon: Icons.category.codePoint,
    kind: 'expense',
  ),
  // --- Ingresos ---
  DefaultCategory(
    name: 'Sueldo',
    color: '#00BCD4',
    icon: Icons.account_balance_wallet.codePoint,
    kind: 'income',
  ),
  DefaultCategory(
    name: 'Freelance',
    color: '#FF5722',
    icon: Icons.work.codePoint,
    kind: 'income',
  ),
  DefaultCategory(
    name: 'Ventas',
    color: '#8BC34A',
    icon: Icons.store.codePoint,
    kind: 'income',
  ),
  DefaultCategory(
    name: 'Reembolsos',
    color: '#795548',
    icon: Icons.replay.codePoint,
    kind: 'income',
  ),
  DefaultCategory(
    name: 'Otros ingresos',
    color: '#9E9E9E',
    icon: Icons.attach_money.codePoint,
    kind: 'income',
  ),
];
