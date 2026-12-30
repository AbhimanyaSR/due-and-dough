import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/services/local_database.dart';

class BorrowedMoneyController extends GetxController {
  static const String storageKey = 'borrowed_money_by_month';

  final GetStorage _storage;
  final LocalDatabase _db;
  final entries = <BorrowedMoneyEntry>[].obs;
  int _idSequence = 0;

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;
  final Set<String> _inFlightBorrowIds = <String>{};
  final Set<String> _processedIdempotencyKeys = <String>{};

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

  /// Groups [source] borrowing records by normalized lender name for display
  /// and calculation without altering or merging database records.
  List<BorrowedPersonGroup> groupEntriesByPerson(
    Iterable<BorrowedMoneyEntry> source, {
    BorrowStatus? statusFilter,
  }) {
    final groupedMap = <String, List<BorrowedMoneyEntry>>{};
    for (final entry in source) {
      final key = normalizePersonGroupKey(entry.personName);
      groupedMap.putIfAbsent(key, () => []).add(entry);
    }

    final groups = <BorrowedPersonGroup>[];
    for (final mapEntry in groupedMap.entries) {
      final sortedEntries = [...mapEntry.value]
        ..sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
      final group = BorrowedPersonGroup(
        groupKey: mapEntry.key,
        personName: sortedEntries.first.personName,
        entries: List<BorrowedMoneyEntry>.unmodifiable(sortedEntries),
      );
      if (statusFilter != null && group.status != statusFilter) continue;
      groups.add(group);
    }

    groups.sort((a, b) => b.latestBorrowedDate.compareTo(a.latestBorrowedDate));
    return groups;
  }

  /// Groups all borrowing records across all months by lender name.
  List<BorrowedPersonGroup> groupedEntries({BorrowStatus? statusFilter}) =>
      groupEntriesByPerson(entries, statusFilter: statusFilter);

  /// Groups all borrowing records for [month] along with any outstanding
  /// unpaid loans from earlier months by lender name into one card per person.
  List<BorrowedPersonGroup> groupedEntriesForMonthView(
    DateTime month, {
    BorrowStatus? statusFilter,
  }) {
    final seenIds = <String>{};
    final combined = <BorrowedMoneyEntry>[];
    for (final entry in entriesForMonth(month)) {
      if (seenIds.add(entry.id)) {
        combined.add(entry);
      }
    }
    for (final entry in outstandingPriorEntries(month)) {
      if (seenIds.add(entry.id)) {
        combined.add(entry);
      }
    }
    return groupEntriesByPerson(combined, statusFilter: statusFilter);
  }

  /// Finds the person group across all stored borrowing records for [groupKey].
  BorrowedPersonGroup? findGroupByKey(String groupKey) {
    final normalized = normalizePersonGroupKey(groupKey);
    final matching = entries
        .where((e) => normalizePersonGroupKey(e.personName) == normalized)
        .toList();
    if (matching.isEmpty) return null;
    final groups = groupEntriesByPerson(matching);
    return groups.isEmpty ? null : groups.first;
  }

