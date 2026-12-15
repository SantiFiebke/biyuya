import 'package:equatable/equatable.dart';

/// Estado de sincronización local de un aporte (mismo patrón que
/// `ExpenseSyncStatus` / `IncomeSyncStatus`).
enum ContributionSyncStatus { synced, pending }

/// Aporte a un proyecto. [amount] lleva signo: positivo = aporte,
/// negativo = retiro.
class ProjectContribution extends Equatable {
  const ProjectContribution({
    required this.id,
    required this.householdId,
    required this.projectId,
    required this.amount,
    required this.date,
    required this.createdAt,
    this.description,
    this.incomeId,
    this.userUuid,
    this.userName,
    this.clientId,
    this.syncStatus = ContributionSyncStatus.synced,
  });

  factory ProjectContribution.pending({
    required double amount,
    required DateTime date,
    required int householdId,
    required int projectId,
    required String clientId,
    String? description,
    int? incomeId,
    String? userUuid,
    String? userName,
  }) {
    return ProjectContribution(
      id: -DateTime.now().microsecondsSinceEpoch,
      householdId: householdId,
      projectId: projectId,
      amount: amount,
      date: date,
      clientId: clientId,
      syncStatus: ContributionSyncStatus.pending,
      createdAt: DateTime.now(),
      description: description,
      incomeId: incomeId,
      userUuid: userUuid,
      userName: userName,
    );
  }

  final int id;
  final int householdId;
  final int projectId;

  /// Con signo: positivo = aporte, negativo = retiro.
  final double amount;
  final DateTime date;
  final String? description;
  final int? incomeId;
  final String? userUuid;
  final String? userName;
  final DateTime createdAt;
  final String? clientId;
  final ContributionSyncStatus syncStatus;

  @override
  List<Object?> get props => [
    id,
    householdId,
    projectId,
    amount,
    date,
    description,
    incomeId,
    userUuid,
    userName,
    createdAt,
    clientId,
    syncStatus,
  ];
}
