import 'dart:async';

import 'package:get/get.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/recurring_transaction_model.dart';
import 'package:todo_app/services/local_database.dart';

class RecurringTransactionController extends GetxController {
  final LocalDatabase _db;
  final items = <RecurringTransaction>[].obs;

  final Completer<void> _readyCompleter = Completer<void>();
  int _idSequence = 0;

  RecurringTransactionController({LocalDatabase? db})
    : _db = db ?? LocalDatabase.instance;

  Future<void> get ready => _readyCompleter.future;

  String _nextId() =>
      'rec_${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

  @override
  void onInit() {
    super.onInit();
    if (_db.isOpen) {
      unawaited(loadFromDatabase());
    } else if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  Future<void> loadFromDatabase() async {
    try {
      await _db.initialize();
      final rows = await _db.fetchRecurringRows();
      items.assignAll(rows.map(RecurringTransaction.fromRow).toList());
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  List<RecurringTransaction> get activeItems =>
      items.where((e) => e.isActive).toList();

  List<RecurringTransaction> dueItems([DateTime? asOf]) =>
      items.where((e) => e.isDue(asOf)).toList();

  double get estimatedMonthlyIncome {
    return roundCurrency(
      activeItems
          .where((e) => e.txType == RecurringTxType.income)
          .fold<double>(0.0, (sum, e) => sum + _monthlyEquivalent(e)),
    );
  }

  double get estimatedMonthlyExpense {
    return roundCurrency(
      activeItems
          .where((e) => e.txType == RecurringTxType.expense)
          .fold<double>(0.0, (sum, e) => sum + _monthlyEquivalent(e)),
    );
  }

  double _monthlyEquivalent(RecurringTransaction item) {
    switch (item.frequency) {
      case RecurrenceFrequency.daily:
        return item.amount * 30;
      case RecurrenceFrequency.weekly:
        return item.amount * 4.33;
      case RecurrenceFrequency.monthly:
        return item.amount;
      case RecurrenceFrequency.yearly:
        return item.amount / 12;
    }
  }

  Future<String?> addRecurring({
    required RecurringTxType txType,
    required String title,
    required double amount,
    required RecurrenceFrequency frequency,
    required DateTime nextRunOn,
    String category = 'Bills',
    String? walletId,
    String? walletName,
    String notes = '',
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Title is required.';
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) return 'Amount must be greater than zero.';

    final item = RecurringTransaction(
      id: _nextId(),
      txType: txType,
      title: cleanTitle,
      category: txType == RecurringTxType.income ? 'Income' : category,
      amount: cleanAmount,
      frequency: frequency,
      nextRunOn: DateTime(nextRunOn.year, nextRunOn.month, nextRunOn.day),
      walletId: walletId,
      walletName: walletName,
      isActive: true,
      notes: notes.trim(),
    );

    items.insert(0, item);
    _sortItems();
    if (_db.isOpen) {
      await _db.upsertRecurringRow(item.toRow());
    }
    return null;
  }

  Future<String?> updateRecurring({
    required String id,
    required RecurringTxType txType,
    required String title,
    required double amount,
    required RecurrenceFrequency frequency,
    required DateTime nextRunOn,
    String category = 'Bills',
    String? walletId,
    String? walletName,
    bool? isActive,
    String notes = '',
  }) async {
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return 'Recurring item not found.';
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Title is required.';
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) return 'Amount must be greater than zero.';

    final updated = items[idx].copyWith(
      txType: txType,
      title: cleanTitle,
      category: txType == RecurringTxType.income ? 'Income' : category,
      amount: cleanAmount,
      frequency: frequency,
      nextRunOn: DateTime(nextRunOn.year, nextRunOn.month, nextRunOn.day),
      walletId: walletId,
      clearWallet: walletId == null,
      walletName: walletName,
      isActive: isActive,
      notes: notes.trim(),
    );
    items[idx] = updated;
    _sortItems();
    if (_db.isOpen) {
      await _db.upsertRecurringRow(updated.toRow());
    }
    return null;
  }

  Future<void> toggleActive(String id) async {
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final updated = items[idx].copyWith(isActive: !items[idx].isActive);
    items[idx] = updated;
    _sortItems();
    if (_db.isOpen) {
      await _db.upsertRecurringRow(updated.toRow());
    }
  }

  Future<void> deleteRecurring(String id) async {
    items.removeWhere((e) => e.id == id);
    if (_db.isOpen) {
      await _db.deleteRecurringRow(id);
    }
  }

  /// Posts all due active recurring items up to [asOf] into [FinanceController]
  /// and advances their next scheduled dates. Returns count of generated entries.
  Future<int> processDueTransactions({
    FinanceController? financeController,
    WalletController? walletController,
    DateTime? asOf,
  }) async {
    final fc =
        financeController ??
        (Get.isRegistered<FinanceController>()
            ? Get.find<FinanceController>()
            : null);
    if (fc == null) return 0;

    final wc =
        walletController ??
        (Get.isRegistered<WalletController>()
            ? Get.find<WalletController>()
            : null);

    final ref = asOf ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    int generatedCount = 0;

    for (int i = 0; i < items.length; i++) {
      var item = items[i];
      if (!item.isActive) continue;

      var cursor = DateTime(
        item.nextRunOn.year,
        item.nextRunOn.month,
        item.nextRunOn.day,
      );
      int safetyGuard = 0;

      while (!cursor.isAfter(today) && safetyGuard < 36) {
        _recordTransaction(fc, wc, item, cursor);
        generatedCount++;
        safetyGuard++;
        item = item.copyWith(
          lastGeneratedOn: cursor,
          nextRunOn: item.frequency.nextDateFrom(cursor),
        );
        cursor = item.nextRunOn;
      }

      if (safetyGuard > 0) {
        items[i] = item;
        if (_db.isOpen) {
          await _db.upsertRecurringRow(item.toRow());
        }
      }
    }

    if (generatedCount > 0) {
      _sortItems();
    }
    return generatedCount;
  }

  /// Manually records a single occurrence immediately without waiting for due date.
  Future<void> logOccurrenceNow(
    String id, {
    FinanceController? financeController,
    WalletController? walletController,
  }) async {
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final fc =
        financeController ??
        (Get.isRegistered<FinanceController>()
            ? Get.find<FinanceController>()
            : null);
    if (fc == null) return;
    final wc =
        walletController ??
        (Get.isRegistered<WalletController>()
            ? Get.find<WalletController>()
            : null);

    final item = items[idx];
    final now = DateTime.now();
    _recordTransaction(fc, wc, item, now);

    final updated = item.copyWith(
      lastGeneratedOn: now,
      nextRunOn: item.frequency.nextDateFrom(item.nextRunOn),
    );
    items[idx] = updated;
    _sortItems();
    if (_db.isOpen) {
      await _db.upsertRecurringRow(updated.toRow());
    }
  }

  void _recordTransaction(
    FinanceController fc,
    WalletController? wc,
    RecurringTransaction item,
    DateTime date,
  ) {
    if (item.txType == RecurringTxType.income) {
      fc.addIncome(
        title: item.title,
        amount: item.amount,
        date: date,
        walletId: item.walletId,
        walletName: item.walletName,
        walletController: wc,
      );
    } else {
      fc.addExpense(
        title: item.title,
        category: item.category,
        amount: item.amount,
        date: date,
        walletId: item.walletId,
        walletName: item.walletName,
        walletController: wc,
      );
    }
  }

  void _sortItems() {
    items.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.nextRunOn.compareTo(b.nextRunOn);
    });
  }
}
