import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/services/local_database.dart';

class BorrowedMoneyController extends GetxController {
  static const String storageKey = 'borrowed_money_by_month';

  final GetStorage _storage;
  final LocalDatabase _db;
  final entries = <BorrowedMoneyEntry>[].obs;
  int _idSequence = 0;

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;

  BorrowedMoneyController({GetStorage? storage, LocalDatabase? db})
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
      final dbEntries = await _db.fetchBorrowedEntries();
      if (!_mutatedBeforeLoad) {
        entries.assignAll(dbEntries);
      } else {
        final existingIds = entries.map((e) => e.id).toSet();
        for (final entry in entries) {
          await _db.upsertBorrowedEntry(entry);
        }
        final merged = [
          ...entries,
          ...dbEntries.where((e) => !existingIds.contains(e.id)),
        ]..sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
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
    final loaded = <BorrowedMoneyEntry>[];

    if (raw is Map) {
      for (final value in raw.values) {
        if (value is List) {
          for (final item in value) {
            if (item is Map) {
              loaded.add(
                BorrowedMoneyEntry.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      }
    }

    loaded.sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
    entries.assignAll(loaded);
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool sameMonth(DateTime date, DateTime month) =>
      date.year == month.year && date.month == month.month;

  bool isOnOrBeforeMonth(DateTime date, DateTime month) =>
      date.year < month.year ||
      (date.year == month.year && date.month <= month.month);

  BorrowedMoneyEntry? findById(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  List<BorrowedMoneyEntry> entriesForMonth(
    DateTime month, {
    BorrowStatus? statusFilter,
  }) {
    return entries.where((entry) {
      if (!sameMonth(entry.borrowedDate, month)) return false;
      if (statusFilter != null && entry.status != statusFilter) return false;
      return true;
    }).toList()..sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
  }

  /// Unpaid or partially paid loans borrowed in other months up to [month].
  List<BorrowedMoneyEntry> outstandingPriorEntries(DateTime month) {
    return entries.where((entry) {
      return !sameMonth(entry.borrowedDate, month) &&
          isOnOrBeforeMonth(entry.borrowedDate, month) &&
          entry.status != BorrowStatus.fullyPaid;
    }).toList()..sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
  }

  /// Distinct months that have borrowed records, sorted newest first.
  List<DateTime> availableMonths() {
    final keys = <String>{};
    for (final entry in entries) {
      keys.add(entry.monthKey);
    }
    final months = keys.map(parseMonthKey).whereType<DateTime>().toList()
      ..sort((a, b) => b.compareTo(a));
    return months;
  }

  /// Borrowed money received during [month].
  double borrowedFor(DateTime month) => roundCurrency(
    entries
        .where((e) => sameMonth(e.borrowedDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.amount),
  );

  /// Total repayments actually paid during [month] (cash outflow in [month]).
  double repaymentsFor(DateTime month) {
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

  /// Total repaid against loans that were borrowed in [month].
  double repaymentsForMonthLoans(DateTime month) => roundCurrency(
    entries
        .where((e) => sameMonth(e.borrowedDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.totalRepaid),
  );

  /// Pending balance for loans that were borrowed in [month].
  double pendingForMonthLoans(DateTime month) => roundCurrency(
    entries
        .where((e) => sameMonth(e.borrowedDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.remainingAmount),
  );

  /// Cumulative borrowed amount up to and including [month].
  double borrowedUpTo(DateTime month) => roundCurrency(
    entries
        .where((e) => isOnOrBeforeMonth(e.borrowedDate, month))
        .fold<double>(0.0, (sum, e) => sum + e.amount),
  );

  /// Cumulative repayments made up to and including [month].
  double repaymentsUpTo(DateTime month) {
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

  /// Pending borrowed amount as of the end of [month]:
  /// Total Borrowed Amount - Total Repayments (clamped at 0).
  double pendingBorrowedAsOf(DateTime month) {
    final pending = roundCurrency(borrowedUpTo(month) - repaymentsUpTo(month));
    return pending <= 0 ? 0.0 : pending;
  }

  double totalBorrowedOverall() =>
      roundCurrency(entries.fold<double>(0.0, (sum, e) => sum + e.amount));

  double totalRepaidOverall() =>
      roundCurrency(entries.fold<double>(0.0, (sum, e) => sum + e.totalRepaid));

  double totalPendingOverall() => roundCurrency(
    entries.fold<double>(0.0, (sum, e) => sum + e.remainingAmount),
  );

  String? addBorrowed({
    required String personName,
    required double amount,
    required DateTime borrowedDate,
    DateTime? dueDate,
    String description = '',
  }) {
    final cleanName = personName.trim();
    if (cleanName.isEmpty) {
      return "Person's name is required.";
    }
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Borrowed amount must be greater than zero.';
    }
    if (dueDate != null &&
        _dateOnly(dueDate).isBefore(_dateOnly(borrowedDate))) {
      return 'Due date cannot be earlier than the borrowed date.';
    }

    final entry = BorrowedMoneyEntry(
      id: _nextId(),
      personName: cleanName,
      amount: cleanAmount,
      borrowedDate: borrowedDate,
      dueDate: dueDate,
      description: description.trim(),
    );

    final updated = [...entries, entry]
      ..sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
    entries.assignAll(updated);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.upsertBorrowedEntry(entry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  String? updateBorrowed({
    required String id,
    required String personName,
    required double amount,
    required DateTime borrowedDate,
    DateTime? dueDate,
    bool clearDueDate = false,
    String description = '',
  }) {
    final index = entries.indexWhere((e) => e.id == id);
    if (index == -1) {
      return 'Borrowed record not found.';
    }
    final existing = entries[index];

    final cleanName = personName.trim();
    if (cleanName.isEmpty) {
      return "Person's name is required.";
    }
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Borrowed amount must be greater than zero.';
    }
    if (cleanAmount < existing.totalRepaid - 0.009) {
      return 'Borrowed amount cannot be less than already repaid (₹${existing.totalRepaid.toStringAsFixed(2)}).';
    }
    final effectiveDueDate = clearDueDate
        ? null
        : (dueDate ?? existing.dueDate);
    if (effectiveDueDate != null &&
        _dateOnly(effectiveDueDate).isBefore(_dateOnly(borrowedDate))) {
      return 'Due date cannot be earlier than the borrowed date.';
    }

    final updatedEntry = existing.copyWith(
      personName: cleanName,
      amount: cleanAmount,
      borrowedDate: borrowedDate,
      dueDate: dueDate,
      clearDueDate: clearDueDate,
      description: description.trim(),
    );

    final updated = [...entries];
    updated[index] = updatedEntry;
    updated.sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
    entries.assignAll(updated);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.upsertBorrowedEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  void deleteBorrowed(String id) {
    entries.removeWhere((e) => e.id == id);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.deleteBorrowedEntry(id));
    } else {
      _persistToStorage();
    }
  }

  String? addRepayment({
    required String borrowId,
    required double amount,
    required DateTime date,
    String note = '',
  }) {
    final index = entries.indexWhere((e) => e.id == borrowId);
    if (index == -1) {
      return 'Borrowed record not found.';
    }

    final existing = entries[index];
    final remaining = existing.remainingAmount;
    if (remaining <= 0.009) {
      return 'This borrowed amount is already fully paid.';
    }

    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Repayment amount must be greater than zero.';
    }
    if (cleanAmount > remaining + 0.009) {
      return 'Repayment cannot exceed pending balance (₹${remaining.toStringAsFixed(2)}).';
    }
    if (_dateOnly(date).isBefore(_dateOnly(existing.borrowedDate))) {
      return 'Repayment date cannot be earlier than the borrowed date.';
    }

    // Clamp tiny rounding difference when paying the exact remaining balance.
    final appliedAmount = (cleanAmount - remaining).abs() <= 0.009
        ? remaining
        : cleanAmount;

    final repayment = RepaymentEntry(
      id: _nextId(),
      amount: appliedAmount,
      date: date,
      note: note.trim(),
    );

    final updatedRepayments = [repayment, ...existing.repayments]
      ..sort((a, b) => b.date.compareTo(a.date));

    final updatedEntry = existing.copyWith(repayments: updatedRepayments);
    entries[index] = updatedEntry;
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.upsertBorrowedEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  void deleteRepayment({
    required String borrowId,
    required String repaymentId,
  }) {
    final index = entries.indexWhere((e) => e.id == borrowId);
    if (index == -1) return;

    final existing = entries[index];
    final updatedRepayments = existing.repayments
        .where((r) => r.id != repaymentId)
        .toList();
    final updatedEntry = existing.copyWith(repayments: updatedRepayments);
    entries[index] = updatedEntry;
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.upsertBorrowedEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
  }
}