  /// Distinct lender display names, ordered by most recent borrowing.
  List<String> distinctPersonNames() {
    final seen = <String>{};
    final names = <String>[];
    final sorted = [...entries]
      ..sort((a, b) => b.borrowedDate.compareTo(a.borrowedDate));
    for (final entry in sorted) {
      final key = normalizePersonGroupKey(entry.personName);
      if (key.isNotEmpty && seen.add(key)) {
        names.add(entry.personName);
      }
    }
    return names;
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

  /// Repayments in [month] that do NOT already have a linked expense in
  /// [financeController], preventing double-deduction in cash balance.
  double unexpensedRepaymentsFor(
    DateTime month,
    FinanceController financeController,
  ) {
    final expenseIds = financeController.expenses.map((e) => e.id).toSet();
    double sum = 0.0;
    for (final entry in entries) {
      for (final repayment in entry.repayments) {
        if (!sameMonth(repayment.date, month)) continue;
        final hasLinkedExpense =
            repayment.expenseId != null &&
            repayment.expenseId!.isNotEmpty &&
            expenseIds.contains(repayment.expenseId);
        if (!hasLinkedExpense) {
          sum += repayment.amount;
        }
      }
    }
    return roundCurrency(sum);
  }

  /// Finds the loan and repayment associated with [expenseId], if any.
  ({String borrowId, RepaymentEntry repayment})? findRepaymentByExpenseId(
    String expenseId,
  ) {
    if (expenseId.isEmpty) return null;
    for (final entry in entries) {
      for (final repayment in entry.repayments) {
        if (repayment.expenseId == expenseId) {
          return (borrowId: entry.id, repayment: repayment);
        }
      }
    }
    return null;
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

  /// Cumulative borrowed amount with `borrowedDate <= asOf`.
  double borrowedUpToDate(DateTime asOf) => roundCurrency(
    entries
        .where((e) => !e.borrowedDate.isAfter(asOf))
        .fold<double>(0.0, (sum, e) => sum + e.amount),
  );

  /// Cumulative repayments with `date <= asOf`.
  double repaymentsUpToDate(DateTime asOf) {
    double sum = 0.0;
    for (final entry in entries) {
      for (final repayment in entry.repayments) {
        if (!repayment.date.isAfter(asOf)) {
          sum += repayment.amount;
        }
      }
    }
    return roundCurrency(sum);
  }

  /// Pending borrowed amount on or before exact timestamp [asOf].
  double pendingBorrowedAsOfDate(DateTime asOf) {
    final pending = roundCurrency(
      borrowedUpToDate(asOf) - repaymentsUpToDate(asOf),
    );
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
      _db.enqueueWrite(() => _db.upsertBorrowedEntry(entry));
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
      _db.enqueueWrite(() => _db.upsertBorrowedEntry(updatedEntry));
    } else {
      _persistToStorage();
    }
    return null;
  }

  void deleteBorrowed(
    String id, {
    FinanceController? financeController,
    WalletController? walletController,
  }) {
    final index = entries.indexWhere((e) => e.id == id);
    if (index == -1) return;

    final existing = entries[index];
    final fc = _resolveFinanceController(financeController);
    final wc = _resolveWalletController(walletController);

    final entriesSnapshot = List<BorrowedMoneyEntry>.from(entries);
    final expensesSnapshot = fc != null
        ? List<ExpenseEntry>.from(fc.expenses)
        : null;
    final walletsSnapshot = wc != null
        ? List<WalletAccount>.from(wc.wallets)
        : null;
    final removedIdemKeys = <String>[];

    entries.removeAt(index);
    _mutatedBeforeLoad = true;

    final refundByWallet = <String, double>{};
    for (final rep in existing.repayments) {
      if (rep.idempotencyKey != null && rep.idempotencyKey!.isNotEmpty) {
        final scoped = '$id::${rep.idempotencyKey}';
        if (_processedIdempotencyKeys.remove(scoped)) {
          removedIdemKeys.add(scoped);
        }
      }
      if (rep.expenseId != null && rep.expenseId!.isNotEmpty) {
        fc?.removeExpenseInMemory(rep.expenseId!, persist: !_db.isOpen);
      }
      if (rep.walletId != null && rep.walletId!.isNotEmpty && rep.amount > 0) {
        refundByWallet[rep.walletId!] = roundCurrency(
          (refundByWallet[rep.walletId!] ?? 0.0) + rep.amount,
        );
      }
    }

    for (final refund in refundByWallet.entries) {
      wc?.applyWalletDeltaInMemory(
        refund.key,
        refund.value,
        persist: !_db.isOpen,
      );
    }

    if (_db.isOpen) {
      _db.enqueueWrite(() async {
        try {
          await _db.deleteBorrowedEntryAtomic(id);
        } catch (_) {
          entries.assignAll(entriesSnapshot);
          _processedIdempotencyKeys.addAll(removedIdemKeys);
          if (fc != null && expensesSnapshot != null) {
            fc.restoreExpensesSnapshot(expensesSnapshot);
          }
          if (wc != null && walletsSnapshot != null) {
            wc.restoreWalletsSnapshot(walletsSnapshot);
          }
          rethrow;
        }
      });
    } else {
      _persistToStorage();
    }
  }

  FinanceController? _resolveFinanceController(FinanceController? override) =>
      override ??
      (Get.isRegistered<FinanceController>()
          ? Get.find<FinanceController>()
          : null);

  WalletController? _resolveWalletController(WalletController? override) =>
      override ??
      (Get.isRegistered<WalletController>()
          ? Get.find<WalletController>()
          : null);

  String? _normalizedIdempotencyKey(String borrowId, String? rawKey) {
    final trimmed = rawKey?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return '$borrowId::$trimmed';
  }

  ({
    String? error,
    int index,
    BorrowedMoneyEntry? existing,
    double appliedAmount,
    String? walletId,
    String? walletName,
  })
  _validateRepayment({
    required String borrowId,
    required double amount,
    required DateTime date,
    String? walletId,
    WalletController? walletController,
    String? idempotencyKey,
  }) {
    final index = entries.indexWhere((e) => e.id == borrowId);
    if (index == -1) {
      return (
        error: 'Borrowed record not found.',
        index: -1,
        existing: null,
        appliedAmount: 0.0,
        walletId: null,
        walletName: null,
      );
    }

    final existing = entries[index];
    final cleanIdemKey = idempotencyKey?.trim();
    final scopedKey = _normalizedIdempotencyKey(borrowId, cleanIdemKey);
    if (scopedKey != null &&
        (_processedIdempotencyKeys.contains(scopedKey) ||
            existing.repayments.any((r) => r.idempotencyKey == cleanIdemKey))) {
      return (
        error: 'Duplicate repayment request ignored.',
        index: index,
        existing: existing,
        appliedAmount: 0.0,
        walletId: null,
        walletName: null,
      );
    }

    final remaining = existing.remainingAmount;
    if (remaining <= 0.009) {
      return (
        error: 'This borrowed amount is already fully paid.',
        index: index,
        existing: existing,
        appliedAmount: 0.0,
        walletId: null,
        walletName: null,
      );
    }

    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return (
        error: 'Repayment amount must be greater than zero.',
        index: index,
        existing: existing,
        appliedAmount: 0.0,
        walletId: null,
        walletName: null,
      );
    }
    if (cleanAmount > remaining + 0.009) {
      return (
        error:
            'Repayment cannot exceed pending balance (₹${remaining.toStringAsFixed(2)}).',
        index: index,
        existing: existing,
        appliedAmount: 0.0,
        walletId: null,
        walletName: null,
      );
    }
    if (_dateOnly(date).isBefore(_dateOnly(existing.borrowedDate))) {
      return (
        error: 'Repayment date cannot be earlier than the borrowed date.',
        index: index,
        existing: existing,
        appliedAmount: 0.0,
        walletId: null,
        walletName: null,
      );
    }

    final cleanWalletId = (walletId != null && walletId.trim().isNotEmpty)
        ? walletId.trim()
        : null;
    String? resolvedWalletName;
    if (cleanWalletId != null) {
      final wallet = walletController?.findById(cleanWalletId);
      if (walletController != null && wallet == null) {
        return (
          error: 'Selected wallet/account not found.',
          index: index,
          existing: existing,
          appliedAmount: 0.0,
          walletId: null,
          walletName: null,
        );
      }
      resolvedWalletName = wallet?.name;
    }

    // Clamp tiny rounding difference when paying the exact remaining balance.
    final appliedAmount = (cleanAmount - remaining).abs() <= 0.009
        ? remaining
        : cleanAmount;

    return (
      error: null,
      index: index,
      existing: existing,
      appliedAmount: appliedAmount,
      walletId: cleanWalletId,
      walletName: resolvedWalletName,
    );
  }

