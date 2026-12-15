import 'package:biyuya/src/features/incomes/domain/entities/income.dart';

/// Une ingresos sincronizados + pendientes (outbox) ordenados por fecha
/// descendente. Copia primero para no mutar las listas de entrada.
List<Income> mergeIncomesByDateDesc(
  List<Income> synced,
  List<Income> pending,
) => [...synced, ...pending]..sort((a, b) => b.date.compareTo(a.date));

/// Subconjunto de [incomes] que cae en [year]/[month].
List<Income> incomesForMonth(List<Income> incomes, int year, int month) =>
    incomes.where((e) => e.date.year == year && e.date.month == month).toList();
