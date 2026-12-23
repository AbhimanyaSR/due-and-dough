import 'package:todo_app/models/borrowed_money_model.dart';

/// Represents a savings goal stored in `public.savings_goals`.
class SavingsGoal {
  final String id;
  final String? userId;
  final String title;
  final double targetAmount;
  final double currentAmount;
  final DateTime? targetDate;
  final String currency;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool pendingSync;

  SavingsGoal({
    required this.id,
    this.userId,
    required this.title,
    required this.targetAmount,
    this.currentAmount = 0.0,
    this.targetDate,
    this.currency = 'INR',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.pendingSync = false,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  double get remainingAmount {
    final rem = roundCurrency(targetAmount - currentAmount);
    return rem <= 0 ? 0.0 : rem;
  }

  double get progress =>
      targetAmount <= 0 ? 0.0 : (currentAmount / targetAmount).clamp(0.0, 1.0);

  bool get isCompleted =>
      targetAmount > 0 &&
      roundCurrency(currentAmount) >= roundCurrency(targetAmount);

  String get dedupeKey => title.trim().toLowerCase();

  SavingsGoal copyWith({
    String? id,
    String? userId,
    String? title,
    double? targetAmount,
    double? currentAmount,
    DateTime? targetDate,
    bool clearTargetDate = false,
    String? currency,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? pendingSync,
  }) {
    return SavingsGoal(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      targetAmount: targetAmount != null
          ? roundCurrency(targetAmount)
          : this.targetAmount,
      currentAmount: currentAmount != null
          ? roundCurrency(currentAmount)
          : this.currentAmount,
      targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
      currency: currency ?? this.currency,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }

  factory SavingsGoal.fromJson(Map<String, dynamic> json) {
    final rawTargetDate =
        (json['target_date'] ?? json['targetDate'])?.toString() ?? '';
    return SavingsGoal(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? json['userId']?.toString(),
      title: json['title']?.toString() ?? 'Savings Goal',
      targetAmount: roundCurrency(
        (json['target_amount'] as num?)?.toDouble() ??
            (json['targetAmount'] as num?)?.toDouble() ??
            0.0,
      ),
      currentAmount: roundCurrency(
        (json['current_amount'] as num?)?.toDouble() ??
            (json['currentAmount'] as num?)?.toDouble() ??
            0.0,
      ),
      targetDate: rawTargetDate.isNotEmpty
          ? DateTime.tryParse(rawTargetDate)
          : null,
      currency: (json['currency']?.toString().trim().isNotEmpty ?? false)
          ? json['currency'].toString()
          : 'INR',
      createdAt:
          DateTime.tryParse(
            (json['created_at'] ?? json['createdAt'])?.toString() ?? '',
          ) ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(
            (json['updated_at'] ?? json['updatedAt'])?.toString() ?? '',
          ) ??
          DateTime.now(),
      pendingSync: json['pendingSync'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'title': title.trim(),
    'target_amount': roundCurrency(targetAmount),
    'current_amount': roundCurrency(currentAmount),
    'target_date': targetDate != null
        ? '${targetDate!.year.toString().padLeft(4, '0')}-${targetDate!.month.toString().padLeft(2, '0')}-${targetDate!.day.toString().padLeft(2, '0')}'
        : null,
    'currency': currency,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'pendingSync': pendingSync,
  };

  Map<String, dynamic> toSupabaseUpsertJson(String ownerUserId) {
    final map = <String, dynamic>{
      'user_id': ownerUserId,
      'title': title.trim(),
      'target_amount': roundCurrency(targetAmount),
      'current_amount': roundCurrency(currentAmount),
      'target_date': targetDate != null
          ? '${targetDate!.year.toString().padLeft(4, '0')}-${targetDate!.month.toString().padLeft(2, '0')}-${targetDate!.day.toString().padLeft(2, '0')}'
          : null,
      'currency': currency,
    };
    if (_isUuid(id)) {
      map['id'] = id;
    }
    return map;
  }

  static bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);
}

/// Represents a transfer/allocation toward a [SavingsGoal].
/// Explicitly tracked separately from ordinary income and expense transactions.
class SavingsContribution {
  final String id;
  final String goalId;
  final double amount;
  final DateTime date;
  final String? walletId;
  final String? walletName;
  final String note;

  SavingsContribution({
    required this.id,
    required this.goalId,
    required this.amount,
    required this.date,
    this.walletId,
    this.walletName,
    this.note = '',
  });

  factory SavingsContribution.fromJson(Map<String, dynamic> json) {
    return SavingsContribution(
      id: json['id']?.toString() ?? '',
      goalId: json['goalId']?.toString() ?? '',
      amount: roundCurrency((json['amount'] as num?)?.toDouble() ?? 0.0),
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      walletId: json['walletId']?.toString(),
      walletName: json['walletName']?.toString(),
      note: json['note']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'goalId': goalId,
    'amount': roundCurrency(amount),
    'date': date.toIso8601String(),
    'walletId': walletId,
    'walletName': walletName,
    'note': note,
  };
}