  ({RepaymentEntry repayment, ExpenseEntry expense}) _buildRepaymentRecords({
    required BorrowedMoneyEntry existing,
    required double appliedAmount,
    required DateTime date,
    required String note,
    String? walletId,
    String? walletName,
    String? idempotencyKey,
    FinanceController? financeController,
  }) {
    final expense = financeController != null
        ? financeController.createBorrowedRepaymentExpense(
            personName: existing.personName,
            amount: appliedAmount,
            date: date,
            walletId: walletId,
            walletName: walletName,
          )
        : ExpenseEntry(
            id: 'exp_${_nextId()}',
            title: 'Repayment to ${existing.personName}',
            category: FinanceController.borrowedRepaymentCategory,
            amount: appliedAmount,
            date: date,
            walletId: walletId,
            walletName: walletName,
          );

    final cleanIdemKey = idempotencyKey?.trim();
    final repayment = RepaymentEntry(
      id: _nextId(),
      amount: appliedAmount,
      date: date,
      note: note.trim(),
      walletId: walletId,
      walletName: walletName,
      expenseId: expense.id,
      idempotencyKey: (cleanIdemKey != null && cleanIdemKey.isNotEmpty)
          ? cleanIdemKey
          : null,
    );

    return (repayment: repayment, expense: expense);
  }

