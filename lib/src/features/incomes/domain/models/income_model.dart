import 'package:biyuya/src/features/incomes/domain/entities/income.dart';

class IncomeModel extends Income {
  const IncomeModel({
    required super.id,
    required super.amount,
    required super.date,
    required super.householdId,
    required super.categoryId,
    required super.createdAt,
    super.description,
    super.userUuid,
    super.userName,
    super.clientId,
    super.syncStatus,
  });

  factory IncomeModel.fromJson(Map<String, dynamic> json) {
    final profiles = json['profiles'] as Map<String, dynamic>?;

    return IncomeModel(
      id: (json['id'] as num).toInt(),
      amount: (json['amount'] as num).toDouble(),
      date: DateTime.parse(json['date'] as String),
      description: json['description'] as String?,
      householdId: (json['household_id'] as num).toInt(),
      categoryId: (json['category_id'] as num).toInt(),
      userUuid: json['user_uuid'] as String?,
      userName: profiles?['name'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      clientId: json['client_id'] as String?,
      syncStatus: _parseSyncStatus(json['sync_status']),
    );
  }

  static IncomeSyncStatus _parseSyncStatus(dynamic value) {
    if (value == null) {
      return IncomeSyncStatus.synced;
    }
    final s = value.toString().toLowerCase();
    if (s == 'pending') {
      return IncomeSyncStatus.pending;
    }
    if (s == 'failed') {
      return IncomeSyncStatus.failed;
    }
    return IncomeSyncStatus.synced;
  }

  Map<String, dynamic> toJson() {
    return {
      'amount': amount,
      'date': date.toIso8601String(),
      'description': description,
      'household_id': householdId,
      'category_id': categoryId,
      'user_uuid': userUuid,
      'client_id': clientId,
    };
  }
}
