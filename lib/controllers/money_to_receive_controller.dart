import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/services/local_database.dart';

/// Pairs a received repayment with its parent [MoneyToReceiveEntry].
class ReceivedPaymentRecord {
  final MoneyToReceiveEntry entry;
  final ReceivedPaymentEntry payment;

  const ReceivedPaymentRecord({required this.entry, required this.payment});
}

class MoneyToReceiveController extends GetxController {
  static const String storageKey = 'money_to_receive_by_month';

  final GetStorage _storage;
  final LocalDatabase _db;
  final entries = <MoneyToReceiveEntry>[].obs;
  int _idSequence = 0;

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;
  final Set<String> _processedIdempotencyKeys = <String>{};

  MoneyToReceiveController({GetStorage? storage, LocalDatabase? db})
    : _storage = storage ?? GetStorage(),
      _db = db ?? LocalDatabase.instance;

  Future<void> get ready => _readyCompleter.future;

  String _nextId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

  @override
  void onInit() {
    super.onInit();
    _loadFromStorage();
    if (_db.isOpen) {
      unawaited(loadFromDatabase());
    } else if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  void _persistToStorage() {
    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final entry in entries) {
      final key = entry.monthKey;
      grouped.putIfAbsent(key, () => []).add(entry.toJson());
    }
    _storage.write(storageKey, grouped);
  }