  /// Atomically records a borrowed-money repayment, deducts from [walletId]
  /// (if selected), and creates an expense transaction in finance history.
  Future<String?> recordRepayment({
    required String borrowId,
    required double amount,
    required DateTime date,
    String note = '',
    String? walletId,
    WalletController? walletController,
    FinanceController? financeController,
    String? idempotencyKey,
    Future<void> Function()? beforeCommit,
  }) async {
    if (_inFlightBorrowIds.contains(borrowId)) {
      return 'Repayment is already being processed.';
    }
    _inFlightBorrowIds.add(borrowId);

    try {
      final fc = _resolveFinanceController(financeController);
      final wc = _resolveWalletController(walletController);

      await ready;
      if (fc != null) await fc.ready;
      if (wc != null) await wc.ready;
      if (_db.isOpen) {
        await _db.flush();
      }

      final check = _validateRepayment(
        borrowId: borrowId,
        amount: amount,
        date: date,
        walletId: walletId,
        walletController: wc,
        idempotencyKey: idempotencyKey,
      );
      if (check.error != null) return check.error;

      final existing = check.existing!;
      final records = _buildRepaymentRecords(
        existing: existing,
        appliedAmount: check.appliedAmount,
        date: date,
        note: note,
        walletId: check.walletId,
        walletName: check.walletName,
        idempotencyKey: idempotencyKey,
        financeController: fc,
      );

      final scopedKey = _normalizedIdempotencyKey(borrowId, idempotencyKey);

      if (_db.isOpen) {
        try {
          final result = await _db.recordBorrowedRepaymentAtomic(
            borrowId: borrowId,
            repayment: records.repayment,
            expense: records.expense,
            walletId: check.walletId,
            beforeCommit: beforeCommit,
          );
          final latestIdx = entries.indexWhere((e) => e.id == borrowId);
          if (latestIdx != -1) {
            entries[latestIdx] = result.updatedEntry;
          }
          _mutatedBeforeLoad = true;
          if (scopedKey != null) {
            _processedIdempotencyKeys.add(scopedKey);
          }
          fc?.recordExternalExpense(result.expense, persist: false);
          if (result.updatedWallet != null) {
            wc?.applyWalletAccountInMemory(result.updatedWallet!);
          }
          return null;
        } catch (e) {
          return e.toString().replaceFirst('Bad state: ', '');
        }
      }

      // GetStorage / in-memory fallback with snapshot rollback on failure.
      final entriesSnapshot = List<BorrowedMoneyEntry>.from(entries);
      final expensesSnapshot = fc != null
          ? List<ExpenseEntry>.from(fc.expenses)
          : null;
      final walletsSnapshot = wc != null
          ? List<WalletAccount>.from(wc.wallets)
          : null;

      try {
        final updatedRepayments = [records.repayment, ...existing.repayments]
          ..sort((a, b) => b.date.compareTo(a.date));
        entries[check.index] = existing.copyWith(repayments: updatedRepayments);
        _mutatedBeforeLoad = true;
        _persistToStorage();

        fc?.recordExternalExpense(records.expense, persist: true);
        if (check.walletId != null) {
          wc?.applyWalletDeltaInMemory(
            check.walletId!,
            -check.appliedAmount,
            persist: true,
          );
        }
        if (scopedKey != null) {
          _processedIdempotencyKeys.add(scopedKey);
        }
        return null;
      } catch (e) {
        entries.assignAll(entriesSnapshot);
        _persistToStorage();
        if (fc != null && expensesSnapshot != null) {
          fc.restoreExpensesSnapshot(expensesSnapshot);
        }
        if (wc != null && walletsSnapshot != null) {
          wc.restoreWalletsSnapshot(walletsSnapshot);
        }
        return 'Failed to save repayment: $e';
      }
    } finally {
      _inFlightBorrowIds.remove(borrowId);
    }
  }

