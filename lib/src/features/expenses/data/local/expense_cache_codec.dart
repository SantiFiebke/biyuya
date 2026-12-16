import 'package:biyuya/src/features/expenses/domain/entities/expense.dart';

// Full map including id/created_at/sync_status, unlike ExpenseModel.toJson
// (insert payload).
Map<String, dynamic> expenseToCacheJson(Expense expense) {
  return {
    'id': expense.id,
    'client_id': expense.clientId,
    'amount': expense.amount,
    'date': expense.date.toIso8601String(),
    'description': expense.description,
    'household_id': expense.householdId,
    'category_id': expense.categoryId,
    'user_uuid': expense.userUuid,
    'user_name': expense.userName,
    'created_at': expense.createdAt.toIso8601String(),
    'sync_status': expense.syncStatus.name,
  };
}

Expense expenseFromCacheJson(Map<String, dynamic> json) {
  return Expense(
    id: (json['id'] as num).toInt(),
    clientId: json['client_id'] as String?,
    amount: (json['amount'] as num).toDouble(),
    date: DateTime.parse(json['date'] as String),
    description: json['description'] as String?,
    householdId: (json['household_id'] as num).toInt(),
    categoryId: (json['category_id'] as num).toInt(),
    userUuid: json['user_uuid'] as String?,
    userName: json['user_name'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    syncStatus: ExpenseSyncStatus.values.byName(json['sync_status'] as String),
  );
}
