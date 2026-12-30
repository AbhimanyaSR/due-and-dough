import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/local_database.dart';

class FinanceController extends GetxController {
  static const String borrowedRepaymentCategory = 'Loan Repayment';

  final selectedMonth = DateTime(DateTime.now().year, DateTime.now().month).obs;
  final incomes = <IncomeEntry>[].obs;
  final expenses = <ExpenseEntry>[].obs;
  final isSyncing = false.obs;
  final GetStorage _storage;
  final AuthBackend _backend;
  final LocalDatabase _db;

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;
  static int _lastIdMicros = 0;

  static String _nextTransactionId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastIdMicros = now > _lastIdMicros ? now : _lastIdMicros + 1;
    return _lastIdMicros.toString();
  }

  // TEMPORARILY DISABLED – LOCAL ONLY MODE
  // Defaults to LocalAuthBackend + SQLite. Inject SupabaseAuthBackend() to re-enable cloud sync.
  FinanceController({
    GetStorage? storage,
    AuthBackend? backend,
    LocalDatabase? db,
  }) : _storage = storage ?? GetStorage(),
       _db = db ?? LocalDatabase.instance,
       _backend = backend ?? LocalAuthBackend(db: db ?? LocalDatabase.instance);

  Future<void> get ready => _readyCompleter.future;

  bool get _isLocalOnly => _backend is LocalAuthBackend;

  String? get _currentAuthUserId {
    if (!Get.isRegistered<AuthController>()) return null;
    return Get.find<AuthController>().session.value?.userId;
  }

  WalletController? get _walletController =>
      Get.isRegistered<WalletController>()
      ? Get.find<WalletController>()
      : null;

  @override
  void onInit() {
    final savedIncome = _storage.read<List>('finance_incomes') ?? [];
    final savedExpenses = _storage.read<List>('finance_expenses') ?? [];
    incomes.assignAll(
      savedIncome.map(
        (e) => IncomeEntry.fromJson(Map<String, dynamic>.from(e)),
      ),
    );
    expenses.assignAll(
      savedExpenses.map(
        (e) => ExpenseEntry.fromJson(Map<String, dynamic>.from(e)),
      ),
    );
    super.onInit();
    if (_db.isOpen) {
      unawaited(loadFromDatabase());
    } else {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
      // TEMPORARILY DISABLED – LOCAL ONLY MODE
      final uid = _currentAuthUserId;
      if (!_isLocalOnly && uid != null && _backend.isAvailable) {
        unawaited(syncTransactionsForUser(uid));
      }
    }
  }

  void _persistIncomesToStorage() {
    _storage.write('finance_incomes', incomes.map((e) => e.toJson()).toList());
  }

  void _persistExpensesToStorage() {
    _storage.write(
      'finance_expenses',
      expenses.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> loadFromDatabase() async {
    try {
      await _db.migrateFromGetStorageIfNeeded(_storage);
      final data = await _db.fetchTransactions();
      if (!_mutatedBeforeLoad) {
        incomes.assignAll(data.incomes);
        expenses.assignAll(data.expenses);
      } else {
        final existingIncomeIds = incomes.map((e) => e.id).toSet();
        for (final inc in incomes) {
          await _db.upsertIncome(inc);
        }
        incomes.assignAll(
          [
            ...incomes,
            ...data.incomes.where((e) => !existingIncomeIds.contains(e.id)),
          ]..sort((a, b) => b.date.compareTo(a.date)),
        );

        final existingExpenseIds = expenses.map((e) => e.id).toSet();
        for (final exp in expenses) {
          await _db.upsertExpense(exp);
        }
        expenses.assignAll(
          [
            ...expenses,
            ...data.expenses.where((e) => !existingExpenseIds.contains(e.id)),
          ]..sort((a, b) => b.date.compareTo(a.date)),
        );
      }
      // TEMPORARILY DISABLED – LOCAL ONLY MODE
      final uid = _currentAuthUserId;
      if (!_isLocalOnly && uid != null && _backend.isAvailable) {
        await syncTransactionsForUser(uid);
      }
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  bool sameMonth(DateTime date, DateTime month) =>
      date.year == month.year && date.month == month.month;

  void previousMonth() {
    final m = selectedMonth.value;
    selectedMonth.value = DateTime(m.year, m.month - 1);
  }

  void nextMonth() {
    final m = selectedMonth.value;
    selectedMonth.value = DateTime(m.year, m.month + 1);
  }

  void setMonth(DateTime month) {
    selectedMonth.value = DateTime(month.year, month.month);
  }

  /// Earned income for [month]. Borrowed money and unreturned lent money are excluded.
  double incomeFor(DateTime month) => roundCurrency(
    incomes
        .where((e) => sameMonth(e.date, month))
        .fold<double>(0.0, (s, e) => s + e.amount),
  );

  /// Earned income for [month]. Borrowed money and returned lent principal
  /// are excluded (returned principal is a cash inflow, not earned income).
  double receivedIncomeFor(
    DateTime month, [
    MoneyToReceiveController? receiveController,
  ]) => incomeFor(month);

  double expensesFor(DateTime month) => roundCurrency(
    expenses
        .where((e) => sameMonth(e.date, month))
        .fold<double>(0.0, (s, e) => s + e.amount),
  );

  /// Earned balance (Income - Expenses) without borrowed/lent cash flow.
  double balanceFor(DateTime month) =>
      roundCurrency(incomeFor(month) - expensesFor(month));

  DateTime _endOfMonth(DateTime month) =>
      DateTime(month.year, month.month + 1, 0, 23, 59, 59, 999);

  DateTime _normalizeCutoff(DateTime asOf) {
    if (asOf.hour == 0 &&
        asOf.minute == 0 &&
        asOf.second == 0 &&
        asOf.millisecond == 0 &&
        asOf.microsecond == 0) {
      return DateTime(asOf.year, asOf.month, asOf.day, 23, 59, 59, 999);
    }
    return asOf;
  }

  /// Returns true when [expense] represents a borrowed-money repayment rather
  /// than a normal living expense, preventing double deduction in cash balance.
  bool isLoanRepaymentExpense(
    ExpenseEntry expense, [
    BorrowedMoneyController? borrowedController,
  ]) {
    final resolvedBorrowed =
        borrowedController ??
        (Get.isRegistered<BorrowedMoneyController>()
            ? Get.find<BorrowedMoneyController>()
            : null);
    if (resolvedBorrowed != null &&
        resolvedBorrowed.findRepaymentByExpenseId(expense.id) != null) {
      return true;
    }
    if (expense.category == borrowedRepaymentCategory) {
      if (resolvedBorrowed == null || resolvedBorrowed.entries.isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// Normal (non-repayment) expense entries during [month].
  List<ExpenseEntry> normalExpenseEntriesFor(
    DateTime month, [
    BorrowedMoneyController? borrowedController,
  ]) => expenses
      .where(
        (e) =>
            sameMonth(e.date, month) &&
            !isLoanRepaymentExpense(e, borrowedController),
      )
      .toList();

  /// Normal (non-repayment) expenses during [month].
  double normalExpensesFor(
    DateTime month, [
    BorrowedMoneyController? borrowedController,
  ]) => roundCurrency(
    normalExpenseEntriesFor(
      month,
      borrowedController,
    ).fold<double>(0.0, (s, e) => s + e.amount),
  );

  /// Calculates available cash as of [asOf] by replaying actual cash movements
  /// in chronological transaction-date order up to [asOf].
  ///
  /// Loan repayments are separated from normal expenses so a repayment is
  /// deducted once on its repayment date and never double-deducted from later
  /// income.
  double cashBalanceAsOf(
    DateTime asOf, {
    double? openingBalance,
    WalletController? walletController,
    BorrowedMoneyController? borrowedController,
    MoneyToReceiveController? receiveController,
  }) {
    final cutoff = _normalizeCutoff(asOf);
    final resolvedWalletCtrl = walletController ?? _walletController;
    final initialBalance =
        openingBalance ?? (resolvedWalletCtrl?.totalOpeningBalance ?? 0.0);
    final events = <({DateTime date, int priority, double delta})>[];

    for (final inc in incomes) {
      if (!inc.date.isAfter(cutoff)) {
        events.add((date: inc.date, priority: 1, delta: inc.amount));
      }
    }
    for (final exp in expenses) {
      if (!exp.date.isAfter(cutoff) &&
          !isLoanRepaymentExpense(exp, borrowedController)) {
        events.add((date: exp.date, priority: 3, delta: -exp.amount));
      }
    }
    if (borrowedController != null) {
      for (final entry in borrowedController.entries) {
        if (!entry.borrowedDate.isAfter(cutoff)) {
          events.add((
            date: entry.borrowedDate,
            priority: 0,
            delta: entry.amount,
          ));
        }
        for (final rep in entry.repayments) {
          if (!rep.date.isAfter(cutoff)) {
            events.add((date: rep.date, priority: 2, delta: -rep.amount));
          }
        }
      }
    }
    if (receiveController != null) {
      for (final entry in receiveController.entries) {
        if (!entry.givenDate.isAfter(cutoff)) {
          events.add((
            date: entry.givenDate,
            priority: 3,
            delta: -entry.amount,
          ));
        }
        for (final payment in entry.repayments) {
          if (!payment.date.isAfter(cutoff)) {
            events.add((
              date: payment.date,
              priority: 1,
              delta: payment.amount,
            ));
          }
        }
      }
    }

    events.sort((a, b) {
      final dateCmp = a.date.compareTo(b.date);
      if (dateCmp != 0) return dateCmp;
      return a.priority.compareTo(b.priority);
    });

    double runningCash = roundCurrency(initialBalance);
    for (final event in events) {
      runningCash = roundCurrency(runningCash + event.delta);
    }
    return runningCash;
  }

  /// Available Balance as of [asOf] equals the continuous chronological
  /// running cash balance across all cash movements up to [asOf]
  /// (Opening balance + borrowed received + earned income + lent repayments
  /// received - normal expenses - loan repayments - money lent).
  /// Pending debt is tracked separately without reducing current available cash.
  double netAvailableBalanceAsOf(
    DateTime asOf, {
    double? openingBalance,
    WalletController? walletController,
    BorrowedMoneyController? borrowedController,
    MoneyToReceiveController? receiveController,
  }) {
    final cutoff = _normalizeCutoff(asOf);
    return cashBalanceAsOf(
      cutoff,
      openingBalance: openingBalance,
      walletController: walletController,
      borrowedController: borrowedController,
      receiveController: receiveController,
    );
  }

  /// Cash Balance = Income + Borrowed Received + Lent Repayments Received - Expenses - Borrowed Repayments - Money Lent
  double cashBalanceFor(
    DateTime month, {
    required double borrowedReceived,
    required double repayments,
    double lentGiven = 0.0,
    double lentReceived = 0.0,
  }) {
    return roundCurrency(
      incomeFor(month) +
          borrowedReceived +
          lentReceived -
          expensesFor(month) -
          repayments -
          lentGiven,
    );
  }

  /// Available Balance based on actual cash movements (pending liabilities
  /// are tracked separately and not double-deducted from current cash).
  double netAvailableBalanceFor(
    DateTime month, {
    required double borrowedReceived,
    required double repayments,
    required double pendingBorrowed,
    double lentGiven = 0.0,
    double lentReceived = 0.0,
  }) {
    return cashBalanceFor(
      month,
      borrowedReceived: borrowedReceived,
      repayments: repayments,
      lentGiven: lentGiven,
      lentReceived: lentReceived,
    );
  }

  double cashBalanceWithBorrowed(
    DateTime month,
    BorrowedMoneyController borrowedController, {
    double? openingBalance,
    WalletController? walletController,
  }) {
    return cashBalanceAsOf(
      _endOfMonth(month),
      openingBalance: openingBalance,
      walletController: walletController,
      borrowedController: borrowedController,
    );
  }

  double netAvailableBalanceWithBorrowed(
    DateTime month,
    BorrowedMoneyController borrowedController, {
    double? openingBalance,
    WalletController? walletController,
  }) {
    return netAvailableBalanceAsOf(
      _endOfMonth(month),
      openingBalance: openingBalance,
      walletController: walletController,
      borrowedController: borrowedController,
    );
  }

  double cashBalanceWithTracking(
    DateTime month, {
    double? openingBalance,
    WalletController? walletController,
    required BorrowedMoneyController borrowedController,
    required MoneyToReceiveController receiveController,
  }) {
    return cashBalanceAsOf(
      _endOfMonth(month),
      openingBalance: openingBalance,
      walletController: walletController,
      borrowedController: borrowedController,
      receiveController: receiveController,
    );
  }

  double netAvailableBalanceWithTracking(
    DateTime month, {
    double? openingBalance,
    WalletController? walletController,
    required BorrowedMoneyController borrowedController,
    required MoneyToReceiveController receiveController,
  }) {
    return netAvailableBalanceAsOf(
      _endOfMonth(month),
      openingBalance: openingBalance,
      walletController: walletController,
      borrowedController: borrowedController,
      receiveController: receiveController,
    );
  }

  /// Returns all distinct months that have income, expense, borrowed, or lent history.
  List<DateTime> availableHistoryMonths([
    BorrowedMoneyController? borrowedController,
    MoneyToReceiveController? receiveController,
  ]) {
    final months = <String, DateTime>{};
    void addDate(DateTime d) {
      final normalized = DateTime(d.year, d.month);
      months[monthKeyFor(normalized)] = normalized;
    }

    addDate(DateTime.now());
    addDate(selectedMonth.value);
    for (final i in incomes) {
      addDate(i.date);
    }
    for (final e in expenses) {
      addDate(e.date);
    }
    if (borrowedController != null) {
      for (final b in borrowedController.entries) {
        addDate(b.borrowedDate);
        for (final r in b.repayments) {
          addDate(r.date);
        }
      }
    }
    if (receiveController != null) {
      for (final entry in receiveController.entries) {
        addDate(entry.givenDate);
        for (final p in entry.repayments) {
          addDate(p.date);
        }
      }
    }

    final sorted = months.values.toList()..sort((a, b) => b.compareTo(a));
    return sorted;
  }

  void addIncome({
    required String title,
    required double amount,
    required DateTime date,
    String? walletId,
    String? walletName,
    WalletController? walletController,
  }) {
    final cleanAmount = roundCurrency(amount);
    final wc = walletController ?? _walletController;
    final resolvedWalletName = walletName ?? wc?.resolveWalletName(walletId);
    final entry = IncomeEntry(
      id: _nextTransactionId(),
      title: title,
      amount: cleanAmount,
      date: date,
      walletId: walletId,
      walletName: (resolvedWalletName != null && resolvedWalletName.isNotEmpty)
          ? resolvedWalletName
          : null,
    );
    incomes.insert(0, entry);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.upsertIncome(entry));
    } else {
      _persistIncomesToStorage();
    }

    if (walletId != null && walletId.isNotEmpty && wc != null) {
      unawaited(wc.adjustBalance(walletId, cleanAmount));
    }

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    final uid = _currentAuthUserId;
    if (!_isLocalOnly && uid != null && _backend.isAvailable) {
      unawaited(
        _backend
            .upsertTransaction(
              userId: uid,
              row: {
                'wallet_id': entry.walletId,
                'client_id': 'inc_${entry.id}',
                'tx_type': 'income',
                'title': entry.title.trim().isEmpty
                    ? 'Income'
                    : entry.title.trim(),
                'category': 'Income',
                'amount': cleanAmount <= 0 ? 0.01 : cleanAmount,
                'occurred_on': entry.date.toIso8601String(),
                'month_key': monthKeyFor(entry.date),
              },
            )
            .catchError((_) {}),
      );
    }
  }

  void addExpense({
    required String title,
    required String category,
    required double amount,
    required DateTime date,
    String? walletId,
    String? walletName,
    WalletController? walletController,
  }) {
    final cleanAmount = roundCurrency(amount);
    final wc = walletController ?? _walletController;
    final resolvedWalletName = walletName ?? wc?.resolveWalletName(walletId);
    final entry = ExpenseEntry(
      id: _nextTransactionId(),
      title: title,
      category: category,
      amount: cleanAmount,
      date: date,
      walletId: walletId,
      walletName: (resolvedWalletName != null && resolvedWalletName.isNotEmpty)
          ? resolvedWalletName
          : null,
    );
    expenses.insert(0, entry);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.upsertExpense(entry));
    } else {
      _persistExpensesToStorage();
    }

    if (walletId != null && walletId.isNotEmpty && wc != null) {
      unawaited(wc.adjustBalance(walletId, -cleanAmount));
    }

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    final uid = _currentAuthUserId;
    if (!_isLocalOnly && uid != null && _backend.isAvailable) {
      unawaited(
        _backend
            .upsertTransaction(
              userId: uid,
              row: {
                'wallet_id': entry.walletId,
                'client_id': 'exp_${entry.id}',
                'tx_type': 'expense',
                'title': entry.title.trim().isEmpty
                    ? 'Expense'
                    : entry.title.trim(),
                'category': entry.category,
                'amount': cleanAmount <= 0 ? 0.01 : cleanAmount,
                'occurred_on': entry.date.toIso8601String(),
                'month_key': monthKeyFor(entry.date),
              },
            )
            .catchError((_) {}),
      );
    }
  }

  void deleteIncome(String id) {
    final idx = incomes.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final removed = incomes[idx];
    incomes.removeAt(idx);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.deleteTransaction(id, txType: 'income'));
    } else {
      _persistIncomesToStorage();
    }

    if (removed.walletId != null && removed.walletId!.isNotEmpty) {
      final wc = _walletController;
      if (wc != null) {
        unawaited(wc.adjustBalance(removed.walletId!, -removed.amount));
      }
    }

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    final uid = _currentAuthUserId;
    if (!_isLocalOnly && uid != null && _backend.isAvailable) {
      unawaited(
        _backend
            .deleteTransactionByClientId(userId: uid, clientId: 'inc_$id')
            .catchError((_) {}),
      );
    }
  }

  /// Builds a borrowed-money repayment expense without mutating wallets.
  ExpenseEntry createBorrowedRepaymentExpense({
    required String personName,
    required double amount,
    required DateTime date,
    String? walletId,
    String? walletName,
  }) {
    final cleanAmount = roundCurrency(amount);
    final resolvedWalletName =
        walletName ?? _walletController?.resolveWalletName(walletId);
    return ExpenseEntry(
      id: _nextTransactionId(),
      title: 'Repayment to $personName',
      category: borrowedRepaymentCategory,
      amount: cleanAmount,
      date: date,
      walletId: walletId,
      walletName: (resolvedWalletName != null && resolvedWalletName.isNotEmpty)
          ? resolvedWalletName
          : null,
    );
  }

  /// Inserts an expense into reactive memory without adjusting wallet balances.
  void recordExternalExpense(ExpenseEntry entry, {bool persist = true}) {
    if (expenses.any((e) => e.id == entry.id)) return;
    expenses.insert(0, entry);
    _mutatedBeforeLoad = true;
    if (persist) {
      if (_db.isOpen) {
        _db.trackWrite(_db.upsertExpense(entry));
      } else {
        _persistExpensesToStorage();
      }
    }
  }

  /// Removes an expense from reactive memory after an external atomic delete.
  void removeExpenseInMemory(String expenseId, {bool persist = true}) {
    expenses.removeWhere((e) => e.id == expenseId);
    _mutatedBeforeLoad = true;
    if (persist && !_db.isOpen) {
      _persistExpensesToStorage();
    }
  }

  /// Restores expenses from a snapshot after an aborted/failed operation.
  void restoreExpensesSnapshot(List<ExpenseEntry> snapshot) {
    expenses.assignAll(snapshot);
    if (!_db.isOpen) {
      _persistExpensesToStorage();
    }
  }

  void deleteExpense(String id) {
    final idx = expenses.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    if (Get.isRegistered<BorrowedMoneyController>()) {
      final borrowedCtrl = Get.find<BorrowedMoneyController>();
      final linked = borrowedCtrl.findRepaymentByExpenseId(id);
      if (linked != null) {
        borrowedCtrl.deleteRepayment(
          borrowId: linked.borrowId,
          repaymentId: linked.repayment.id,
          financeController: this,
          walletController: _walletController,
        );
        return;
      }
    }
    final removed = expenses[idx];
    expenses.removeAt(idx);
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.deleteTransaction(id, txType: 'expense'));
    } else {
      _persistExpensesToStorage();
    }

    if (removed.walletId != null && removed.walletId!.isNotEmpty) {
      final wc = _walletController;
      if (wc != null) {
        unawaited(wc.adjustBalance(removed.walletId!, removed.amount));
      }
    }

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    final uid = _currentAuthUserId;
    if (!_isLocalOnly && uid != null && _backend.isAvailable) {
      unawaited(
        _backend
            .deleteTransactionByClientId(userId: uid, clientId: 'exp_$id')
            .catchError((_) {}),
      );
    }
  }

  /// Merges remote Supabase `transactions` into local lists without overwriting
  /// or duplicating existing GetStorage records.
  Future<void> syncTransactionsForUser(String userId) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly || !_backend.isAvailable || _currentAuthUserId != userId) {
      return;
    }
    isSyncing.value = true;
    try {
      final remoteRows = await _backend.fetchTransactions(userId);
      final existingIncomeIds = incomes.map((e) => e.id).toSet();
      final existingExpenseIds = expenses.map((e) => e.id).toSet();
      final wc = _walletController;

      final addedIncomes = <IncomeEntry>[];
      final addedExpenses = <ExpenseEntry>[];

      for (final row in remoteRows) {
        final rawCid = row['client_id']?.toString() ?? '';
        final txType = row['tx_type']?.toString() ?? '';
        final title = row['title']?.toString() ?? '';
        final category = row['category']?.toString() ?? 'Other';
        final amount = roundCurrency((row['amount'] as num?)?.toDouble() ?? 0);
        final occurredOn =
            DateTime.tryParse(row['occurred_on']?.toString() ?? '') ??
            DateTime.now();
        final walletId = row['wallet_id']?.toString();
        final walletName = wc?.resolveWalletName(walletId);

        if (txType == 'income') {
          final id = rawCid.startsWith('inc_')
              ? rawCid.substring(4)
              : (rawCid.isNotEmpty ? rawCid : row['id']?.toString() ?? '');
          if (id.isNotEmpty && !existingIncomeIds.contains(id)) {
            existingIncomeIds.add(id);
            addedIncomes.add(
              IncomeEntry(
                id: id,
                title: title.isEmpty ? 'Income' : title,
                amount: amount,
                date: occurredOn,
                walletId: walletId,
                walletName: (walletName != null && walletName.isNotEmpty)
                    ? walletName
                    : null,
              ),
            );
          }
        } else if (txType == 'expense') {
          final id = rawCid.startsWith('exp_')
              ? rawCid.substring(4)
              : (rawCid.isNotEmpty ? rawCid : row['id']?.toString() ?? '');
          if (id.isNotEmpty && !existingExpenseIds.contains(id)) {
            existingExpenseIds.add(id);
            addedExpenses.add(
              ExpenseEntry(
                id: id,
                title: title.isEmpty ? 'Expense' : title,
                category: category,
                amount: amount,
                date: occurredOn,
                walletId: walletId,
                walletName: (walletName != null && walletName.isNotEmpty)
                    ? walletName
                    : null,
              ),
            );
          }
        }
      }

      if (addedIncomes.isNotEmpty) {
        final merged = [...incomes, ...addedIncomes]
          ..sort((a, b) => b.date.compareTo(a.date));
        incomes.assignAll(merged);
      }
      if (addedExpenses.isNotEmpty) {
        final merged = [...expenses, ...addedExpenses]
          ..sort((a, b) => b.date.compareTo(a.date));
        expenses.assignAll(merged);
      }
    } catch (_) {
      // Preserve existing local records cleanly on offline/sync failure.
    } finally {
      isSyncing.value = false;
    }
  }
}