  /// Atomically records a repayment against a person's grouped loans.
  ///
  /// When [targetBorrowId] is specified, applies the repayment to that loan.
  /// Otherwise, allocates [amount] across the person's unpaid loans in
  /// oldest-first order without merging or overwriting underlying SQLite rows.
  Future<String?> recordGroupRepayment({
    required String personKey,
    required double amount,
    required DateTime date,
    String note = '',
    String? walletId,
    String? targetBorrowId,
    WalletController? walletController,
    FinanceController? financeController,
    String? idempotencyKey,
    Future<void> Function()? beforeCommit,
  }) async {
    final cleanTarget = targetBorrowId?.trim();
    if (cleanTarget != null && cleanTarget.isNotEmpty) {
      return recordRepayment(
        borrowId: cleanTarget,
        amount: amount,
        date: date,
        note: note,
        walletId: walletId,
        walletController: walletController,
        financeController: financeController,
        idempotencyKey: idempotencyKey,
        beforeCommit: beforeCommit,
      );
    }

    final fc = _resolveFinanceController(financeController);
    final wc = _resolveWalletController(walletController);

    await ready;
    if (fc != null) await fc.ready;
    if (wc != null) await wc.ready;
    if (_db.isOpen) {
      await _db.flush();
    }

    final group = findGroupByKey(personKey);
    if (group == null) {
      return 'Borrowed record not found.';
    }

    final unpaidAll = group.unpaidEntriesOldestFirst;
    if (unpaidAll.isEmpty || group.remainingDebt <= 0.009) {
      return 'This borrowed amount is already fully paid.';
    }

    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Repayment amount must be greater than zero.';
    }
    if (cleanAmount > group.remainingDebt + 0.009) {
      return 'Repayment cannot exceed pending balance (₹${group.remainingDebt.toStringAsFixed(2)}).';
    }

    final dateOnly = _dateOnly(date);
    final eligibleLoans = unpaidAll
        .where((e) => !_dateOnly(e.borrowedDate).isAfter(dateOnly))
        .toList();
    final eligibleTotal = roundCurrency(
      eligibleLoans.fold<double>(0.0, (sum, e) => sum + e.remainingAmount),
    );
    if (eligibleLoans.isEmpty) {
      return 'Repayment date cannot be earlier than the borrowed date.';
    }
    if (cleanAmount > eligibleTotal + 0.009) {
      return 'Repayment exceeds balance borrowed on or before this date (₹${eligibleTotal.toStringAsFixed(2)}).';
    }

    final cleanWalletId = (walletId != null && walletId.trim().isNotEmpty)
        ? walletId.trim()
        : null;
    String? resolvedWalletName;
    if (cleanWalletId != null) {
      final wallet = wc?.findById(cleanWalletId);
      if (wc != null && wallet == null) {
        return 'Selected wallet/account not found.';
      }
      resolvedWalletName = wallet?.name;
    }

    // Clamp tiny rounding difference when paying the exact group remaining balance.
    double remainingToAllocate =
        (cleanAmount - group.remainingDebt).abs() <= 0.009
        ? group.remainingDebt
        : cleanAmount;

    final cleanIdemKey = idempotencyKey?.trim();
    final planned =
        <
          ({
            String borrowId,
            RepaymentEntry repayment,
            ExpenseEntry expense,
            double appliedAmount,
            String? scopedKey,
          })
        >[];

    for (var i = 0; i < eligibleLoans.length; i++) {
      if (remainingToAllocate <= 0.009) break;
      final loan = eligibleLoans[i];
      if (_inFlightBorrowIds.contains(loan.id)) {
        return 'Repayment is already being processed.';
      }
      final sliceKey = (cleanIdemKey != null && cleanIdemKey.isNotEmpty)
          ? '${cleanIdemKey}_$i'
          : null;
      final scopedKey = _normalizedIdempotencyKey(loan.id, sliceKey);
      if (scopedKey != null &&
          (_processedIdempotencyKeys.contains(scopedKey) ||
              loan.repayments.any((r) => r.idempotencyKey == sliceKey))) {
        return 'Duplicate repayment request ignored.';
      }

      final sliceAmount = remainingToAllocate >= loan.remainingAmount - 0.009
          ? loan.remainingAmount
          : roundCurrency(remainingToAllocate);
      remainingToAllocate = roundCurrency(remainingToAllocate - sliceAmount);

      final records = _buildRepaymentRecords(
        existing: loan,
        appliedAmount: sliceAmount,
        date: date,
        note: note,
        walletId: cleanWalletId,
        walletName: resolvedWalletName,
        idempotencyKey: sliceKey,
        financeController: fc,
      );
      planned.add((
        borrowId: loan.id,
        repayment: records.repayment,
        expense: records.expense,
        appliedAmount: sliceAmount,
        scopedKey: scopedKey,
      ));
    }

