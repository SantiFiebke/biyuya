import 'package:biyuya/src/features/auth/domain/repositories/auth_repository_base.dart';
import 'package:biyuya/src/features/categories/domain/repositories/category_repository_base.dart';
import 'package:biyuya/src/features/expenses/domain/repositories/expense_repository_base.dart';
import 'package:biyuya/src/features/incomes/domain/repositories/income_repository_base.dart';
import 'package:biyuya/src/features/projects/domain/repositories/project_repository_base.dart';

/// Traduce un error de dominio a un mensaje accionable para el usuario.
///
/// Se mapea por TIPO de failure: los `Failure.message` del repo son técnicos y
/// nunca se muestran crudos. Los únicos errores de red identificables por tipo
/// son los `AuthFailure` transitorios (timeout / sin conexión).
String friendlyError(Object error) => switch (error) {
  ExpenseFailure() =>
    'No se pudo completar la operación con el gasto. Intentá de nuevo.',
  IncomeFailure() =>
    'No se pudo completar la operación con el ingreso. Intentá de nuevo.',
  CategoryFailure() =>
    'No se pudo completar la operación con la categoría. Intentá de nuevo.',
  ProjectFailure() =>
    'No se pudo completar la operación con el proyecto. Intentá de nuevo.',
  AuthFailure(:final isTransient) when isTransient =>
    'Sin conexión. Revisá tu internet e intentá de nuevo.',
  AuthFailure() => 'Tu sesión expiró. Volvé a iniciar sesión.',
  _ => 'Algo salió mal. Intentá de nuevo.',
};
