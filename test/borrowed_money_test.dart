import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/screens/borrowed_money_detail_screen.dart';
import 'package:todo_app/screens/borrowed_money_screen.dart';
import 'package:todo_app/screens/budget_planner_screen.dart';
import 'package:todo_app/screens/finance_screen.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/screens/reports_screen.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_app_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return tempDir.path;
        });
    await GetStorage.init();
  });

  tearDownAll(() async {
    try {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore transient Windows file lock from GetStorage flush on exit.
    }
  });

  late GetStorage storage;

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'test_container_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    storage = await createTestStorage();
  });

  group('BorrowedMoneyController & Financial Calculations', () {
    test(
      'records borrowed entry, partial and full repayments, and prevents over-repayment',
      () async {
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));

        final addErr = borrowedCtrl.addBorrowed(
          personName: 'Rahul',
          amount: 100.0,
          borrowedDate: DateTime(2026, 12, 5),
          dueDate: DateTime(2026, 12, 25),
          description: 'Lunch split',
        );
        expect(addErr, isNull);
        expect(borrowedCtrl.entries.length, 1);

        var entry = borrowedCtrl.entries.first;
        expect(entry.status, BorrowStatus.pending);
        expect(entry.remainingAmount, 100.0);
        expect(entry.totalRepaid, 0.0);

        // Invalid repayments should be rejected
        expect(
          borrowedCtrl.addRepayment(
            borrowId: entry.id,
            amount: 0,
            date: DateTime(2026, 12, 6),
          ),
          isNotNull,
        );
        expect(
          borrowedCtrl.addRepayment(
            borrowId: entry.id,
            amount: 150.0,
            date: DateTime(2026, 12, 6),
          ),
          isNotNull,
        );
        expect(
          borrowedCtrl.addRepayment(
            borrowId: entry.id,
            amount: 20.0,
            date: DateTime(2026, 12, 1), // before borrowedDate
          ),
          isNotNull,
        );

        // Valid partial repayment
        final partialErr = borrowedCtrl.addRepayment(
          borrowId: entry.id,
          amount: 33.33,
          date: DateTime(2026, 12, 10),
          note: 'UPI',
        );
        expect(partialErr, isNull);

        entry = borrowedCtrl.entries.first;
        expect(entry.status, BorrowStatus.partiallyPaid);
        expect(entry.totalRepaid, 33.33);
        expect(entry.remainingAmount, 66.67);

        // Cannot exceed remaining balance
        expect(
          borrowedCtrl.addRepayment(
            borrowId: entry.id,
            amount: 66.68,
            date: DateTime(2026, 12, 12),
          ),
          isNotNull,
        );

        // Full remaining repayment
        final fullErr = borrowedCtrl.addRepayment(
          borrowId: entry.id,
          amount: 66.67,
          date: DateTime(2026, 12, 15),
          note: 'Cash',
        );
        expect(fullErr, isNull);

        entry = borrowedCtrl.entries.first;
        expect(entry.status, BorrowStatus.fullyPaid);
        expect(entry.totalRepaid, 100.0);
        expect(entry.remainingAmount, 0.0);
        expect(entry.repayments.length, 2);

        // Deleting a repayment updates status back to Partially Paid
        borrowedCtrl.deleteRepayment(
          borrowId: entry.id,
          repaymentId: entry.repayments.first.id,
        );
        entry = borrowedCtrl.entries.first;
        expect(entry.status, BorrowStatus.partiallyPaid);
        expect(entry.remainingAmount, 66.67);
      },
    );

    test(
      'calculates cash balance, pending borrowed, and net available balance without counting borrowed money as income',
      () async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));

        final dec = DateTime(2026, 12);
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 10000,
          date: DateTime(2026, 12, 1),
        );
        financeCtrl.addExpense(
          title: 'Rent',
          category: 'Rent',
          amount: 3000,
          date: DateTime(2026, 12, 3),
        );
        borrowedCtrl.addBorrowed(
          personName: 'Alex',
          amount: 2000,
          borrowedDate: DateTime(2026, 12, 5),
        );
        borrowedCtrl.addRepayment(
          borrowId: borrowedCtrl.entries.first.id,
          amount: 500,
          date: DateTime(2026, 12, 12),
        );

        // Earned income must NOT include borrowed money or treat repayment as negative income
        expect(financeCtrl.incomeFor(dec), 10000);
        // Repayment (500) is recorded as an expense transaction alongside Rent (3000)
        expect(financeCtrl.expensesFor(dec), 3500);
        expect(borrowedCtrl.borrowedFor(dec), 2000);
        expect(borrowedCtrl.repaymentsFor(dec), 500);
        expect(borrowedCtrl.unexpensedRepaymentsFor(dec, financeCtrl), 0);

        // Cash Balance = 10000 + 2000 - 3500 (not deducted twice) = 8500
        expect(financeCtrl.cashBalanceWithBorrowed(dec, borrowedCtrl), 8500);

        // Pending Borrowed = 2000 - 500 = 1500
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 1500);

        // Net Available Balance = continuous running balance (8500)
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          8500,
        );
      },
    );

    test(
      'preserves monthly history across month switches and persists across controller restarts',
      () async {
        var financeCtrl = Get.put(FinanceController(storage: storage));
        var borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));

        borrowedCtrl.addBorrowed(
          personName: 'Nov Lender',
          amount: 3000,
          borrowedDate: DateTime(2026, 11, 10),
        );
        final novLoanId = borrowedCtrl.entries.first.id;

        borrowedCtrl.addBorrowed(
          personName: 'Dec Lender',
          amount: 1000,
          borrowedDate: DateTime(2026, 12, 4),
        );
        borrowedCtrl.addRepayment(
          borrowId: novLoanId,
          amount: 1000,
          date: DateTime(2026, 12, 8),
        );

        // Switching months does not delete historical entries
        financeCtrl.setMonth(DateTime(2026, 11));
        expect(borrowedCtrl.entriesForMonth(DateTime(2026, 11)).length, 1);
        expect(borrowedCtrl.pendingBorrowedAsOf(DateTime(2026, 11)), 3000);

        financeCtrl.setMonth(DateTime(2026, 12));
        expect(borrowedCtrl.entriesForMonth(DateTime(2026, 12)).length, 1);
        // Total borrowed up to Dec = 4000, repaid up to Dec = 1000 => pending 3000
        expect(borrowedCtrl.pendingBorrowedAsOf(DateTime(2026, 12)), 3000);

        // Verify month-wise structure in GetStorage
        final storedMap = storage.read<Map>(BorrowedMoneyController.storageKey);
        expect(storedMap, isNotNull);
        expect(storedMap!.containsKey('2026-11'), isTrue);
        expect(storedMap.containsKey('2026-12'), isTrue);

        // Simulate app restart by resetting GetX and recreating controllers
        Get.reset();
        Get.testMode = true;
        financeCtrl = Get.put(FinanceController(storage: storage));
        borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));

        expect(borrowedCtrl.entries.length, 2);
        final restoredNovLoan = borrowedCtrl.findById(novLoanId);
        expect(restoredNovLoan, isNotNull);
        expect(restoredNovLoan!.totalRepaid, 1000);
        expect(restoredNovLoan.remainingAmount, 2000);
        expect(restoredNovLoan.status, BorrowStatus.partiallyPaid);
      },
    );

    test(
      'partial and full repayments deduct selected wallet once, record expense, persist in SQLite, and do not alter income',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_repayment_sqlite_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        var db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        var walletCtrl = Get.put(
          WalletController(backend: backend, storage: storage, db: db),
        );
        var financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        var borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
        ]);

        await walletCtrl.addWallet(
          name: 'Cash',
          type: WalletType.cash,
          openingBalance: 1000,
          isPrimary: true,
        );
        await walletCtrl.addWallet(
          name: 'HDFC Bank',
          type: WalletType.bank,
          openingBalance: 5000,
        );

        final cashWallet = walletCtrl.wallets.firstWhere(
          (w) => w.name == 'Cash',
        );
        final bankWallet = walletCtrl.wallets.firstWhere(
          (w) => w.name == 'HDFC Bank',
        );

        final dec = DateTime(2026, 12);
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 10000,
          date: DateTime(2026, 12, 1),
          walletId: bankWallet.id,
          walletName: bankWallet.name,
          walletController: walletCtrl,
        );
        // Bank balance is now 5000 + 10000 = 15000
        expect(walletCtrl.findById(bankWallet.id)?.currentBalance, 15000);

        borrowedCtrl.addBorrowed(
          personName: 'Rohan',
          amount: 1200,
          borrowedDate: DateTime(2026, 12, 5),
        );
        final loanId = borrowedCtrl.entries.first.id;

        // 1. Partial repayment from non-primary HDFC Bank wallet (450)
        final partialErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 450,
          date: DateTime(2026, 12, 10),
          note: 'NEFT',
          walletId: bankWallet.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
        );
        expect(partialErr, isNull);

        var entry = borrowedCtrl.findById(loanId)!;
        expect(entry.status, BorrowStatus.partiallyPaid);
        expect(entry.totalRepaid, 450);
        expect(entry.remainingAmount, 750);
        expect(walletCtrl.findById(bankWallet.id)?.currentBalance, 14550);
        expect(walletCtrl.findById(cashWallet.id)?.currentBalance, 1000);
        expect(financeCtrl.incomeFor(dec), 10000);
        expect(financeCtrl.expensesFor(dec), 450);
        expect(financeCtrl.expenses.length, 1);
        expect(
          financeCtrl.expenses.first.category,
          FinanceController.borrowedRepaymentCategory,
        );
        expect(financeCtrl.expenses.first.walletId, bankWallet.id);
        // Cash Balance = 6000 (opening) + 10000 + 1200 - 450 = 16750 (not deducted twice)
        expect(financeCtrl.cashBalanceWithBorrowed(dec, borrowedCtrl), 16750);
        // Available Balance = 16750 (pending debt tracked separately as 750)
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          16750,
        );

        // 2. Over-repayment (> 750) must fail without modifying wallet or expenses
        final overErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 800,
          date: DateTime(2026, 12, 11),
          walletId: cashWallet.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
        );
        expect(overErr, isNotNull);
        expect(walletCtrl.findById(cashWallet.id)?.currentBalance, 1000);
        expect(financeCtrl.expenses.length, 1);
        expect(borrowedCtrl.findById(loanId)?.remainingAmount, 750);

        // 3. Full remaining repayment from Cash wallet (750)
        final fullErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 750,
          date: DateTime(2026, 12, 15),
          note: 'Settled',
          walletId: cashWallet.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
        );
        expect(fullErr, isNull);

        entry = borrowedCtrl.findById(loanId)!;
        expect(entry.status, BorrowStatus.fullyPaid);
        expect(entry.totalRepaid, 1200);
        expect(entry.remainingAmount, 0);
        expect(walletCtrl.findById(cashWallet.id)?.currentBalance, 250);
        expect(walletCtrl.findById(bankWallet.id)?.currentBalance, 14550);
        expect(financeCtrl.incomeFor(dec), 10000);
        expect(financeCtrl.expensesFor(dec), 1200);
        expect(financeCtrl.expenses.length, 2);
        expect(financeCtrl.cashBalanceWithBorrowed(dec, borrowedCtrl), 16000);
        // Available Balance = 16000
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          16000,
        );

        // 4. Reload from SQLite in a fresh session and verify persistence
        await db.close();
        Get.reset();
        Get.testMode = true;

        db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend2 = LocalAuthBackend(db: db);
        walletCtrl = Get.put(
          WalletController(backend: backend2, storage: storage, db: db),
        );
        financeCtrl = Get.put(
          FinanceController(backend: backend2, storage: storage, db: db),
        );
        borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
        ]);

        final restoredLoan = borrowedCtrl.findById(loanId)!;
        expect(restoredLoan.status, BorrowStatus.fullyPaid);
        expect(restoredLoan.totalRepaid, 1200);
        expect(restoredLoan.remainingAmount, 0);
        expect(walletCtrl.findById(bankWallet.id)?.currentBalance, 14550);
        expect(walletCtrl.findById(cashWallet.id)?.currentBalance, 250);
        expect(financeCtrl.expenses.length, 2);
        expect(financeCtrl.expensesFor(dec), 1200);
        expect(financeCtrl.incomeFor(dec), 10000);
        expect(financeCtrl.cashBalanceWithBorrowed(dec, borrowedCtrl), 16000);

        await db.close();
      },
    );

    test(
      'repayment of 4000 against 4100 borrowed reduces debt to 100 and deducts Remaining Cash Balance even when no wallet exists',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_4100_4000_no_wallet_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        final walletCtrl = Get.put(
          WalletController(backend: backend, storage: storage, db: db),
        );
        final financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        final borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        final receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        // Ensure no wallet exists
        expect(walletCtrl.wallets, isEmpty);

        final dec = DateTime(2026, 12);
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 10000,
          date: DateTime(2026, 12, 1),
        );

        borrowedCtrl.addBorrowed(
          personName: 'Vikram',
          amount: 4100,
          borrowedDate: DateTime(2026, 12, 5),
        );
        final loanId = borrowedCtrl.entries.first.id;

        // Before repayment: Cash = 10000 + 4100 = 14100
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          14100,
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          14100,
        );

        // Repay 4000 with no wallet present
        final err = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 4000,
          date: DateTime(2026, 12, 12),
          note: 'Cash paid',
          walletController: walletCtrl,
          financeController: financeCtrl,
        );
        expect(err, isNull);

        final entry = borrowedCtrl.findById(loanId)!;
        expect(entry.remainingAmount, 100);
        expect(entry.status, BorrowStatus.partiallyPaid);
        expect(borrowedCtrl.repaymentsFor(dec), 4000);
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 100);
        // Income must not be modified
        expect(financeCtrl.incomeFor(dec), 10000);
        // Recorded once as an expense
        expect(financeCtrl.expenses.length, 1);
        expect(financeCtrl.expensesFor(dec), 4000);
        expect(borrowedCtrl.unexpensedRepaymentsFor(dec, financeCtrl), 0);
        // Remaining Cash Balance = 10000 + 4100 - 4000 = 10100 (not 14100 and not 6100)
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          10100,
        );
        // Available Balance = 10000 + 4100 - 4000 = 10100 (pending debt 100 tracked separately)
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          10100,
        );

        await db.close();
      },
    );

    test(
      'upgrades legacy v1 database with 4100 borrowed and 4000 repayment by backfilling expense without double deduction',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_legacy_v1_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;

        // Create a v1 SQLite database with pre-fix borrowed_repayments (no expense_id column)
        final legacyDb = await openDatabase(
          dbPath,
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)
            ''');
            await db.execute('''
              CREATE TABLE profiles (
                id TEXT PRIMARY KEY, user_id TEXT NOT NULL,
                full_name TEXT NOT NULL DEFAULT 'Personal Ledger',
                email TEXT NOT NULL DEFAULT 'local@device',
                mobile_number TEXT NOT NULL DEFAULT '',
                date_of_birth TEXT NULL,
                country TEXT NOT NULL DEFAULT 'India',
                currency TEXT NOT NULL DEFAULT 'INR',
                language TEXT NOT NULL DEFAULT 'English',
                avatar_url TEXT NULL, avatar_path TEXT NULL,
                onboarding_completed INTEGER NOT NULL DEFAULT 1,
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE wallets (
                id TEXT PRIMARY KEY, user_id TEXT NULL, name TEXT NOT NULL,
                wallet_type TEXT NOT NULL, opening_balance REAL NOT NULL DEFAULT 0.0,
                current_balance REAL NOT NULL DEFAULT 0.0, currency TEXT NOT NULL DEFAULT 'INR',
                is_primary INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL, pending_sync INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE tasks (
                id TEXT PRIMARY KEY, text TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0,
                due_date TEXT NULL, priority TEXT NOT NULL DEFAULT 'medium',
                category TEXT NOT NULL DEFAULT 'Personal', notes TEXT NOT NULL DEFAULT '',
                sort_order INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE transactions (
                id TEXT PRIMARY KEY, tx_type TEXT NOT NULL, title TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'Other', amount REAL NOT NULL,
                occurred_on TEXT NOT NULL, month_key TEXT NOT NULL,
                wallet_id TEXT NULL, wallet_name TEXT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE borrowed_money (
                id TEXT PRIMARY KEY, person_name TEXT NOT NULL, amount REAL NOT NULL,
                borrowed_date TEXT NOT NULL, due_date TEXT NULL,
                description TEXT NOT NULL DEFAULT '', month_key TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE borrowed_repayments (
                id TEXT PRIMARY KEY, borrow_id TEXT NOT NULL, amount REAL NOT NULL,
                date TEXT NOT NULL, note TEXT NOT NULL DEFAULT ''
              )
            ''');
            await db.execute('''
              CREATE TABLE money_to_receive (
                id TEXT PRIMARY KEY, person_name TEXT NOT NULL, amount REAL NOT NULL,
                given_date TEXT NOT NULL, expected_return_date TEXT NULL,
                notes TEXT NOT NULL DEFAULT '', month_key TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE money_to_receive_repayments (
                id TEXT PRIMARY KEY, receive_id TEXT NOT NULL, amount REAL NOT NULL,
                date TEXT NOT NULL, note TEXT NOT NULL DEFAULT ''
              )
            ''');
            await db.execute('''
              CREATE TABLE budgets (
                id TEXT PRIMARY KEY, user_id TEXT NULL, month_key TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'Overall',
                monthly_income_target REAL NOT NULL DEFAULT 0.0,
                monthly_budget_limit REAL NOT NULL DEFAULT 0.0,
                currency TEXT NOT NULL DEFAULT 'INR', created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL, pending_sync INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE savings_goals (
                id TEXT PRIMARY KEY, user_id TEXT NULL, title TEXT NOT NULL,
                target_amount REAL NOT NULL, current_amount REAL NOT NULL DEFAULT 0.0,
                target_date TEXT NULL, currency TEXT NOT NULL DEFAULT 'INR',
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
                pending_sync INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE savings_contributions (
                id TEXT PRIMARY KEY, goal_id TEXT NOT NULL, amount REAL NOT NULL,
                date TEXT NOT NULL, wallet_id TEXT NULL, wallet_name TEXT NULL,
                note TEXT NOT NULL DEFAULT ''
              )
            ''');
            await db.execute('''
              CREATE TABLE recurring_transactions (
                id TEXT PRIMARY KEY, tx_type TEXT NOT NULL, title TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'Bills', amount REAL NOT NULL,
                frequency TEXT NOT NULL, next_run_on TEXT NOT NULL,
                last_generated_on TEXT NULL, wallet_id TEXT NULL, wallet_name TEXT NULL,
                is_active INTEGER NOT NULL DEFAULT 1, notes TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE reminders (
                id TEXT PRIMARY KEY, title TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '',
                remind_at TEXT NOT NULL, related_type TEXT NOT NULL DEFAULT 'general',
                related_id TEXT NULL, is_done INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL
              )
            ''');
          },
        );

        await legacyDb.insert('borrowed_money', {
          'id': 'b_legacy_1',
          'person_name': 'Suresh',
          'amount': 4100.0,
          'borrowed_date': DateTime(2026, 12, 2).toIso8601String(),
          'due_date': null,
          'description': '',
          'month_key': '2026-12',
        });
        await legacyDb.insert('borrowed_repayments', {
          'id': 'rep_legacy_1',
          'borrow_id': 'b_legacy_1',
          'amount': 4000.0,
          'date': DateTime(2026, 12, 10).toIso8601String(),
          'note': 'Legacy repayment',
        });
        await legacyDb.close();

        // Open with LocalDatabase (runs v1 -> v3 upgrade)
        final db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        final financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        final borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        await Future.wait([financeCtrl.ready, borrowedCtrl.ready]);

        final dec = DateTime(2026, 12);
        expect(borrowedCtrl.entries.first.remainingAmount, 100);
        expect(borrowedCtrl.repaymentsFor(dec), 4000);
        expect(financeCtrl.expenses.length, 1);
        expect(financeCtrl.expensesFor(dec), 4000);
        expect(borrowedCtrl.unexpensedRepaymentsFor(dec, financeCtrl), 0);
        // 0 income + 4100 borrowed - 4000 repaid = 100 Cash / Available Balance
        expect(financeCtrl.cashBalanceWithBorrowed(dec, borrowedCtrl), 100);
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          100,
        );

        await db.close();
      },
    );

    test(
      'prevents duplicate repayments via idempotency key and concurrent calls, and rolls back atomically on DB failure',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_repayment_atomic_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        final walletCtrl = Get.put(
          WalletController(backend: backend, storage: storage, db: db),
        );
        final financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        final borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
        ]);

        await walletCtrl.addWallet(
          name: 'Primary Wallet',
          type: WalletType.upi,
          openingBalance: 2000,
          isPrimary: true,
        );
        final wallet = walletCtrl.primaryWallet!;
        final now = DateTime(2026, 12, 10);

        borrowedCtrl.addBorrowed(
          personName: 'Meera',
          amount: 1000,
          borrowedDate: now,
        );
        final loanId = borrowedCtrl.entries.first.id;

        // 1. Atomic rollback when SQLite fails mid-transaction
        final failErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 400,
          date: now,
          walletId: wallet.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
          beforeCommit: () async {
            throw StateError('Simulated SQLite failure');
          },
        );
        expect(failErr, contains('Simulated SQLite failure'));
        expect(borrowedCtrl.findById(loanId)?.remainingAmount, 1000);
        expect(borrowedCtrl.findById(loanId)?.repayments, isEmpty);
        expect(walletCtrl.findById(wallet.id)?.currentBalance, 2000);
        expect(financeCtrl.expenses, isEmpty);

        // Verify SQLite tables also rolled back completely
        final dbBorrowed = await db.fetchBorrowedEntries();
        final dbTxs = await db.fetchTransactions();
        final dbWallets = await db.fetchWallets();
        expect(dbBorrowed.first.repayments, isEmpty);
        expect(dbTxs.expenses, isEmpty);
        expect(dbWallets.first.currentBalance, 2000);

        // 2. Duplicate prevention with identical idempotencyKey
        final firstOk = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 300,
          date: now,
          walletId: wallet.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
          idempotencyKey: 'submit_1',
        );
        expect(firstOk, isNull);

        final dupErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 300,
          date: now,
          walletId: wallet.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
          idempotencyKey: 'submit_1',
        );
        expect(dupErr, isNotNull);
        expect(borrowedCtrl.findById(loanId)?.repayments.length, 1);
        expect(borrowedCtrl.findById(loanId)?.remainingAmount, 700);
        expect(walletCtrl.findById(wallet.id)?.currentBalance, 1700);
        expect(financeCtrl.expenses.length, 1);

        // 3. Concurrent calls for the same loan only process once
        final concurrentResults = await Future.wait([
          borrowedCtrl.recordRepayment(
            borrowId: loanId,
            amount: 200,
            date: now,
            walletId: wallet.id,
            walletController: walletCtrl,
            financeController: financeCtrl,
          ),
          borrowedCtrl.recordRepayment(
            borrowId: loanId,
            amount: 200,
            date: now,
            walletId: wallet.id,
            walletController: walletCtrl,
            financeController: financeCtrl,
          ),
        ]);
        expect(concurrentResults.where((e) => e == null).length, 1);
        expect(concurrentResults.where((e) => e != null).length, 1);
        expect(borrowedCtrl.findById(loanId)?.repayments.length, 2);
        expect(borrowedCtrl.findById(loanId)?.remainingAmount, 500);
        expect(walletCtrl.findById(wallet.id)?.currentBalance, 1500);
        expect(financeCtrl.expenses.length, 2);

        // 4. Deleting a repayment refunds the wallet and deletes linked expense
        final latestRepaymentId = borrowedCtrl
            .findById(loanId)!
            .repayments
            .first
            .id;
        borrowedCtrl.deleteRepayment(
          borrowId: loanId,
          repaymentId: latestRepaymentId,
          financeController: financeCtrl,
          walletController: walletCtrl,
        );
        await db.flush();
        expect(borrowedCtrl.findById(loanId)?.remainingAmount, 700);
        expect(walletCtrl.findById(wallet.id)?.currentBalance, 1700);
        expect(financeCtrl.expenses.length, 1);

        await db.close();
      },
    );

    test(
      'repayment before new freelance income keeps new income balance intact (300) and subsequent expense reduces it (250) across dates without double deduction',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_date_order_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        final financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        final borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        final receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        // 1. Previous borrowed amount: ₹100 (even from a prior month!)
        borrowedCtrl.addBorrowed(
          personName: 'Friend',
          amount: 100,
          borrowedDate: DateTime(2026, 11, 20),
        );
        final loanId = borrowedCtrl.entries.first.id;

        // 2. Repayment of ₹100 happens BEFORE new freelance income
        final repErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 100,
          date: DateTime(2026, 12, 5),
          note: 'Returned loan',
          financeController: financeCtrl,
        );
        expect(repErr, isNull);

        // Repayment appears in expense history under Loan Repayment, debt = ₹0
        expect(financeCtrl.expenses.length, 1);
        expect(
          financeCtrl.expenses.first.category,
          FinanceController.borrowedRepaymentCategory,
        );
        expect(financeCtrl.expenses.first.amount, 100);
        expect(borrowedCtrl.findById(loanId)?.remainingAmount, 0);
        expect(borrowedCtrl.pendingBorrowedAsOfDate(DateTime(2026, 12, 5)), 0);
        expect(
          financeCtrl.normalExpensesFor(DateTime(2026, 12), borrowedCtrl),
          0,
        );

        // 3. New freelance income received afterwards: ₹300
        financeCtrl.addIncome(
          title: 'Freelance',
          amount: 300,
          date: DateTime(2026, 12, 10),
        );
        final dec = DateTime(2026, 12);

        // Prior repayment is NOT deducted from the new ₹300 income
        expect(financeCtrl.incomeFor(dec), 300);
        expect(financeCtrl.expensesFor(dec), 100);
        expect(borrowedCtrl.repaymentsFor(dec), 100);
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 0);
        expect(
          financeCtrl.cashBalanceAsOf(
            DateTime(2026, 12, 10),
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          300,
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          300,
        );

        // 4. New normal expense of ₹50 added afterwards -> available balance becomes ₹250
        financeCtrl.addExpense(
          title: 'Snacks',
          category: 'Food',
          amount: 50,
          date: DateTime(2026, 12, 12),
        );

        expect(financeCtrl.expensesFor(dec), 150);
        expect(financeCtrl.normalExpensesFor(dec, borrowedCtrl), 50);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          250,
        );

        // Verify mid-month date cutoff still sees ₹300 on Dec 10 before Dec 12 expense
        expect(
          financeCtrl.netAvailableBalanceAsOf(
            DateTime(2026, 12, 10),
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          300,
        );

        // 5. Out-of-order backdated entry: adding a Dec 2 normal expense (₹20) still replays chronologically
        financeCtrl.addExpense(
          title: 'Bus',
          category: 'Travel',
          amount: 20,
          date: DateTime(2026, 12, 2),
        );
        expect(
          financeCtrl.netAvailableBalanceAsOf(
            DateTime(2026, 12, 10),
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          280,
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          230,
        );

        await db.close();
      },
    );

    test(
      'borrowing 200 on 23/12, spending 200 on Rent on 23/12, and receiving 500 income on 26/12 yields 500 cash balance and 200 pending debt with carry-forward',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_200_rent_500_inc_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        var db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        var financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        var borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        var receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        final dec = DateTime(2026, 12);
        final jan = DateTime(2027, 1);

        // 1. On 23/12/2026, user borrows ₹200 -> Balance 200, Income 0, Debt 200
        borrowedCtrl.addBorrowed(
          personName: 'Lender',
          amount: 200,
          borrowedDate: DateTime(2026, 12, 23),
        );
        final loanId = borrowedCtrl.entries.first.id;
        expect(
          financeCtrl.netAvailableBalanceAsOf(
            DateTime(2026, 12, 23),
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          200,
        );
        expect(financeCtrl.incomeFor(dec), 0);
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 200);

        // 2. On 23/12/2026, user spends ₹200 on Rent -> Balance 0, Income 0, Debt 200
        financeCtrl.addExpense(
          title: 'Rent',
          category: 'Rent',
          amount: 200,
          date: DateTime(2026, 12, 23),
        );

        // Spending borrowed money does NOT reduce pending loan
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 200);
        expect(
          financeCtrl.cashBalanceAsOf(
            DateTime(2026, 12, 23),
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          0,
        );
        expect(
          financeCtrl.netAvailableBalanceAsOf(
            DateTime(2026, 12, 23),
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          0,
        );

        // 3. On 26/12/2026, user receives ₹500 as Income -> Balance 500, Income 500, Debt 200
        financeCtrl.addIncome(
          title: 'Income',
          amount: 500,
          date: DateTime(2026, 12, 26),
        );

        // 4. User has NOT repaid the ₹200 loan
        expect(borrowedCtrl.borrowedFor(dec), 200);
        expect(financeCtrl.incomeFor(dec), 500);
        expect(financeCtrl.expensesFor(dec), 200);
        expect(financeCtrl.normalExpensesFor(dec, borrowedCtrl), 200);
        expect(borrowedCtrl.repaymentsFor(dec), 0);
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 200);
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );

        // Carry-forward into January 2027 preserves ₹500 cash & ₹200 pending debt
        expect(
          financeCtrl.cashBalanceWithTracking(
            jan,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );
        expect(borrowedCtrl.pendingBorrowedAsOf(jan), 200);

        // Repaying ₹200 in Jan 2027 reduces cash to ₹300 and debt to ₹0 without double counting
        final repErr = await borrowedCtrl.recordRepayment(
          borrowId: loanId,
          amount: 200,
          date: DateTime(2027, 1, 5),
          financeController: financeCtrl,
        );
        expect(repErr, isNull);
        expect(borrowedCtrl.pendingBorrowedAsOf(jan), 0);
        expect(
          financeCtrl.cashBalanceWithTracking(
            jan,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          300,
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            jan,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          300,
        );
        // December remains unaffected by January repayment
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 200);

        // Verify SQLite persistence across restart
        await db.close();
        Get.reset();
        Get.testMode = true;

        db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend2 = LocalAuthBackend(db: db);
        financeCtrl = Get.put(
          FinanceController(backend: backend2, storage: storage, db: db),
        );
        borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 200);
        expect(
          financeCtrl.cashBalanceWithTracking(
            jan,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          300,
        );
        expect(borrowedCtrl.pendingBorrowedAsOf(jan), 0);

        await db.close();
      },
    );

    test(
      'chronological running balance with 05/12 lent 300, 23/12 borrowed 200, 28/12 borrowed 50, income 500, food 150, loan repayment 100, partial lent repayment, and carry-forward',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_lent_chronological_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        var db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        var walletCtrl = Get.put(
          WalletController(backend: backend, storage: storage, db: db),
        );
        var financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        var borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        var receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        // Opening balance of ₹300 before the earliest transaction (05/12)
        await walletCtrl.addWallet(
          name: 'Cash',
          type: WalletType.cash,
          openingBalance: 300,
          isPrimary: true,
        );

        final dec = DateTime(2026, 12);
        final jan = DateTime(2027, 1);

        // 05/12/2026: Lent ₹300 -> 300 - 300 = 0, Receivable 300
        receiveCtrl.addLent(
          personName: 'Arjun',
          amount: 300,
          givenDate: DateTime(2026, 12, 5),
        );
        final lentId = receiveCtrl.entries.first.id;
        expect(
          financeCtrl.cashBalanceAsOf(
            DateTime(2026, 12, 5),
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          0,
        );

        // 23/12/2026: Borrowed ₹200 -> 0 + 200 = 200, Debt 200
        borrowedCtrl.addBorrowed(
          personName: 'Lender A',
          amount: 200,
          borrowedDate: DateTime(2026, 12, 23),
        );
        final loanAId = borrowedCtrl.entries.first.id;
        expect(
          financeCtrl.cashBalanceAsOf(
            DateTime(2026, 12, 23),
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          200,
        );

        // 28/12/2026: Borrowed ₹50, Received ₹500 income, Spent ₹150 Food, Repaid ₹100 loan
        borrowedCtrl.addBorrowed(
          personName: 'Lender B',
          amount: 50,
          borrowedDate: DateTime(2026, 12, 28),
        );
        financeCtrl.addIncome(
          title: 'Freelance',
          amount: 500,
          date: DateTime(2026, 12, 28),
        );
        financeCtrl.addExpense(
          title: 'Food',
          category: 'Food',
          amount: 150,
          date: DateTime(2026, 12, 28),
        );
        final repErr = await borrowedCtrl.recordRepayment(
          borrowId: loanAId,
          amount: 100,
          date: DateTime(2026, 12, 28),
          walletId: walletCtrl.primaryWallet!.id,
          walletController: walletCtrl,
          financeController: financeCtrl,
        );
        expect(repErr, isNull);

        // Verify December summary rules:
        // Opening 300 - 300 lent + 200 borrowed + 50 borrowed + 500 income - 150 food - 100 repaid = 500
        expect(financeCtrl.incomeFor(dec), 500);
        expect(financeCtrl.receivedIncomeFor(dec, receiveCtrl), 500);
        expect(financeCtrl.normalExpensesFor(dec, borrowedCtrl), 150);
        expect(financeCtrl.expensesFor(dec), 250);
        expect(borrowedCtrl.borrowedFor(dec), 250);
        expect(borrowedCtrl.repaymentsFor(dec), 100);
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 150);
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 300);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );

        // Without opening balance (explicit 0.0), chronological replay applies each movement once:
        // 0 - 300 + 200 + 50 + 500 - 150 - 100 = 200 (never double-deducting the 100 repayment)
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            openingBalance: 0.0,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          200,
        );

        // Carry-forward into January 2027 + partial lent repayments (₹120 then ₹180)
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            jan,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );

        receiveCtrl.addReceivedPayment(
          receiveId: lentId,
          amount: 120,
          date: DateTime(2027, 1, 2),
        );
        expect(financeCtrl.incomeFor(jan), 0);
        expect(receiveCtrl.pendingToReceiveAsOf(jan), 180);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            jan,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          620,
        );

        receiveCtrl.addReceivedPayment(
          receiveId: lentId,
          amount: 180,
          date: DateTime(2027, 1, 10),
        );
        expect(financeCtrl.incomeFor(jan), 0);
        expect(receiveCtrl.pendingToReceiveAsOf(jan), 0);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            jan,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          800,
        );

        // Verify SQLite reload preserves all calculations across restarts
        await db.close();
        Get.reset();
        Get.testMode = true;

        db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend2 = LocalAuthBackend(db: db);
        walletCtrl = Get.put(
          WalletController(backend: backend2, storage: storage, db: db),
        );
        financeCtrl = Get.put(
          FinanceController(backend: backend2, storage: storage, db: db),
        );
        borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            jan,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          800,
        );

        await db.close();
      },
    );
  });

  group('UI Widget Tests', () {
    testWidgets(
      'HomeScreen displays Tasks, Finance, and Borrowed tabs and switches cleanly',
      (tester) async {
        Get.put(FinanceController(storage: storage));
        Get.put(BorrowedMoneyController(storage: storage));

        await tester.pumpWidget(const GetMaterialApp(home: HomeScreen()));
        await tester.pumpAndSettle();

        expect(find.text('My Tasks'), findsOneWidget);
        expect(find.text('Tasks'), findsOneWidget);
        expect(find.text('Finance'), findsOneWidget);
        expect(find.text('Borrowed'), findsOneWidget);

        await tester.tap(find.text('Finance'));
        await tester.pumpAndSettle();
        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('Remaining Cash Balance'), findsNothing);
        expect(find.textContaining('After pending liabilities'), findsNothing);

        await tester.tap(find.text('Borrowed'));
        await tester.pumpAndSettle();
        expect(find.text('Borrowed '), findsOneWidget);

        // Switch back to Tasks and navigate to TodoScreen via Home FAB without Hero tag conflicts
        await tester.tap(find.text('Tasks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Task'));
        await tester.pumpAndSettle();
        expect(find.text('New Task'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinanceScreen and BorrowedMoneyScreen add borrowed entry and validate repayment',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));

        final now = DateTime.now();
        financeCtrl.addIncome(title: 'Salary', amount: 5000, date: now);
        financeCtrl.addExpense(
          title: 'Groceries',
          category: 'Food',
          amount: 1000,
          date: now,
        );

        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('₹5000.00'), findsWidgets);
        expect(find.text('₹1000.00'), findsWidgets);

        // Navigate to BorrowedMoneyScreen directly
        await tester.pumpWidget(
          const GetMaterialApp(home: BorrowedMoneyScreen()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Borrow Money'));
        await tester.pumpAndSettle();

        // Trigger validation when empty
        await tester.tap(find.text('Save Borrowed Record'));
        await tester.pumpAndSettle();
        expect(find.text("Enter the person's name"), findsOneWidget);

        // Fill valid form
        await tester.enterText(
          find.widgetWithText(TextFormField, "Person's Name *"),
          'Priya',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Borrowed Amount (₹) *'),
          '1500',
        );
        await tester.tap(find.text('Save Borrowed Record'));
        await tester.pumpAndSettle();

        expect(borrowedCtrl.entries.length, 1);
        expect(find.text('Priya'), findsOneWidget);
        expect(find.text('Pending'), findsWidgets);

        // Open repayment sheet
        await tester.tap(find.text('Repay'));
        await tester.pumpAndSettle();

        // Try exceeding pending balance
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Repayment Amount (₹) *'),
          '2000',
        );
        await tester.tap(find.text('Save Repayment'));
        await tester.pumpAndSettle();
        expect(
          find.text('Cannot exceed pending balance (₹1500.00)'),
          findsOneWidget,
        );

        // Pay partial amount
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Repayment Amount (₹) *'),
          '500',
        );
        await tester.tap(find.text('Save Repayment'));
        await tester.pumpAndSettle();

        expect(borrowedCtrl.entries.first.status, BorrowStatus.partiallyPaid);
        expect(borrowedCtrl.entries.first.remainingAmount, 1000.0);
        expect(find.text('Partially Paid'), findsOneWidget);
      },
    );

    testWidgets(
      'repayment sheet deducts selected wallet and updates FinanceScreen totals immediately',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        final walletCtrl = Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        await walletCtrl.addWallet(
          name: 'Everyday Cash',
          type: WalletType.cash,
          openingBalance: 3000,
          isPrimary: true,
        );
        final now = DateTime.now();
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 5000,
          date: now,
          walletId: walletCtrl.primaryWallet!.id,
          walletName: walletCtrl.primaryWallet!.name,
          walletController: walletCtrl,
        );
        borrowedCtrl.addBorrowed(
          personName: 'Karan',
          amount: 1000,
          borrowedDate: now,
        );

        await tester.pumpWidget(
          const GetMaterialApp(home: BorrowedMoneyScreen()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Repay'));
        await tester.pumpAndSettle();

        // Wallet selector defaults to primary wallet
        expect(find.text('Wallet / Account'), findsOneWidget);
        expect(find.textContaining('Everyday Cash'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Repayment Amount (₹) *'),
          '400',
        );
        await tester.tap(find.text('Save Repayment'));
        await tester.pumpAndSettle();

        expect(walletCtrl.primaryWallet?.currentBalance, 7600);
        expect(financeCtrl.expenses.length, 1);
        expect(financeCtrl.expenses.first.title, 'Repayment to Karan');
        expect(financeCtrl.expenses.first.amount, 400);
        expect(borrowedCtrl.entries.first.remainingAmount, 600);

        // Verify FinanceScreen shows updated totals and the repayment expense immediately
        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Repaid this month: ₹400.00'), findsOneWidget);
        expect(find.text('₹5000.00'), findsWidgets);

        await tester.scrollUntilVisible(
          find.text('Total Across Accounts'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('₹7600.00'), findsWidgets);

        await tester.scrollUntilVisible(
          find.text('Repayment to Karan'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Repayment to Karan'), findsOneWidget);
        expect(find.textContaining('₹400.00'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinanceScreen displays 4100 borrowed, 4000 repaid, 100 pending, and deducts 4000 from Remaining Cash Balance with no wallet',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        final walletCtrl = Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        expect(walletCtrl.wallets, isEmpty);

        final now = DateTime.now();
        financeCtrl.addIncome(title: 'Salary', amount: 10000, date: now);
        borrowedCtrl.addBorrowed(
          personName: 'Vikram',
          amount: 4100,
          borrowedDate: now,
        );

        await tester.pumpWidget(
          const GetMaterialApp(home: BorrowedMoneyScreen()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Repay'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Repayment Amount (₹) *'),
          '4000',
        );
        await tester.tap(find.text('Save Repayment'));
        await tester.pumpAndSettle();

        expect(borrowedCtrl.entries.first.remainingAmount, 100);
        expect(financeCtrl.expenses.length, 1);
        expect(financeCtrl.incomeFor(now), 10000);

        // Verify FinanceScreen shows exact balances without Remaining Cash Balance row:
        // Available Balance = ₹10100.00 (10000 + 4100 - 4000)
        // Monthly Income = ₹10000.00, Monthly Expenses = ₹0.00 (normal expenses only)
        // Borrowed Money = ₹4100.00, Pending Repayment = ₹100.00, Repaid this month = ₹4000.00
        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Remaining Cash Balance'), findsNothing);
        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('₹10100.00'), findsOneWidget);
        expect(find.text('₹10000.00'), findsOneWidget);
        expect(find.text('₹0.00'), findsWidgets);
        expect(find.text('₹4100.00'), findsOneWidget);
        expect(find.text('₹100.00'), findsOneWidget);
        expect(find.text('Repaid this month: ₹4000.00'), findsOneWidget);
        expect(
          find.text('Pending debt tracked separately (₹100.00)'),
          findsOneWidget,
        );
        expect(find.textContaining('After pending liabilities'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('Repayment to Vikram'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Repayment to Vikram'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinanceScreen keeps ₹300 freelance income intact after prior ₹100 loan repayment and drops to ₹250 after ₹50 expense',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        final now = DateTime.now();
        final todayStart = DateTime(now.year, now.month, now.day);
        borrowedCtrl.addBorrowed(
          personName: 'Friend',
          amount: 100,
          borrowedDate: todayStart.subtract(const Duration(days: 5)),
        );
        borrowedCtrl.addRepayment(
          borrowId: borrowedCtrl.entries.first.id,
          amount: 100,
          date: todayStart.subtract(const Duration(days: 2)),
          financeController: financeCtrl,
        );
        financeCtrl.addIncome(
          title: 'Freelance',
          amount: 300,
          date: todayStart,
        );

        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('₹300.00'), findsWidgets);
        expect(find.text('₹0.00'), findsWidgets);
        expect(find.text('Repaid this month: ₹100.00'), findsOneWidget);
        expect(
          find.text('Pending debt tracked separately (₹0.00)'),
          findsOneWidget,
        );
        expect(find.textContaining('After pending liabilities'), findsNothing);

        // Add ₹50 normal expense afterwards -> Net Available Balance becomes ₹250.00, Monthly Expenses becomes ₹50.00
        financeCtrl.addExpense(
          title: 'Coffee',
          category: 'Food',
          amount: 50,
          date: todayStart,
        );
        await tester.pumpAndSettle();

        expect(find.text('₹250.00'), findsOneWidget);
        expect(find.text('₹50.00'), findsWidgets);

        await tester.scrollUntilVisible(
          find.text('Repayment to Friend'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Repayment to Friend'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinanceScreen and ReportsScreen display ₹500 Available Balance, ₹500 Income, ₹200 Rent, and ₹200 Pending Debt for 23/12 borrow+rent and 26/12 income',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        financeCtrl.setMonth(DateTime(2026, 12));
        borrowedCtrl.addBorrowed(
          personName: 'Lender',
          amount: 200,
          borrowedDate: DateTime(2026, 12, 23),
        );
        financeCtrl.addExpense(
          title: 'Rent',
          category: 'Rent',
          amount: 200,
          date: DateTime(2026, 12, 23),
        );
        financeCtrl.addIncome(
          title: 'Income',
          amount: 500,
          date: DateTime(2026, 12, 26),
        );

        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('₹500.00'), findsWidgets);
        expect(find.text('₹200.00'), findsWidgets);
        expect(find.text('Repaid this month: ₹0.00'), findsOneWidget);

        await tester.pumpWidget(GetMaterialApp(home: ReportsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Cash Balance'), findsOneWidget);
        expect(find.text('Net Available (After Liabilities)'), findsNothing);
        expect(find.text('₹500.00'), findsWidgets);
        expect(find.text('₹200.00'), findsWidgets);

        await tester.scrollUntilVisible(
          find.text('Overall Borrowed Pending'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Overall Borrowed Pending'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinanceScreen displays exact summary for 05/12 lent 300, 23/12 borrowed 200, 28/12 borrowed 50 + income 500 + food 150 + repaid 100',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));
        final walletCtrl = Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        await walletCtrl.addWallet(
          name: 'Cash',
          type: WalletType.cash,
          openingBalance: 300,
          isPrimary: true,
        );
        financeCtrl.setMonth(DateTime(2026, 12));

        receiveCtrl.addLent(
          personName: 'Arjun',
          amount: 300,
          givenDate: DateTime(2026, 12, 5),
        );
        borrowedCtrl.addBorrowed(
          personName: 'Lender A',
          amount: 200,
          borrowedDate: DateTime(2026, 12, 23),
        );
        final loanAId = borrowedCtrl.entries.first.id;
        borrowedCtrl.addBorrowed(
          personName: 'Lender B',
          amount: 50,
          borrowedDate: DateTime(2026, 12, 28),
        );
        financeCtrl.addIncome(
          title: 'Freelance',
          amount: 500,
          date: DateTime(2026, 12, 28),
        );
        financeCtrl.addExpense(
          title: 'Food',
          category: 'Food',
          amount: 150,
          date: DateTime(2026, 12, 28),
        );
        borrowedCtrl.addRepayment(
          borrowId: loanAId,
          amount: 100,
          date: DateTime(2026, 12, 28),
          financeController: financeCtrl,
        );

        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('₹500.00'), findsWidgets); // Balance & Monthly Income
        expect(
          find.text('₹150.00'),
          findsWidgets,
        ); // Normal Expenses & Pending Debt
        expect(find.text('₹250.00'), findsOneWidget); // Borrowed Money (200+50)
        expect(find.text('Repaid this month: ₹100.00'), findsOneWidget);
        expect(find.text('₹300.00'), findsWidgets); // Outstanding to Receive
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Borrowed Money Person Grouping', () {
    test(
      'groups multiple loans from the same person while keeping different people with equal amounts separate and preserving SQLite records',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_grouping_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        final walletCtrl = Get.put(
          WalletController(backend: backend, storage: storage, db: db),
        );
        final financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        final borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
        ]);

        final dec = DateTime(2026, 12);
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 1000,
          date: DateTime(2026, 12, 1),
        );

        // Two separate borrowings from Rahul (with whitespace/casing variation)
        borrowedCtrl.addBorrowed(
          personName: 'Rahul',
          amount: 500,
          borrowedDate: DateTime(2026, 12, 5),
          description: 'Cab fare',
        );
        borrowedCtrl.addBorrowed(
          personName: ' rahul ',
          amount: 300,
          borrowedDate: DateTime(2026, 12, 20),
          description: 'Dinner',
        );
        // Different person with the exact same ₹500 amount as Rahul's first loan
        borrowedCtrl.addBorrowed(
          personName: 'Rohan',
          amount: 500,
          borrowedDate: DateTime(2026, 12, 10),
          description: 'Movie tickets',
        );

        await db.flush();

        // Underlying SQLite rows remain separate with distinct IDs
        final dbEntries = await db.fetchBorrowedEntries();
        expect(dbEntries.length, 3);
        expect(dbEntries.map((e) => e.id).toSet().length, 3);

        // Grouping produces 2 distinct person groups: Rahul (800) and Rohan (500)
        final groups = borrowedCtrl.groupedEntriesForMonthView(dec);
        expect(groups.length, 2);

        final rahulGroup = groups.firstWhere((g) => g.groupKey == 'rahul');
        final rohanGroup = groups.firstWhere((g) => g.groupKey == 'rohan');
        expect(rahulGroup.borrowingCount, 2);
        expect(rahulGroup.totalBorrowed, 800);
        expect(rahulGroup.totalRepaid, 0);
        expect(rahulGroup.remainingDebt, 800);

        expect(rohanGroup.borrowingCount, 1);
        expect(rohanGroup.totalBorrowed, 500);
        expect(rohanGroup.remainingDebt, 500);

        // Available balance = 1000 (income) + 800 (Rahul) + 500 (Rohan) = 2300
        // Earned income remains 1000
        expect(financeCtrl.incomeFor(dec), 1000);
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          2300,
        );

        // Partial group repayment of ₹600 against Rahul (500 to loan 1, 100 to loan 2)
        final repErr = await borrowedCtrl.recordGroupRepayment(
          personKey: 'rahul',
          amount: 600,
          date: DateTime(2026, 12, 25),
          note: 'UPI',
          financeController: financeCtrl,
          walletController: walletCtrl,
        );
        expect(repErr, isNull);

        final updatedRahul = borrowedCtrl.findGroupByKey('rahul')!;
        expect(updatedRahul.totalBorrowed, 800);
        expect(updatedRahul.totalRepaid, 600);
        expect(updatedRahul.remainingDebt, 200);
        expect(updatedRahul.status, BorrowStatus.partiallyPaid);
        // History has 2 borrowings + 2 allocated repayments = 4 items
        expect(updatedRahul.transactionHistory.length, 4);

        // Rohan remains untouched
        expect(borrowedCtrl.findGroupByKey('rohan')!.remainingDebt, 500);

        // Available balance drops once by 600 -> 1700; pending debt = 200 + 500 = 700
        expect(financeCtrl.incomeFor(dec), 1000);
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          1700,
        );
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 700);

        // Full remaining repayment for Rahul (₹200)
        final fullErr = await borrowedCtrl.recordGroupRepayment(
          personKey: 'rahul',
          amount: 200,
          date: DateTime(2026, 12, 28),
          note: 'Settled',
          financeController: financeCtrl,
          walletController: walletCtrl,
        );
        expect(fullErr, isNull);

        final settledRahul = borrowedCtrl.findGroupByKey('rahul')!;
        expect(settledRahul.totalRepaid, 800);
        expect(settledRahul.remainingDebt, 0);
        expect(settledRahul.status, BorrowStatus.fullyPaid);
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 500);
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          1500,
        );

        // SQLite still preserves all 3 individual borrowed rows
        final persistedEntries = await db.fetchBorrowedEntries();
        expect(persistedEntries.length, 3);

        await db.close();
      },
    );

    testWidgets(
      'BorrowedMoneyScreen renders one grouped card per person with totals, history, immediate repayment updates, and detail screen',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));

        final now = DateTime.now();
        final dec = DateTime(now.year, now.month);
        financeCtrl.setMonth(dec);

        borrowedCtrl.addBorrowed(
          personName: 'Rahul',
          amount: 500,
          borrowedDate: DateTime(dec.year, dec.month, 2),
          description: 'Bus ticket',
        );
        borrowedCtrl.addBorrowed(
          personName: 'Rahul',
          amount: 300,
          borrowedDate: DateTime(dec.year, dec.month, 15),
          description: 'Coffee',
        );
        borrowedCtrl.addBorrowed(
          personName: 'Rohan',
          amount: 500,
          borrowedDate: DateTime(dec.year, dec.month, 10),
        );

        await tester.pumpWidget(
          const GetMaterialApp(home: BorrowedMoneyScreen()),
        );
        await tester.pumpAndSettle();

        // One card for Rahul and one separate card for Rohan
        expect(find.text('Rahul'), findsOneWidget);
        expect(
          find.text('Lenders for ${formatMonthName(dec)} (2)'),
          findsOneWidget,
        );
        expect(
          find.text(
            '2 borrowings • Latest ${formatShortDate(DateTime(dec.year, dec.month, 15))}',
          ),
          findsOneWidget,
        );

        // Group totals displayed on Rahul's card
        expect(find.text('Total Borrowed'), findsWidgets);
        expect(find.text('Total Repaid'), findsWidgets);
        expect(find.text('Remaining Debt'), findsWidgets);
        expect(find.text('₹800.00'), findsWidgets);

        // Individual borrowing dates and amounts visible in transaction history inside group
        expect(find.text('Transaction History (2)'), findsOneWidget);
        expect(
          find.text(
            'Borrowed • ${formatShortDate(DateTime(dec.year, dec.month, 2))}',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Borrowed • ${formatShortDate(DateTime(dec.year, dec.month, 15))}',
          ),
          findsOneWidget,
        );
        expect(find.text('+₹500.00'), findsWidgets);
        expect(find.text('+₹300.00'), findsOneWidget);

        // Scroll to verify Rohan has a separate card (not merged despite ₹500 amount)
        await tester.scrollUntilVisible(
          find.text('Rohan'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Rohan'), findsOneWidget);

        // Scroll back up to Rahul's card and tap Repay
        await tester.scrollUntilVisible(
          find.text('Rahul'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Repay').first);
        await tester.tap(find.text('Repay').first);
        await tester.pumpAndSettle();
        expect(
          find.text('Remaining Debt: ₹800.00 (2 unpaid loans)'),
          findsOneWidget,
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Repayment Amount (₹) *'),
          '600',
        );
        await tester.tap(find.text('Save Repayment'));
        await tester.pumpAndSettle();

        // Group totals and transaction history update immediately
        expect(find.text('Partially Paid'), findsOneWidget);
        expect(find.text('₹600.00'), findsWidgets);
        expect(find.text('₹200.00'), findsWidgets);
        expect(find.text('Transaction History (4)'), findsOneWidget);

        // Tap Rahul's card to open BorrowedPersonDetailScreen
        await tester.drag(find.byType(ListView), const Offset(0, 400));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rahul'));
        await tester.pumpAndSettle();
        expect(find.byType(BorrowedPersonDetailScreen), findsOneWidget);
        expect(find.text('Borrowing Records (2)'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Transaction History (4)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Transaction History (4)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Regression Tests for Audit Fixes', () {
    testWidgets(
      'keeps loan repayments separate from normal expenses across FinanceScreen, ReportsScreen, BudgetPlannerScreen, and Month History with accurate labels',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));
        final budgetCtrl = Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        final dec = DateTime(2026, 12);
        financeCtrl.setMonth(dec);

        // Income ₹1,000, Normal Expense (Food) ₹200, Borrowed ₹500, Loan Repayment ₹300
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 1000,
          date: DateTime(2026, 12, 1),
        );
        financeCtrl.addExpense(
          title: 'Groceries',
          category: 'Food',
          amount: 200,
          date: DateTime(2026, 12, 2),
        );
        borrowedCtrl.addBorrowed(
          personName: 'Amit',
          amount: 500,
          borrowedDate: DateTime(2026, 12, 3),
        );
        await borrowedCtrl.recordRepayment(
          borrowId: borrowedCtrl.entries.first.id,
          amount: 300,
          date: DateTime(2026, 12, 10),
          financeController: financeCtrl,
        );
        await budgetCtrl.saveBudget(
          month: dec,
          monthlyIncomeTarget: 1000,
          monthlyBudgetLimit: 500,
        );

        // Controller-level consistency
        expect(financeCtrl.normalExpensesFor(dec, borrowedCtrl), 200);
        expect(budgetCtrl.actualSpentFor(dec, financeCtrl, borrowedCtrl), 200);
        expect(
          budgetCtrl.remainingBudgetFor(dec, financeCtrl, borrowedCtrl),
          300,
        );

        // 1. FinanceScreen: Available Balance = 1000 - 200 + 500 - 300 = 1000, Normal Expenses = 200
        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('Net Available Balance'), findsNothing);
        expect(find.textContaining('After pending liabilities'), findsNothing);
        expect(
          find.text('Pending debt tracked separately (₹200.00)'),
          findsOneWidget,
        );
        expect(find.text('₹1000.00'), findsWidgets);
        expect(find.text('₹200.00'), findsWidgets);
        expect(find.text('Repaid this month: ₹300.00'), findsOneWidget);

        // Open Month History sheet from FinanceScreen header
        await tester.tap(find.text('December 2026'));
        await tester.pumpAndSettle();
        expect(find.text('Monthly History'), findsOneWidget);
        expect(
          find.textContaining(
            'Exp: ₹200.00 • Borrowed: ₹500.00 • Repaid: ₹300.00',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('December 2026').last);
        await tester.pumpAndSettle();

        // 2. ReportsScreen: excludes Loan Repayment from Normal Expenses, Net Surplus, Savings Rate, Category Breakdown, and Trend
        await tester.pumpWidget(GetMaterialApp(home: ReportsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Normal Expenses'), findsOneWidget);
        expect(find.text('Loan Repayments'), findsOneWidget);
        expect(find.text('Monthly Net Surplus'), findsOneWidget);
        expect(
          find.text('₹800.00'),
          findsWidgets,
        ); // 1000 - 200 surplus & trend
        expect(find.text('80.0%'), findsOneWidget); // (1000 - 200) / 1000
        expect(find.text('Cash Balance'), findsOneWidget);
        expect(find.text('Pending Debt (Tracked Separately)'), findsOneWidget);
        expect(find.textContaining('After Liabilities'), findsNothing);
        expect(find.text('Food'), findsOneWidget);
        expect(find.text('Loan Repayment'), findsNothing);
        expect(find.text('+₹1000.00 / -₹200.00'), findsOneWidget);

        // 3. BudgetPlannerScreen: excludes Loan Repayment from Actual Spent and Category Spending
        await tester.pumpWidget(GetMaterialApp(home: BudgetPlannerScreen()));
        await tester.pumpAndSettle();

        expect(find.text('40% used'), findsOneWidget); // 200 / 500
        expect(find.text('₹200.00'), findsWidgets); // Actual Spent
        expect(find.text('₹300.00'), findsOneWidget); // Remaining (500 - 200)
        expect(find.text('Food'), findsOneWidget);
        expect(find.text('Loan Repayment'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'deleteBorrowed atomically removes linked repayments and Loan Repayment expenses, refunds wallets, and preserves unrelated history in SQLite',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'borrowed_delete_atomic_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        var db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        var walletCtrl = Get.put(
          WalletController(backend: backend, storage: storage, db: db),
        );
        var financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        var borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        var receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        await walletCtrl.addWallet(
          name: 'Cash',
          type: WalletType.cash,
          openingBalance: 1000,
          isPrimary: true,
        );
        await walletCtrl.addWallet(
          name: 'Bank',
          type: WalletType.bank,
          openingBalance: 2000,
        );
        final cashId = walletCtrl.wallets
            .firstWhere((w) => w.name == 'Cash')
            .id;
        final bankId = walletCtrl.wallets
            .firstWhere((w) => w.name == 'Bank')
            .id;

        final dec = DateTime(2026, 12);
        // Unrelated transactions
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 500,
          date: DateTime(2026, 12, 1),
          walletId: bankId,
          walletController: walletCtrl,
        );
        financeCtrl.addExpense(
          title: 'Lunch',
          category: 'Food',
          amount: 150,
          date: DateTime(2026, 12, 2),
          walletId: cashId,
          walletController: walletCtrl,
        );

        // Two borrowed loans: Loan A (to delete) and Loan B (unrelated, preserve)
        borrowedCtrl.addBorrowed(
          personName: 'Rahul',
          amount: 600,
          borrowedDate: DateTime(2026, 12, 3),
        );
        borrowedCtrl.addBorrowed(
          personName: 'Kiran',
          amount: 400,
          borrowedDate: DateTime(2026, 12, 4),
        );
        final loanAId = borrowedCtrl.entries
            .firstWhere((e) => e.personName == 'Rahul')
            .id;
        final loanBId = borrowedCtrl.entries
            .firstWhere((e) => e.personName == 'Kiran')
            .id;

        // Repay Loan A across two wallets (200 Cash + 100 Bank) and Loan B (100 Cash)
        expect(
          await borrowedCtrl.recordRepayment(
            borrowId: loanAId,
            amount: 200,
            date: DateTime(2026, 12, 5),
            walletId: cashId,
            walletController: walletCtrl,
            financeController: financeCtrl,
          ),
          isNull,
        );
        expect(
          await borrowedCtrl.recordRepayment(
            borrowId: loanAId,
            amount: 100,
            date: DateTime(2026, 12, 6),
            walletId: bankId,
            walletController: walletCtrl,
            financeController: financeCtrl,
          ),
          isNull,
        );
        expect(
          await borrowedCtrl.recordRepayment(
            borrowId: loanBId,
            amount: 100,
            date: DateTime(2026, 12, 7),
            walletId: cashId,
            walletController: walletCtrl,
            financeController: financeCtrl,
          ),
          isNull,
        );

        // Pre-delete wallets: Cash = 1000 - 150 - 200 - 100 = 550; Bank = 2000 + 500 - 100 = 2400
        expect(walletCtrl.findById(cashId)?.currentBalance, 550);
        expect(walletCtrl.findById(bankId)?.currentBalance, 2400);
        expect(financeCtrl.expenses.length, 4); // Lunch + 3 Loan Repayments

        // Delete Loan A
        borrowedCtrl.deleteBorrowed(loanAId);
        await db.flush();

        // Loan A & its 2 Loan Repayment expenses are gone; wallets refunded (+200 Cash, +100 Bank)
        expect(borrowedCtrl.findById(loanAId), isNull);
        expect(borrowedCtrl.findById(loanBId), isNotNull);
        expect(borrowedCtrl.findById(loanBId)?.remainingAmount, 300);
        expect(walletCtrl.findById(cashId)?.currentBalance, 750);
        expect(walletCtrl.findById(bankId)?.currentBalance, 2500);
        expect(financeCtrl.incomes.length, 1);
        expect(financeCtrl.expenses.length, 2); // Lunch + Loan B repayment only
        expect(
          financeCtrl.expenses.any((e) => e.title == 'Repayment to Rahul'),
          isFalse,
        );
        expect(
          financeCtrl.expenses.any((e) => e.title == 'Repayment to Kiran'),
          isTrue,
        );

        // Running cash balance = 3000 (opening) + 500 (salary) - 150 (lunch) + 400 (loan B) - 100 (loan B repaid) = 3650
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          3650,
        );

        // Verify SQLite persistence after full controller reload
        await db.close();
        Get.reset();
        Get.testMode = true;

        db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend2 = LocalAuthBackend(db: db);
        walletCtrl = Get.put(
          WalletController(backend: backend2, storage: storage, db: db),
        );
        financeCtrl = Get.put(
          FinanceController(backend: backend2, storage: storage, db: db),
        );
        borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          walletCtrl.ready,
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        expect(borrowedCtrl.entries.length, 1);
        expect(borrowedCtrl.entries.first.personName, 'Kiran');
        expect(financeCtrl.expenses.length, 2);
        expect(walletCtrl.findById(cashId)?.currentBalance, 750);
        expect(walletCtrl.findById(bankId)?.currentBalance, 2500);
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            walletController: walletCtrl,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          3650,
        );

        await db.close();
      },
    );

    testWidgets(
      'ReportsScreen respects selected month, carries forward historical cash balance without double counting, and displays Pending Debt and Money to Receive accurately',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        final nov = DateTime(2026, 11);
        final dec = DateTime(2026, 12);

        // Nov 2026: Income 1000, Rent 300, Borrowed 200, Lent 400 -> Cash Balance = 500
        financeCtrl.addIncome(
          title: 'Nov Salary',
          amount: 1000,
          date: DateTime(2026, 11, 5),
        );
        financeCtrl.addExpense(
          title: 'Nov Rent',
          category: 'Rent',
          amount: 300,
          date: DateTime(2026, 11, 10),
        );
        borrowedCtrl.addBorrowed(
          personName: 'Nov Lender',
          amount: 200,
          borrowedDate: DateTime(2026, 11, 15),
        );
        final novLoanId = borrowedCtrl.entries.first.id;
        receiveCtrl.addLent(
          personName: 'Nov Friend',
          amount: 400,
          givenDate: DateTime(2026, 11, 20),
        );
        final novLentId = receiveCtrl.entries.first.id;

        // Dec 2026: Income 600, Food 100, Loan Repayment 150, Lent Repayment Received 250
        // Dec Cash Balance = 500 (carry-forward) + 600 - 100 - 150 + 250 = 1100
        financeCtrl.addIncome(
          title: 'Dec Freelance',
          amount: 600,
          date: DateTime(2026, 12, 2),
        );
        financeCtrl.addExpense(
          title: 'Dec Food',
          category: 'Food',
          amount: 100,
          date: DateTime(2026, 12, 4),
        );
        await borrowedCtrl.recordRepayment(
          borrowId: novLoanId,
          amount: 150,
          date: DateTime(2026, 12, 8),
          financeController: financeCtrl,
        );
        receiveCtrl.addReceivedPayment(
          receiveId: novLentId,
          amount: 250,
          date: DateTime(2026, 12, 12),
        );

        financeCtrl.setMonth(dec);
        await tester.pumpWidget(GetMaterialApp(home: ReportsScreen()));
        await tester.pumpAndSettle();

        // December metrics
        expect(find.text('December 2026 Cashflow Summary'), findsOneWidget);
        expect(find.text('₹600.00'), findsWidgets); // Earned Income
        expect(
          find.text('₹250.00'),
          findsOneWidget,
        ); // Lent Repayments Received
        expect(find.text('₹100.00'), findsWidgets); // Normal Expenses
        expect(find.text('₹150.00'), findsOneWidget); // Loan Repayments
        expect(find.text('₹500.00'), findsWidgets); // Monthly Net Surplus
        expect(find.text('83.3%'), findsOneWidget); // 500 / 600
        expect(find.text('₹1100.00'), findsOneWidget); // Cash Balance
        expect(find.text('₹50.00'), findsWidgets); // Pending Debt (200 - 150)
        expect(find.text('Food'), findsOneWidget);
        expect(find.text('Rent'), findsNothing);
        expect(find.text('+₹1000.00 / -₹300.00'), findsOneWidget); // Nov trend
        expect(find.text('+₹600.00 / -₹100.00'), findsOneWidget); // Dec trend

        await tester.scrollUntilVisible(
          find.text('Overall To Receive Pending'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('₹150.00'), findsWidgets); // 400 - 250 to receive

        // Switch back to November 2026 via Previous month button and scroll back to top
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('November 2026 Cashflow Summary'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );

        expect(find.text('November 2026 Cashflow Summary'), findsOneWidget);
        expect(find.text('₹1000.00'), findsWidgets); // Nov Earned Income
        expect(find.text('₹300.00'), findsWidgets); // Nov Normal Expenses
        expect(find.text('₹700.00'), findsWidgets); // Nov Net Surplus
        expect(find.text('70.0%'), findsOneWidget); // 700 / 1000
        expect(find.text('₹500.00'), findsWidgets); // Nov Cash Balance
        expect(find.text('₹200.00'), findsWidgets); // Nov Pending Debt
        expect(find.text('Rent'), findsOneWidget);
        expect(find.text('Food'), findsNothing);
        expect(financeCtrl.selectedMonth.value, nov);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'persists borrowed and lent edits and cascading deleteLent across SQLite reload without orphan repayments or duplicates',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'sqlite_edit_delete_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        var db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend = LocalAuthBackend(db: db);

        var financeCtrl = Get.put(
          FinanceController(backend: backend, storage: storage, db: db),
        );
        var borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        var receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        final dec = DateTime(2026, 12);
        borrowedCtrl.addBorrowed(
          personName: 'Sita',
          amount: 500,
          borrowedDate: DateTime(2026, 12, 2),
        );
        final borrowId = borrowedCtrl.entries.first.id;
        expect(
          borrowedCtrl.updateBorrowed(
            id: borrowId,
            personName: 'Sita',
            amount: 650,
            borrowedDate: DateTime(2026, 12, 2),
            description: 'Updated loan',
          ),
          isNull,
        );

        receiveCtrl.addLent(
          personName: 'Aman',
          amount: 400,
          givenDate: DateTime(2026, 12, 3),
        );
        receiveCtrl.addLent(
          personName: 'Neha',
          amount: 300,
          givenDate: DateTime(2026, 12, 4),
        );
        final amanId = receiveCtrl.entries
            .firstWhere((e) => e.personName == 'Aman')
            .id;
        final nehaId = receiveCtrl.entries
            .firstWhere((e) => e.personName == 'Neha')
            .id;

        expect(
          receiveCtrl.addReceivedPayment(
            receiveId: amanId,
            amount: 150,
            date: DateTime(2026, 12, 5),
          ),
          isNull,
        );
        expect(
          receiveCtrl.updateLent(
            id: amanId,
            personName: 'Aman',
            amount: 450,
            givenDate: DateTime(2026, 12, 3),
          ),
          isNull,
        );

        // Add partial payment to Neha, then delete Neha's lent record
        expect(
          receiveCtrl.addReceivedPayment(
            receiveId: nehaId,
            amount: 100,
            date: DateTime(2026, 12, 6),
          ),
          isNull,
        );
        receiveCtrl.deleteLent(nehaId);
        await db.flush();

        // Reload from SQLite
        await db.close();
        Get.reset();
        Get.testMode = true;

        db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final backend2 = LocalAuthBackend(db: db);
        financeCtrl = Get.put(
          FinanceController(backend: backend2, storage: storage, db: db),
        );
        borrowedCtrl = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        receiveCtrl = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        await Future.wait([
          financeCtrl.ready,
          borrowedCtrl.ready,
          receiveCtrl.ready,
        ]);

        expect(borrowedCtrl.entries.length, 1);
        expect(borrowedCtrl.entries.first.amount, 650);
        expect(borrowedCtrl.entries.first.description, 'Updated loan');

        expect(receiveCtrl.entries.length, 1);
        expect(receiveCtrl.entries.first.personName, 'Aman');
        expect(receiveCtrl.entries.first.amount, 450);
        expect(receiveCtrl.entries.first.totalReceived, 150);
        expect(receiveCtrl.entries.first.pendingAmount, 300);

        // Verify no orphan repayments remain in money_to_receive_repayments
        final rawDb = await db.database;
        final repRows = await rawDb.query('money_to_receive_repayments');
        expect(repRows.length, 1);
        expect(repRows.first['receive_id'], amanId);

        // Running cash = 650 borrowed - 450 lent + 150 lent repaid = 350
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          350,
        );

        await db.close();
      },
    );
  });
}