    final lockedIds = planned.map((p) => p.borrowId).toList();
    _inFlightBorrowIds.addAll(lockedIds);

    try {
      if (_db.isOpen) {
        try {
          final result = await _db.recordBorrowedGroupRepaymentAtomic(
            allocations: planned
                .map(
                  (p) => (
                    borrowId: p.borrowId,
                    repayment: p.repayment,
                    expense: p.expense,
                  ),
                )
                .toList(),
            walletId: cleanWalletId,
            beforeCommit: beforeCommit,
          );
          for (final updatedEntry in result.updatedEntries) {
            final idx = entries.indexWhere((e) => e.id == updatedEntry.id);
            if (idx != -1) {
              entries[idx] = updatedEntry;
            }
          }
          _mutatedBeforeLoad = true;
          for (final p in planned) {
            if (p.scopedKey != null) {
              _processedIdempotencyKeys.add(p.scopedKey!);
            }
          }
          for (final exp in result.expenses) {
            fc?.recordExternalExpense(exp, persist: false);
          }
          if (result.updatedWallet != null) {
            wc?.applyWalletAccountInMemory(result.updatedWallet!);
          }
          return null;
        } catch (e) {
          return e.toString().replaceFirst('Bad state: ', '');
        }
      }

      // GetStorage / in-memory fallback with snapshot rollback.
      final entriesSnapshot = List<BorrowedMoneyEntry>.from(entries);
      final expensesSnapshot = fc != null
          ? List<ExpenseEntry>.from(fc.expenses)
          : null;
      final walletsSnapshot = wc != null
          ? List<WalletAccount>.from(wc.wallets)
          : null;

      try {
        double totalApplied = 0.0;
        for (final p in planned) {
          final idx = entries.indexWhere((e) => e.id == p.borrowId);
          if (idx == -1) continue;
          final existing = entries[idx];
          final updatedRepayments = [p.repayment, ...existing.repayments]
            ..sort((a, b) => b.date.compareTo(a.date));
          entries[idx] = existing.copyWith(repayments: updatedRepayments);
          totalApplied = roundCurrency(totalApplied + p.appliedAmount);
        }
        _mutatedBeforeLoad = true;
        _persistToStorage();

        for (final p in planned) {
          fc?.recordExternalExpense(p.expense, persist: true);
          if (p.scopedKey != null) {
            _processedIdempotencyKeys.add(p.scopedKey!);
          }
        }
        if (cleanWalletId != null && totalApplied > 0) {
          wc?.applyWalletDeltaInMemory(
            cleanWalletId,
            -totalApplied,
            persist: true,
          );
        }
        return null;
      } catch (e) {
        entries.assignAll(entriesSnapshot);
        _persistToStorage();
        if (fc != null && expensesSnapshot != null) {
          fc.restoreExpensesSnapshot(expensesSnapshot);
        }
        if (wc != null && walletsSnapshot != null) {
          wc.restoreWalletsSnapshot(walletsSnapshot);
        }
        return 'Failed to save repayment: $e';
      }
    } finally {
      _inFlightBorrowIds.removeAll(lockedIds);
    }
  }

  /// Synchronous repayment API (used by existing synchronous callers/tests).
  /// Updates borrowed balance, expense history, and optional wallet atomically
  /// with snapshot rollback if the queued SQLite transaction fails.
  String? addRepayment({
    required String borrowId,
    required double amount,
    required DateTime date,
    String note = '',
    String? walletId,
    WalletController? walletController,
    FinanceController? financeController,
    String? idempotencyKey,
  }) {
    if (_inFlightBorrowIds.contains(borrowId)) {
      return 'Repayment is already being processed.';
    }

    final fc = _resolveFinanceController(financeController);
    final wc = _resolveWalletController(walletController);

    final check = _validateRepayment(
      borrowId: borrowId,
      amount: amount,
      date: date,
      walletId: walletId,
      walletController: wc,
      idempotencyKey: idempotencyKey,
    );
    if (check.error != null) return check.error;

    final existing = check.existing!;
    final records = _buildRepaymentRecords(
      existing: existing,
      appliedAmount: check.appliedAmount,
      date: date,
      note: note,
      walletId: check.walletId,
      walletName: check.walletName,
      idempotencyKey: idempotencyKey,
      financeController: fc,
    );

    final entriesSnapshot = List<BorrowedMoneyEntry>.from(entries);
    final expensesSnapshot = fc != null
        ? List<ExpenseEntry>.from(fc.expenses)
        : null;
    final walletsSnapshot = wc != null
        ? List<WalletAccount>.from(wc.wallets)
        : null;
    final scopedKey = _normalizedIdempotencyKey(borrowId, idempotencyKey);

    try {
      final updatedRepayments = [records.repayment, ...existing.repayments]
        ..sort((a, b) => b.date.compareTo(a.date));
      final updatedEntry = existing.copyWith(repayments: updatedRepayments);
      entries[check.index] = updatedEntry;
      _mutatedBeforeLoad = true;
      if (scopedKey != null) {
        _processedIdempotencyKeys.add(scopedKey);
      }

      fc?.recordExternalExpense(records.expense, persist: !_db.isOpen);
      if (check.walletId != null) {
        wc?.applyWalletDeltaInMemory(
          check.walletId!,
          -check.appliedAmount,
          persist: !_db.isOpen,
        );
      }

      if (_db.isOpen) {
        _db.enqueueWrite(() async {
          try {
            await _db.recordBorrowedRepaymentAtomic(
              borrowId: borrowId,
              repayment: records.repayment,
              expense: records.expense,
              walletId: check.walletId,
            );
          } catch (_) {
            entries.assignAll(entriesSnapshot);
            if (scopedKey != null) {
              _processedIdempotencyKeys.remove(scopedKey);
            }
            if (fc != null && expensesSnapshot != null) {
              fc.restoreExpensesSnapshot(expensesSnapshot);
            }
            if (wc != null && walletsSnapshot != null) {
              wc.restoreWalletsSnapshot(walletsSnapshot);
            }
            rethrow;
          }
        });
      } else {
        _persistToStorage();
      }
      return null;
    } catch (e) {
      entries.assignAll(entriesSnapshot);
      if (scopedKey != null) {
        _processedIdempotencyKeys.remove(scopedKey);
      }
      if (fc != null && expensesSnapshot != null) {
        fc.restoreExpensesSnapshot(expensesSnapshot);
      }
      if (wc != null && walletsSnapshot != null) {
        wc.restoreWalletsSnapshot(walletsSnapshot);
      }
      if (!_db.isOpen) {
        _persistToStorage();
      }
      return 'Failed to save repayment: $e';
    }
  }

  void deleteRepayment({
    required String borrowId,
    required String repaymentId,
    FinanceController? financeController,
    WalletController? walletController,
  }) {
    final index = entries.indexWhere((e) => e.id == borrowId);
    if (index == -1) return;

    final existing = entries[index];
    RepaymentEntry? removed;
    for (final r in existing.repayments) {
      if (r.id == repaymentId) {
        removed = r;
        break;
      }
    }
    if (removed == null) return;

    final updatedRepayments = existing.repayments
        .where((r) => r.id != repaymentId)
        .toList();
    final updatedEntry = existing.copyWith(repayments: updatedRepayments);
    entries[index] = updatedEntry;
    _mutatedBeforeLoad = true;
    if (removed.idempotencyKey != null) {
      _processedIdempotencyKeys.remove('$borrowId::${removed.idempotencyKey}');
    }

    final fc = _resolveFinanceController(financeController);
    final wc = _resolveWalletController(walletController);

    if (removed.expenseId != null && removed.expenseId!.isNotEmpty) {
      fc?.removeExpenseInMemory(removed.expenseId!, persist: !_db.isOpen);
    }
    if (removed.walletId != null && removed.walletId!.isNotEmpty) {
      wc?.applyWalletDeltaInMemory(
        removed.walletId!,
        removed.amount,
        persist: !_db.isOpen,
      );
    }

    if (_db.isOpen) {
      _db.enqueueWrite(() async {
        await _db.deleteBorrowedRepaymentAtomic(
          borrowId: borrowId,
          repaymentId: repaymentId,
        );
      });
    } else {
      _persistToStorage();
    }
  }
}
