import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/screens/borrowed_money_screen.dart';
import 'package:todo_app/screens/finance_screen.dart';
import 'package:todo_app/screens/home_screen.dart';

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
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() {
    Get.testMode = true;
    Get.reset();
  });

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'test_container_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  group('BorrowedMoneyController & Financial Calculations', () {
    test(
      'records borrowed entry, partial and full repayments, and prevents over-repayment',
      () async {
        final storage = await createTestStorage();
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
        final storage = await createTestStorage();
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

        // Earned income must NOT include borrowed money
        expect(financeCtrl.incomeFor(dec), 10000);
        expect(financeCtrl.expensesFor(dec), 3000);
        expect(borrowedCtrl.borrowedFor(dec), 2000);
        expect(borrowedCtrl.repaymentsFor(dec), 500);

        // Cash Balance = 10000 + 2000 - 3000 - 500 = 8500
        expect(financeCtrl.cashBalanceWithBorrowed(dec, borrowedCtrl), 8500);

        // Pending Borrowed = 2000 - 500 = 1500
        expect(borrowedCtrl.pendingBorrowedAsOf(dec), 1500);

        // Net Available Balance = 8500 - 1500 = 7000
        expect(
          financeCtrl.netAvailableBalanceWithBorrowed(dec, borrowedCtrl),
          7000,
        );
      },
    );

    test(
      'preserves monthly history across month switches and persists across controller restarts',
      () async {
        final storage = await createTestStorage();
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
  });

  group('UI Widget Tests', () {
    testWidgets(
      'HomeScreen displays Tasks, Finance, and Borrowed tabs and switches cleanly',
      (tester) async {
        final storage = await createTestStorage();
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
        expect(find.text('Net Available Balance'), findsOneWidget);
        expect(find.text('Remaining Cash Balance'), findsOneWidget);

        await tester.tap(find.text('Borrowed'));
        await tester.pumpAndSettle();
        expect(find.text('Borrowed Money'), findsOneWidget);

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
        final storage = await createTestStorage();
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
        expect(find.text('Pending'), findsOneWidget);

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
  });
}
