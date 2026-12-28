/// Currency rounding helper to avoid floating-point drift on repayments.
double roundCurrency(double value) => (value * 100).roundToDouble() / 100;

/// Canonical month storage key in `YYYY-MM` format.
String monthKeyFor(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';

/// Parses a `YYYY-MM` month key back into a first-of-month [DateTime].
DateTime? parseMonthKey(String key) {
  final parts = key.split('-');
  if (parts.length != 2) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null || month < 1 || month > 12) return null;
  return DateTime(year, month);
}

enum BorrowStatus { pending, partiallyPaid, fullyPaid }

extension BorrowStatusX on BorrowStatus {
  String get label {
    switch (this) {
      case BorrowStatus.pending:
        return 'Pending';
      case BorrowStatus.partiallyPaid:
        return 'Partially Paid';
      case BorrowStatus.fullyPaid:
        return 'Fully Paid';
    }
  }
}

/// Represents a single partial or full repayment toward a borrowed record.
class RepaymentEntry {
  final String id;
  final double amount;
  final DateTime date;
  final String note;
  final String? walletId;
  final String? walletName;
  final String? expenseId;
  final String? idempotencyKey;

  RepaymentEntry({
    required this.id,
    required this.amount,
    required this.date,
    this.note = '',
    this.walletId,
    this.walletName,
    this.expenseId,
    this.idempotencyKey,
  });

  RepaymentEntry copyWith({
    String? id,
    double? amount,
    DateTime? date,
    String? note,
    String? walletId,
    String? walletName,
    String? expenseId,
    String? idempotencyKey,
  }) {
    return RepaymentEntry(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      note: note ?? this.note,
      walletId: walletId ?? this.walletId,
      walletName: walletName ?? this.walletName,
      expenseId: expenseId ?? this.expenseId,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
    );
  }

  factory RepaymentEntry.fromJson(Map<String, dynamic> json) {
    final rawWalletId = (json['walletId'] ?? json['wallet_id'])?.toString();
    final rawWalletName = (json['walletName'] ?? json['wallet_name'])
        ?.toString();
    final rawExpenseId = (json['expenseId'] ?? json['expense_id'])?.toString();
    final rawIdempotencyKey =
        (json['idempotencyKey'] ?? json['idempotency_key'])?.toString();
    return RepaymentEntry(
      id: json['id']?.toString() ?? '',
      amount: roundCurrency((json['amount'] as num?)?.toDouble() ?? 0.0),
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      note: json['note']?.toString() ?? '',
      walletId: rawWalletId != null && rawWalletId.isNotEmpty
          ? rawWalletId
          : null,
      walletName: rawWalletName != null && rawWalletName.isNotEmpty
          ? rawWalletName
          : null,
      expenseId: rawExpenseId != null && rawExpenseId.isNotEmpty
          ? rawExpenseId
          : null,
      idempotencyKey: rawIdempotencyKey != null && rawIdempotencyKey.isNotEmpty
          ? rawIdempotencyKey
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'amount': roundCurrency(amount),
    'date': date.toIso8601String(),
    'note': note,
    if (walletId != null) 'walletId': walletId,
    if (walletName != null) 'walletName': walletName,
    if (expenseId != null) 'expenseId': expenseId,
    if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
  };
}

/// Represents money borrowed from a person along with its repayment history.
class BorrowedMoneyEntry {
  final String id;
  final String personName;
  final double amount;
  final DateTime borrowedDate;
  final DateTime? dueDate;
  final String description;
  final List<RepaymentEntry> repayments;

  BorrowedMoneyEntry({
    required this.id,
    required this.personName,
    required this.amount,
    required this.borrowedDate,
    this.dueDate,
    this.description = '',
    List<RepaymentEntry> repayments = const [],
  }) : repayments = List<RepaymentEntry>.unmodifiable(repayments);

  String get monthKey => monthKeyFor(borrowedDate);

  double get totalRepaid =>
      roundCurrency(repayments.fold<double>(0.0, (sum, r) => sum + r.amount));

  double get remainingAmount {
    final rem = roundCurrency(amount - totalRepaid);
    return rem <= 0 ? 0.0 : rem;
  }

  BorrowStatus get status {
    if (remainingAmount <= 0.009) return BorrowStatus.fullyPaid;
    if (totalRepaid > 0.009) return BorrowStatus.partiallyPaid;
    return BorrowStatus.pending;
  }

  double get progress =>
      amount <= 0 ? 0.0 : (totalRepaid / amount).clamp(0.0, 1.0);

  bool isOverdue([DateTime? reference]) {
    if (dueDate == null || status == BorrowStatus.fullyPaid) return false;
    final now = reference ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(dueDate!.year, dueDate!.month, dueDate!.day);
    return due.isBefore(today);
  }

  BorrowedMoneyEntry copyWith({
    String? id,
    String? personName,
    double? amount,
    DateTime? borrowedDate,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? description,
    List<RepaymentEntry>? repayments,
  }) {
    return BorrowedMoneyEntry(
      id: id ?? this.id,
      personName: personName ?? this.personName,
      amount: amount ?? this.amount,
      borrowedDate: borrowedDate ?? this.borrowedDate,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      description: description ?? this.description,
      repayments: repayments ?? this.repayments,
    );
  }

  factory BorrowedMoneyEntry.fromJson(Map<String, dynamic> json) {
    final rawRepayments = json['repayments'] as List? ?? const [];
    final parsedRepayments = rawRepayments
        .whereType<Map>()
        .map((e) => RepaymentEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    return BorrowedMoneyEntry(
      id: json['id']?.toString() ?? '',
      personName: json['personName']?.toString() ?? 'Unknown',
      amount: roundCurrency((json['amount'] as num?)?.toDouble() ?? 0.0),
      borrowedDate:
          DateTime.tryParse(json['borrowedDate']?.toString() ?? '') ??
          DateTime.now(),
      dueDate: json['dueDate'] != null && json['dueDate'].toString().isNotEmpty
          ? DateTime.tryParse(json['dueDate'].toString())
          : null,
      description: json['description']?.toString() ?? '',
      repayments: parsedRepayments,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'personName': personName,
    'amount': roundCurrency(amount),
    'borrowedDate': borrowedDate.toIso8601String(),
    'dueDate': dueDate?.toIso8601String(),
    'description': description,
    'monthKey': monthKey,
    'status': status.label,
    'repayments': repayments.map((r) => r.toJson()).toList(),
  };
}