  Future<void> loadFromDatabase() async {
    try {
      await _db.migrateFromGetStorageIfNeeded(_storage);
      final dbEntries = await _db.fetchMoneyToReceiveEntries();
      if (!_mutatedBeforeLoad) {
        entries.assignAll(dbEntries);
      } else {
        final existingIds = entries.map((e) => e.id).toSet();
        for (final entry in entries) {
          await _db.upsertMoneyToReceiveEntry(entry);
        }
        final merged = [
          ...entries,
          ...dbEntries.where((e) => !existingIds.contains(e.id)),
        ]..sort((a, b) => b.givenDate.compareTo(a.givenDate));
        entries.assignAll(merged);
      }
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  void _loadFromStorage() {
    final raw = _storage.read(storageKey);
    final loaded = <MoneyToReceiveEntry>[];

    if (raw is Map) {
      for (final value in raw.values) {
        if (value is List) {
          for (final item in value) {
            if (item is Map) {
              loaded.add(
                MoneyToReceiveEntry.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      }
    }

    loaded.sort((a, b) => b.givenDate.compareTo(a.givenDate));
    entries.assignAll(loaded);
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool sameMonth(DateTime date, DateTime month) =>
      date.year == month.year && date.month == month.month;

  bool isOnOrBeforeMonth(DateTime date, DateTime month) =>
      date.year < month.year ||
      (date.year == month.year && date.month <= month.month);

  MoneyToReceiveEntry? findById(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  List<MoneyToReceiveEntry> entriesForMonth(
    DateTime month, {
    ReceiveStatus? statusFilter,
  }) {
    return entries.where((entry) {
      if (!sameMonth(entry.givenDate, month)) return false;
      if (statusFilter != null && entry.status != statusFilter) return false;
      return true;
    }).toList()..sort((a, b) => b.givenDate.compareTo(a.givenDate));
  }

  /// Unpaid or partially received loans lent in prior months up to [month].
  List<MoneyToReceiveEntry> outstandingPriorEntries(DateTime month) {
    return entries.where((entry) {
      return !sameMonth(entry.givenDate, month) &&
          isOnOrBeforeMonth(entry.givenDate, month) &&
          entry.status != ReceiveStatus.fullyReceived;
    }).toList()..sort((a, b) => b.givenDate.compareTo(a.givenDate));
  }

  /// Repayments actually received during [month], newest first.
  List<ReceivedPaymentRecord> receivedPaymentsForMonth(DateTime month) {
    final records = <ReceivedPaymentRecord>[];
    for (final entry in entries) {
      for (final payment in entry.repayments) {
        if (sameMonth(payment.date, month)) {
          records.add(ReceivedPaymentRecord(entry: entry, payment: payment));
        }
      }
    }
    records.sort((a, b) => b.payment.date.compareTo(a.payment.date));
    return records;
  }

  /// Distinct months that have lent records or received repayments, newest first.
  List<DateTime> availableMonths() {
    final keys = <String>{};
    for (final entry in entries) {
      keys.add(entry.monthKey);
      for (final repayment in entry.repayments) {
        keys.add(monthKeyFor(repayment.date));
      }
    }
    final months = keys.map(parseMonthKey).whereType<DateTime>().toList()
      ..sort((a, b) => b.compareTo(a));
    return months;
  }

  /// Total money given (lent) during [month].
  double givenFor(DateTime month) => roundCurrency(
    entries
        .where((e) => sameMonth(e.givenDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.amount),
  );

  /// Total repayments actually received during [month] (counted as received income).
  double receivedFor(DateTime month) {
    double sum = 0.0;
    for (final entry in entries) {
      for (final repayment in entry.repayments) {
        if (sameMonth(repayment.date, month)) {
          sum += repayment.amount;
        }
      }
    }
    return roundCurrency(sum);
  }

  /// Total received against loans that were given in [month].
  double receivedForMonthLoans(DateTime month) => roundCurrency(
    entries
        .where((e) => sameMonth(e.givenDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.totalReceived),
  );

  /// Pending balance for loans that were given in [month].
  double pendingForMonthLoans(DateTime month) => roundCurrency(
    entries
        .where((e) => sameMonth(e.givenDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.pendingAmount),
  );

  /// Cumulative money given up to and including [month].
  double givenUpTo(DateTime month) => roundCurrency(
    entries
        .where((e) => isOnOrBeforeMonth(e.givenDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.amount),
  );

  /// Cumulative repayments received up to and including [month].
  double receivedUpTo(DateTime month) {
    double sum = 0.0;
    for (final entry in entries) {
      for (final repayment in entry.repayments) {
        if (isOnOrBeforeMonth(repayment.date, month)) {
          sum += repayment.amount;
        }
      }
    }
    return roundCurrency(sum);
  }

  /// Outstanding money to receive as of the end of [month]:
  /// Total Given - Total Received (clamped at 0).
  double pendingToReceiveAsOf(DateTime month) {
    final pending = roundCurrency(givenUpTo(month) - receivedUpTo(month));
    return pending <= 0 ? 0.0 : pending;
  }

  double totalGivenOverall() =>
      roundCurrency(entries.fold<double>(0.0, (sum, e) => sum + e.amount));

  double totalReceivedOverall() => roundCurrency(
    entries.fold<double>(0.0, (sum, e) => sum + e.totalReceived),
  );

  double totalPendingOverall() => roundCurrency(
    entries.fold<double>(0.0, (sum, e) => sum + e.pendingAmount),
  );

  String? addLent({
    required String personName,
    required double amount,
    required DateTime givenDate,
    DateTime? expectedReturnDate,
    String notes = '',
  }) {
    final cleanName = personName.trim();
    if (cleanName.isEmpty) {
      return "Person's name is required.";
    }
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Amount given must be greater than zero.';
    }
    if (expectedReturnDate != null &&
        _dateOnly(expectedReturnDate).isBefore(_dateOnly(givenDate))) {
      return 'Expected return date cannot be earlier than the given date.';
    }

    final entry = MoneyToReceiveEntry(
      id: _nextId(),
      personName: cleanName,
      amount: cleanAmount,
      givenDate: givenDate,
      expectedReturnDate: expectedReturnDate,
      notes: notes.trim(),
    );

    final updated = [...entries, entry]
      ..sort((a, b) => b.givenDate.compareTo(a.givenDate));
    entries.assignAll(updated);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.enqueueWrite(() => _db.upsertMoneyToReceiveEntry(entry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  String? updateLent({
    required String id,
    required String personName,
    required double amount,
    required DateTime givenDate,
    DateTime? expectedReturnDate,
    bool clearExpectedReturnDate = false,
    String notes = '',
  }) {
    final index = entries.indexWhere((e) => e.id == id);
    if (index == -1) {
      return 'Record not found.';
    }
    final existing = entries[index];

    final cleanName = personName.trim();
    if (cleanName.isEmpty) {
      return "Person's name is required.";
    }
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Amount given must be greater than zero.';
    }
    if (cleanAmount < existing.totalReceived - 0.009) {
      return 'Amount cannot be less than already received (₹${existing.totalReceived.toStringAsFixed(2)}).';
    }
    final effectiveReturnDate = clearExpectedReturnDate
        ? null
        : (expectedReturnDate ?? existing.expectedReturnDate);
    if (effectiveReturnDate != null &&
        _dateOnly(effectiveReturnDate).isBefore(_dateOnly(givenDate))) {
      return 'Expected return date cannot be earlier than the given date.';
    }

    final updatedEntry = existing.copyWith(
      personName: cleanName,
      amount: cleanAmount,
      givenDate: givenDate,
      expectedReturnDate: expectedReturnDate,
      clearExpectedReturnDate: clearExpectedReturnDate,
      notes: notes.trim(),
    );

    final updated = [...entries];
    updated[index] = updatedEntry;
    updated.sort((a, b) => b.givenDate.compareTo(a.givenDate));
    entries.assignAll(updated);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.enqueueWrite(() => _db.upsertMoneyToReceiveEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  void deleteLent(String id) {
    entries.removeWhere((e) => e.id == id);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.enqueueWrite(() => _db.deleteMoneyToReceiveEntry(id));
    } else {
      _persistToStorage();
    }
  }

  String? addReceivedPayment({
    required String receiveId,
    required double amount,
    required DateTime date,
    String note = '',
    String? idempotencyKey,
  }) {
    final index = entries.indexWhere((e) => e.id == receiveId);
    if (index == -1) {
      return 'Record not found.';
    }

    final existing = entries[index];
    final cleanIdemKey = idempotencyKey?.trim();
    final scopedKey = (cleanIdemKey != null && cleanIdemKey.isNotEmpty)
        ? '$receiveId::$cleanIdemKey'
        : null;
    if (scopedKey != null &&
        (_processedIdempotencyKeys.contains(scopedKey) ||
            existing.repayments.any((r) => r.idempotencyKey == cleanIdemKey))) {
      return 'Duplicate payment request ignored.';
    }

    final pending = existing.pendingAmount;
    if (pending <= 0.009) {
      return 'This amount is already fully received.';
    }

    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Received amount must be greater than zero.';
    }
    if (cleanAmount > pending + 0.009) {
      return 'Received amount cannot exceed pending balance (₹${pending.toStringAsFixed(2)}).';
    }
    if (_dateOnly(date).isBefore(_dateOnly(existing.givenDate))) {
      return 'Received date cannot be earlier than the given date.';
    }

    final appliedAmount = (cleanAmount - pending).abs() <= 0.009
        ? pending
        : cleanAmount;

    final payment = ReceivedPaymentEntry(
      id: _nextId(),
      amount: appliedAmount,
      date: date,
      note: note.trim(),
      idempotencyKey: (cleanIdemKey != null && cleanIdemKey.isNotEmpty)
          ? cleanIdemKey
          : null,
    );

    final updatedRepayments = [payment, ...existing.repayments]
      ..sort((a, b) => b.date.compareTo(a.date));

    final updatedEntry = existing.copyWith(repayments: updatedRepayments);
    entries[index] = updatedEntry;
    _mutatedBeforeLoad = true;
    if (scopedKey != null) {
      _processedIdempotencyKeys.add(scopedKey);
    }
    if (_db.isOpen) {
      _db.enqueueWrite(() => _db.upsertMoneyToReceiveEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  void deleteReceivedPayment({
    required String receiveId,
    required String paymentId,
  }) {
    final index = entries.indexWhere((e) => e.id == receiveId);
    if (index == -1) return;

    final existing = entries[index];
    ReceivedPaymentEntry? removed;
    for (final r in existing.repayments) {
      if (r.id == paymentId) {
        removed = r;
        break;
      }
    }
    if (removed?.idempotencyKey != null) {
      _processedIdempotencyKeys.remove(
        '$receiveId::${removed!.idempotencyKey}',
      );
    }
    final updatedRepayments = existing.repayments
        .where((r) => r.id != paymentId)
        .toList();
    final updatedEntry = existing.copyWith(repayments: updatedRepayments);
    entries[index] = updatedEntry;
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.enqueueWrite(() => _db.upsertMoneyToReceiveEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
  }
}
