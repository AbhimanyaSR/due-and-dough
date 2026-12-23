import 'package:todo_app/models/borrowed_money_model.dart';

enum RecurringTxType { income, expense }

extension RecurringTxTypeX on RecurringTxType {
  String get dbValue => name;

  String get label => this == RecurringTxType.income ? 'Income' : 'Expense';

  static RecurringTxType fromString(String? value) {
    return value?.toLowerCase() == 'income'
        ? RecurringTxType.income
        : RecurringTxType.expense;
  }
}

enum RecurrenceFrequency { daily, weekly, monthly, yearly }

extension RecurrenceFrequencyX on RecurrenceFrequency {
  String get dbValue => name;

  String get label {
    switch (this) {
      case RecurrenceFrequency.daily:
        return 'Daily';
      case RecurrenceFrequency.weekly:
        return 'Weekly';
      case RecurrenceFrequency.monthly:
        return 'Monthly';
      case RecurrenceFrequency.yearly:
        return 'Yearly';
    }
  }

  static RecurrenceFrequency fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'daily':
        return RecurrenceFrequency.daily;
      case 'weekly':
        return RecurrenceFrequency.weekly;
      case 'yearly':
        return RecurrenceFrequency.yearly;
      case 'monthly':
      default:
        return RecurrenceFrequency.monthly;
    }
  }

  /// Advances [from] by one recurrence period, clamping month-end days safely.
  DateTime nextDateFrom(DateTime from) {
    final base = DateTime(from.year, from.month, from.day);
    switch (this) {
      case RecurrenceFrequency.daily:
        return base.add(const Duration(days: 1));
      case RecurrenceFrequency.weekly:
        return base.add(const Duration(days: 7));
      case RecurrenceFrequency.monthly:
        final targetMonth = base.month == 12 ? 1 : base.month + 1;
        final targetYear = base.month == 12 ? base.year + 1 : base.year;
        final lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
        final clampedDay = base.day > lastDayOfMonth
            ? lastDayOfMonth
            : base.day;
        return DateTime(targetYear, targetMonth, clampedDay);
      case RecurrenceFrequency.yearly:
        final targetYear = base.year + 1;
        final lastDayOfMonth = DateTime(targetYear, base.month + 1, 0).day;
        final clampedDay = base.day > lastDayOfMonth
            ? lastDayOfMonth
            : base.day;
        return DateTime(targetYear, base.month, clampedDay);
    }
  }
}

class RecurringTransaction {
  final String id;
  final RecurringTxType txType;
  final String title;
  final String category;
  final double amount;
  final RecurrenceFrequency frequency;
  final DateTime nextRunOn;
  final DateTime? lastGeneratedOn;
  final String? walletId;
  final String? walletName;
  final bool isActive;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  RecurringTransaction({
    required this.id,
    required this.txType,
    required this.title,
    this.category = 'Bills',
    required this.amount,
    required this.frequency,
    required this.nextRunOn,
    this.lastGeneratedOn,
    this.walletId,
    this.walletName,
    this.isActive = true,
    this.notes = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  bool isDue([DateTime? reference]) {
    if (!isActive) return false;
    final now = reference ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final runDay = DateTime(nextRunOn.year, nextRunOn.month, nextRunOn.day);
    return !runDay.isAfter(today);
  }

  RecurringTransaction copyWith({
    String? id,
    RecurringTxType? txType,
    String? title,
    String? category,
    double? amount,
    RecurrenceFrequency? frequency,
    DateTime? nextRunOn,
    DateTime? lastGeneratedOn,
    String? walletId,
    bool clearWallet = false,
    String? walletName,
    bool? isActive,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RecurringTransaction(
      id: id ?? this.id,
      txType: txType ?? this.txType,
      title: title ?? this.title,
      category: category ?? this.category,
      amount: amount != null ? roundCurrency(amount) : this.amount,
      frequency: frequency ?? this.frequency,
      nextRunOn: nextRunOn ?? this.nextRunOn,
      lastGeneratedOn: lastGeneratedOn ?? this.lastGeneratedOn,
      walletId: clearWallet ? null : (walletId ?? this.walletId),
      walletName: clearWallet ? null : (walletName ?? this.walletName),
      isActive: isActive ?? this.isActive,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  factory RecurringTransaction.fromRow(Map<String, dynamic> row) {
    final rawLast = row['last_generated_on']?.toString() ?? '';
    return RecurringTransaction(
      id: row['id']?.toString() ?? '',
      txType: RecurringTxTypeX.fromString(row['tx_type']?.toString()),
      title: row['title']?.toString() ?? '',
      category: row['category']?.toString() ?? 'Bills',
      amount: roundCurrency((row['amount'] as num?)?.toDouble() ?? 0.0),
      frequency: RecurrenceFrequencyX.fromString(row['frequency']?.toString()),
      nextRunOn:
          DateTime.tryParse(row['next_run_on']?.toString() ?? '') ??
          DateTime.now(),
      lastGeneratedOn: rawLast.isNotEmpty ? DateTime.tryParse(rawLast) : null,
      walletId: row['wallet_id']?.toString(),
      walletName: row['wallet_name']?.toString(),
      isActive: (row['is_active'] as int? ?? 1) == 1,
      notes: row['notes']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(row['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toRow() => {
    'id': id,
    'tx_type': txType.dbValue,
    'title': title.trim(),
    'category': category,
    'amount': roundCurrency(amount),
    'frequency': frequency.dbValue,
    'next_run_on': DateTime(
      nextRunOn.year,
      nextRunOn.month,
      nextRunOn.day,
    ).toIso8601String(),
    'last_generated_on': lastGeneratedOn?.toIso8601String(),
    'wallet_id': walletId,
    'wallet_name': walletName,
    'is_active': isActive ? 1 : 0,
    'notes': notes.trim(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
