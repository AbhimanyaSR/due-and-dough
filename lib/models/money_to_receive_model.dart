import 'package:todo_app/models/borrowed_money_model.dart';

enum ReceiveStatus { pending, partiallyReceived, fullyReceived }

extension ReceiveStatusX on ReceiveStatus {
  String get label {
    switch (this) {
      case ReceiveStatus.pending:
        return 'Pending';
      case ReceiveStatus.partiallyReceived:
        return 'Partially Received';
      case ReceiveStatus.fullyReceived:
        return 'Fully Received';
    }
  }
}

/// Represents a single partial or full payment received from a borrower.
class ReceivedPaymentEntry {
  final String id;
  final double amount;
  final DateTime date;
  final String note;
  final String? idempotencyKey;

  ReceivedPaymentEntry({
    required this.id,
    required this.amount,
    required this.date,
    this.note = '',
    this.idempotencyKey,
  });

  ReceivedPaymentEntry copyWith({
    String? id,
    double? amount,
    DateTime? date,
    String? note,
    String? idempotencyKey,
  }) {
    return ReceivedPaymentEntry(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      note: note ?? this.note,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
    );
  }

  factory ReceivedPaymentEntry.fromJson(Map<String, dynamic> json) {
    final rawIdemKey = (json['idempotencyKey'] ?? json['idempotency_key'])
        ?.toString();
    return ReceivedPaymentEntry(
      id: json['id']?.toString() ?? '',
      amount: roundCurrency((json['amount'] as num?)?.toDouble() ?? 0.0),
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      note: json['note']?.toString() ?? '',
      idempotencyKey: rawIdemKey != null && rawIdemKey.isNotEmpty
          ? rawIdemKey
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'amount': roundCurrency(amount),
    'date': date.toIso8601String(),
    'note': note,
    if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
  };
}

/// Represents money given (lent) to another person along with repayment history.
class MoneyToReceiveEntry {
  final String id;
  final String personName;
  final double amount;
  final DateTime givenDate;
  final DateTime? expectedReturnDate;
  final String notes;
  final List<ReceivedPaymentEntry> repayments;

  MoneyToReceiveEntry({
    required this.id,
    required this.personName,
    required this.amount,
    required this.givenDate,
    this.expectedReturnDate,
    this.notes = '',
    List<ReceivedPaymentEntry> repayments = const [],
  }) : repayments = List<ReceivedPaymentEntry>.unmodifiable(repayments);

  String get monthKey => monthKeyFor(givenDate);

  double get totalReceived =>
      roundCurrency(repayments.fold<double>(0.0, (sum, r) => sum + r.amount));

  double get pendingAmount {
    final rem = roundCurrency(amount - totalReceived);
    return rem <= 0 ? 0.0 : rem;
  }

  ReceiveStatus get status {
    if (pendingAmount <= 0.009) return ReceiveStatus.fullyReceived;
    if (totalReceived > 0.009) return ReceiveStatus.partiallyReceived;
    return ReceiveStatus.pending;
  }

  double get progress =>
      amount <= 0 ? 0.0 : (totalReceived / amount).clamp(0.0, 1.0);

  bool isOverdue([DateTime? reference]) {
    if (expectedReturnDate == null || status == ReceiveStatus.fullyReceived) {
      return false;
    }
    final now = reference ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(
      expectedReturnDate!.year,
      expectedReturnDate!.month,
      expectedReturnDate!.day,
    );
    return due.isBefore(today);
  }

  MoneyToReceiveEntry copyWith({
    String? id,
    String? personName,
    double? amount,
    DateTime? givenDate,
    DateTime? expectedReturnDate,
    bool clearExpectedReturnDate = false,
    String? notes,
    List<ReceivedPaymentEntry>? repayments,
  }) {
    return MoneyToReceiveEntry(
      id: id ?? this.id,
      personName: personName ?? this.personName,
      amount: amount ?? this.amount,
      givenDate: givenDate ?? this.givenDate,
      expectedReturnDate: clearExpectedReturnDate
          ? null
          : (expectedReturnDate ?? this.expectedReturnDate),
      notes: notes ?? this.notes,
      repayments: repayments ?? this.repayments,
    );
  }

  factory MoneyToReceiveEntry.fromJson(Map<String, dynamic> json) {
    final rawRepayments = json['repayments'] as List? ?? const [];
    final parsedRepayments = rawRepayments
        .whereType<Map>()
        .map((e) => ReceivedPaymentEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final rawExpected = json['expectedReturnDate']?.toString() ?? '';

    return MoneyToReceiveEntry(
      id: json['id']?.toString() ?? '',
      personName: json['personName']?.toString() ?? 'Unknown',
      amount: roundCurrency((json['amount'] as num?)?.toDouble() ?? 0.0),
      givenDate:
          DateTime.tryParse(json['givenDate']?.toString() ?? '') ??
          DateTime.now(),
      expectedReturnDate: rawExpected.isNotEmpty
          ? DateTime.tryParse(rawExpected)
          : null,
      notes: json['notes']?.toString() ?? '',
      repayments: parsedRepayments,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'personName': personName,
    'amount': roundCurrency(amount),
    'givenDate': givenDate.toIso8601String(),
    'expectedReturnDate': expectedReturnDate?.toIso8601String(),
    'notes': notes,
    'monthKey': monthKey,
    'status': status.label,
    'repayments': repayments.map((r) => r.toJson()).toList(),
  };
}
