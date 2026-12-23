import 'package:todo_app/models/borrowed_money_model.dart';

/// Represents a monthly income target & spending limit stored in `public.budgets`.
class MonthlyBudget {
  final String id;
  final String? userId;
  final String monthKey;
  final String category;
  final double monthlyIncomeTarget;
  final double monthlyBudgetLimit;
  final String currency;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool pendingSync;

  MonthlyBudget({
    required this.id,
    this.userId,
    required this.monthKey,
    this.category = 'Overall',
    this.monthlyIncomeTarget = 0.0,
    this.monthlyBudgetLimit = 0.0,
    this.currency = 'INR',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.pendingSync = false,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  bool get hasIncomeTarget => monthlyIncomeTarget > 0;
  bool get hasBudgetLimit => monthlyBudgetLimit > 0;
  bool get hasAnyTarget => hasIncomeTarget || hasBudgetLimit;

  String get uniqueKey => '${monthKey}__$category';

  MonthlyBudget copyWith({
    String? id,
    String? userId,
    String? monthKey,
    String? category,
    double? monthlyIncomeTarget,
    double? monthlyBudgetLimit,
    String? currency,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? pendingSync,
  }) {
    return MonthlyBudget(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      monthKey: monthKey ?? this.monthKey,
      category: category ?? this.category,
      monthlyIncomeTarget: monthlyIncomeTarget != null
          ? roundCurrency(monthlyIncomeTarget)
          : this.monthlyIncomeTarget,
      monthlyBudgetLimit: monthlyBudgetLimit != null
          ? roundCurrency(monthlyBudgetLimit)
          : this.monthlyBudgetLimit,
      currency: currency ?? this.currency,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }

  factory MonthlyBudget.fromJson(Map<String, dynamic> json) {
    return MonthlyBudget(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? json['userId']?.toString(),
      monthKey:
          json['month_key']?.toString() ??
          json['monthKey']?.toString() ??
          monthKeyFor(DateTime.now()),
      category: (json['category']?.toString().trim().isNotEmpty ?? false)
          ? json['category'].toString()
          : 'Overall',
      monthlyIncomeTarget: roundCurrency(
        (json['monthly_income_target'] as num?)?.toDouble() ??
            (json['monthlyIncomeTarget'] as num?)?.toDouble() ??
            0.0,
      ),
      monthlyBudgetLimit: roundCurrency(
        (json['monthly_budget_limit'] as num?)?.toDouble() ??
            (json['monthlyBudgetLimit'] as num?)?.toDouble() ??
            0.0,
      ),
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
    'month_key': monthKey,
    'category': category,
    'monthly_income_target': roundCurrency(monthlyIncomeTarget),
    'monthly_budget_limit': roundCurrency(monthlyBudgetLimit),
    'currency': currency,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'pendingSync': pendingSync,
  };

  Map<String, dynamic> toSupabaseUpsertJson(String ownerUserId) => {
    'user_id': ownerUserId,
    'month_key': monthKey,
    'category': category,
    'monthly_income_target': roundCurrency(monthlyIncomeTarget),
    'monthly_budget_limit': roundCurrency(monthlyBudgetLimit),
    'currency': currency,
  };
}
