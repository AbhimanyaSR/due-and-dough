/// Summary of existing local GetStorage records eligible for migration.
class LocalDataSummary {
  final int taskCount;
  final int incomeCount;
  final int expenseCount;
  final int borrowedCount;
  final int borrowedRepaymentCount;
  final int moneyToReceiveCount;
  final int moneyToReceiveRepaymentCount;

  const LocalDataSummary({
    this.taskCount = 0,
    this.incomeCount = 0,
    this.expenseCount = 0,
    this.borrowedCount = 0,
    this.borrowedRepaymentCount = 0,
    this.moneyToReceiveCount = 0,
    this.moneyToReceiveRepaymentCount = 0,
  });

  int get totalPrimaryRecords =>
      taskCount +
      incomeCount +
      expenseCount +
      borrowedCount +
      moneyToReceiveCount;

  bool get hasAnyData => totalPrimaryRecords > 0;

  Map<String, dynamic> toJson() => {
    'tasks': taskCount,
    'incomes': incomeCount,
    'expenses': expenseCount,
    'borrowed': borrowedCount,
    'borrowed_repayments': borrowedRepaymentCount,
    'money_to_receive': moneyToReceiveCount,
    'money_to_receive_repayments': moneyToReceiveRepaymentCount,
  };
}

enum MigrationStatus {
  idle,
  promptAvailable,
  inProgress,
  verifiedCompleted,
  failed,
}

class MigrationCheckpoint {
  final String userId;
  final String deviceMigrationKey;
  final MigrationStatus status;
  final LocalDataSummary? summary;
  final DateTime? verifiedAt;
  final String? lastError;

  const MigrationCheckpoint({
    required this.userId,
    required this.deviceMigrationKey,
    this.status = MigrationStatus.idle,
    this.summary,
    this.verifiedAt,
    this.lastError,
  });

  MigrationCheckpoint copyWith({
    MigrationStatus? status,
    LocalDataSummary? summary,
    DateTime? verifiedAt,
    String? lastError,
    bool clearError = false,
  }) {
    return MigrationCheckpoint(
      userId: userId,
      deviceMigrationKey: deviceMigrationKey,
      status: status ?? this.status,
      summary: summary ?? this.summary,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }

  factory MigrationCheckpoint.fromJson(Map<String, dynamic> json) {
    final statusName = json['status']?.toString() ?? 'idle';
    final status = MigrationStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => MigrationStatus.idle,
    );
    final rawSummary = json['summary'];
    LocalDataSummary? parsedSummary;
    if (rawSummary is Map) {
      final m = Map<String, dynamic>.from(rawSummary);
      parsedSummary = LocalDataSummary(
        taskCount: (m['tasks'] as num?)?.toInt() ?? 0,
        incomeCount: (m['incomes'] as num?)?.toInt() ?? 0,
        expenseCount: (m['expenses'] as num?)?.toInt() ?? 0,
        borrowedCount: (m['borrowed'] as num?)?.toInt() ?? 0,
        borrowedRepaymentCount:
            (m['borrowed_repayments'] as num?)?.toInt() ?? 0,
        moneyToReceiveCount: (m['money_to_receive'] as num?)?.toInt() ?? 0,
        moneyToReceiveRepaymentCount:
            (m['money_to_receive_repayments'] as num?)?.toInt() ?? 0,
      );
    }

    return MigrationCheckpoint(
      userId: json['userId']?.toString() ?? '',
      deviceMigrationKey: json['deviceMigrationKey']?.toString() ?? '',
      status: status,
      summary: parsedSummary,
      verifiedAt: json['verifiedAt'] != null
          ? DateTime.tryParse(json['verifiedAt'].toString())
          : null,
      lastError: json['lastError']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'deviceMigrationKey': deviceMigrationKey,
    'status': status.name,
    'summary': summary?.toJson(),
    'verifiedAt': verifiedAt?.toIso8601String(),
    'lastError': lastError,
  };
}
