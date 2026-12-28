import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:path/path.dart' as p;
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/screens/finance_screen.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/screens/money_to_receive_detail_screen.dart';
import 'package:todo_app/screens/money_to_receive_screen.dart';
import 'package:todo_app/screens/reports_screen.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/local_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'receive_test_container_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  late GetStorage storage;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_receive_test_');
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

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    storage = await createTestStorage();
  });

  group('MoneyToReceiveController & Financial Rules', () {
    test(
      'records lent money, partial and full repayments, validates inputs, and maintains history',
      () async {
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));

        // Validation checks on addLent
        expect(
          receiveCtrl.addLent(
            personName: '   ',
            amount: 500,
            givenDate: DateTime(2026, 12, 5),
          ),
          isNotNull,
        );
        expect(
          receiveCtrl.addLent(
            personName: 'Aman',
            amount: 0,
            givenDate: DateTime(2026, 12, 5),
          ),
          isNotNull,
        );
        expect(
          receiveCtrl.addLent(
            personName: 'Aman',
            amount: 500,
            givenDate: DateTime(2026, 12, 10),
            expectedReturnDate: DateTime(2026, 12, 5),
          ),
          isNotNull,
        );

        final addErr = receiveCtrl.addLent(
          personName: 'Aman',
          amount: 300.0,
          givenDate: DateTime(2026, 12, 5),
          expectedReturnDate: DateTime(2026, 12, 20),
          notes: 'Cab & dinner',
        );
        expect(addErr, isNull);
        expect(receiveCtrl.entries.length, 1);

        var entry = receiveCtrl.entries.first;
        expect(entry.status, ReceiveStatus.pending);
        expect(entry.totalReceived, 0.0);
        expect(entry.pendingAmount, 300.0);
        expect(entry.isOverdue(DateTime(2026, 12, 22)), isTrue);
        expect(entry.isOverdue(DateTime(2026, 12, 20)), isFalse);

        // Invalid repayments
        expect(
          receiveCtrl.addReceivedPayment(
            receiveId: entry.id,
            amount: -10,
            date: DateTime(2026, 12, 6),
          ),
          isNotNull,
        );
        expect(
          receiveCtrl.addReceivedPayment(
            receiveId: entry.id,
            amount: 350,
            date: DateTime(2026, 12, 6),
          ),
          isNotNull,
        );
        expect(
          receiveCtrl.addReceivedPayment(
            receiveId: entry.id,
            amount: 50,
            date: DateTime(2026, 12, 1), // before givenDate
          ),
          isNotNull,
        );

        // Valid partial repayment
        final partialErr = receiveCtrl.addReceivedPayment(
          receiveId: entry.id,
          amount: 120.50,
          date: DateTime(2026, 12, 10),
          note: 'UPI',
        );
        expect(partialErr, isNull);

        entry = receiveCtrl.entries.first;
        expect(entry.status, ReceiveStatus.partiallyReceived);
        expect(entry.totalReceived, 120.50);
        expect(entry.pendingAmount, 179.50);
        expect(receiveCtrl.totalGivenOverall(), 300.0);
        expect(receiveCtrl.totalReceivedOverall(), 120.50);
        expect(receiveCtrl.totalPendingOverall(), 179.50);

        // Update cannot shrink amount below already received
        expect(
          receiveCtrl.updateLent(
            id: entry.id,
            personName: 'Aman',
            amount: 100.0,
            givenDate: entry.givenDate,
          ),
          isNotNull,
        );

        // Full remaining repayment
        final fullErr = receiveCtrl.addReceivedPayment(
          receiveId: entry.id,
          amount: 179.50,
          date: DateTime(2026, 12, 15),
          note: 'Cash',
        );
        expect(fullErr, isNull);

        entry = receiveCtrl.entries.first;
        expect(entry.status, ReceiveStatus.fullyReceived);
        expect(entry.totalReceived, 300.0);
        expect(entry.pendingAmount, 0.0);
        expect(entry.repayments.length, 2);
        expect(entry.isOverdue(DateTime(2026, 12, 25)), isFalse);

        // Deleting a payment updates status back to Partially Received
        receiveCtrl.deleteReceivedPayment(
          receiveId: entry.id,
          paymentId: entry.repayments.first.id,
        );
        entry = receiveCtrl.entries.first;
        expect(entry.status, ReceiveStatus.partiallyReceived);
        expect(entry.pendingAmount, 179.50);
      },
    );

    test(
      'keeps lent money separate from borrowed money and restores Available Balance without classifying returned principal as income',
      () async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));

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
          personName: 'Lender A',
          amount: 2000,
          borrowedDate: DateTime(2026, 12, 4),
        );

        // Lend 1500 to Neha (no repayment yet)
        receiveCtrl.addLent(
          personName: 'Neha',
          amount: 1500,
          givenDate: DateTime(2026, 12, 5),
        );

        // Separate from Borrowed Money
        expect(borrowedCtrl.entries.length, 1);
        expect(receiveCtrl.entries.length, 1);

        // Money given must NOT be counted as expense or income
        expect(financeCtrl.expensesFor(dec), 3000);
        expect(financeCtrl.incomeFor(dec), 10000);
        expect(financeCtrl.receivedIncomeFor(dec, receiveCtrl), 10000);
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 1500);

        // Cash balance reflects cash out for lending: 10000 + 2000 - 3000 - 1500 = 7500
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          7500,
        );

        // Neha repays 600 on Dec 12 -> adds 600 cash inflow without inflating Income
        receiveCtrl.addReceivedPayment(
          receiveId: receiveCtrl.entries.first.id,
          amount: 600,
          date: DateTime(2026, 12, 12),
        );

        expect(financeCtrl.expensesFor(dec), 3000);
        expect(financeCtrl.incomeFor(dec), 10000);
        expect(financeCtrl.receivedIncomeFor(dec, receiveCtrl), 10000);
        expect(receiveCtrl.receivedFor(dec), 600);
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 900);

        // Cash balance = 10000 + 2000 + 600 - 3000 - 1500 = 8100
        expect(
          financeCtrl.cashBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          8100,
        );
        // Available Balance = 10000 + 2000 + 600 - 3000 - 1500 = 8100
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          8100,
        );
      },
    );

    test(
      'preserves month-wise history and persists separately in GetStorage across restarts',
      () async {
        var financeCtrl = Get.put(FinanceController(storage: storage));
        var borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        var receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));

        receiveCtrl.addLent(
          personName: 'Nov Borrower',
          amount: 2000,
          givenDate: DateTime(2026, 11, 10),
        );
        final novLoanId = receiveCtrl.entries.first.id;

        receiveCtrl.addLent(
          personName: 'Dec Borrower',
          amount: 1000,
          givenDate: DateTime(2026, 12, 4),
        );
        // Repayment received in December for November loan
        receiveCtrl.addReceivedPayment(
          receiveId: novLoanId,
          amount: 750,
          date: DateTime(2026, 12, 8),
        );

        final nov = DateTime(2026, 11);
        final dec = DateTime(2026, 12);

        // November should have 2000 pending, 0 received income
        expect(receiveCtrl.entriesForMonth(nov).length, 1);
        expect(receiveCtrl.pendingToReceiveAsOf(nov), 2000);
        expect(financeCtrl.receivedIncomeFor(nov, receiveCtrl), 0);

        // December counts the 750 repayment as cash received while keeping earned income at 0
        expect(receiveCtrl.entriesForMonth(dec).length, 1);
        expect(receiveCtrl.receivedFor(dec), 750);
        expect(financeCtrl.receivedIncomeFor(dec, receiveCtrl), 0);
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 2250);

        // Verify month-wise structure in separate GetStorage key
        final storedMap = storage.read<Map>(
          MoneyToReceiveController.storageKey,
        );
        expect(storedMap, isNotNull);
        expect(storedMap!.containsKey('2026-11'), isTrue);
        expect(storedMap.containsKey('2026-12'), isTrue);
        expect(storage.read<Map>(BorrowedMoneyController.storageKey), isNull);

        // Simulate restart
        Get.reset();
        Get.testMode = true;
        financeCtrl = Get.put(FinanceController(storage: storage));
        borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));

        expect(receiveCtrl.entries.length, 2);
        final restored = receiveCtrl.findById(novLoanId);
        expect(restored, isNotNull);
        expect(restored!.totalReceived, 750);
        expect(restored.pendingAmount, 1250);
        expect(restored.status, ReceiveStatus.partiallyReceived);
        expect(
          financeCtrl.availableHistoryMonths(borrowedCtrl, receiveCtrl).length,
          greaterThanOrEqualTo(2),
        );
      },
    );

    test(
      'full and partial lent repayments update Available Balance without modifying Income and prevent duplicate repayments in SQLite',
      () async {
        final dbPath = p.join(
          tempDir.path,
          'mtr_repayment_${DateTime.now().microsecondsSinceEpoch}.db',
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

        // 1. Starting Available Balance: ₹1,000
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 1000,
          date: DateTime(2026, 12, 1),
        );
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          1000,
        );

        // 2. Lend ₹300 → Available Balance: ₹700
        receiveCtrl.addLent(
          personName: 'Arjun',
          amount: 300,
          givenDate: DateTime(2026, 12, 2),
        );
        final fullLoanId = receiveCtrl.entries.first.id;
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          700,
        );
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 300);
        expect(financeCtrl.incomeFor(dec), 1000);
        expect(financeCtrl.expensesFor(dec), 0);

        // 3. Receive ₹300 full repayment → Available Balance: ₹1,000, Income unchanged, receivable ₹0
        final fullErr = receiveCtrl.addReceivedPayment(
          receiveId: fullLoanId,
          amount: 300,
          date: DateTime(2026, 12, 4),
          idempotencyKey: 'full_rep_1',
        );
        expect(fullErr, isNull);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          1000,
        );
        expect(financeCtrl.incomeFor(dec), 1000);
        expect(financeCtrl.receivedIncomeFor(dec, receiveCtrl), 1000);
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 0);

        // Duplicate repayment with same idempotencyKey must be rejected
        final dupFullErr = receiveCtrl.addReceivedPayment(
          receiveId: fullLoanId,
          amount: 300,
          date: DateTime(2026, 12, 4),
          idempotencyKey: 'full_rep_1',
        );
        expect(dupFullErr, isNotNull);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          1000,
        );

        // Partial Repayment Example: Lend ₹500 (Balance 1000 -> 500)
        receiveCtrl.addLent(
          personName: 'Meera',
          amount: 500,
          givenDate: DateTime(2026, 12, 6),
        );
        final partialLoanId = receiveCtrl.entries
            .firstWhere((e) => e.personName == 'Meera')
            .id;
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          500,
        );

        // Receive ₹200 → Available Balance: ₹700, receivable: ₹300
        final p1Err = receiveCtrl.addReceivedPayment(
          receiveId: partialLoanId,
          amount: 200,
          date: DateTime(2026, 12, 8),
          idempotencyKey: 'part_1',
        );
        expect(p1Err, isNull);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          700,
        );
        expect(receiveCtrl.findById(partialLoanId)?.pendingAmount, 300);
        expect(financeCtrl.incomeFor(dec), 1000);

        // Duplicate partial repayment blocked
        final dupP1 = receiveCtrl.addReceivedPayment(
          receiveId: partialLoanId,
          amount: 200,
          date: DateTime(2026, 12, 8),
          idempotencyKey: 'part_1',
        );
        expect(dupP1, isNotNull);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          700,
        );

        // Receive remaining ₹300 → Available Balance: ₹1,000, receivable: ₹0
        final p2Err = receiveCtrl.addReceivedPayment(
          receiveId: partialLoanId,
          amount: 300,
          date: DateTime(2026, 12, 10),
          idempotencyKey: 'part_2',
        );
        expect(p2Err, isNull);
        expect(
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          1000,
        );
        expect(receiveCtrl.findById(partialLoanId)?.pendingAmount, 0);
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 0);
        expect(financeCtrl.incomeFor(dec), 1000);

        // Verify SQLite persistence and duplicate guard survive restart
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
          financeCtrl.netAvailableBalanceWithTracking(
            dec,
            borrowedController: borrowedCtrl,
            receiveController: receiveCtrl,
          ),
          1000,
        );
        expect(receiveCtrl.pendingToReceiveAsOf(dec), 0);
        expect(
          receiveCtrl.addReceivedPayment(
            receiveId: partialLoanId,
            amount: 100,
            date: DateTime(2026, 12, 11),
            idempotencyKey: 'part_2',
          ),
          isNotNull,
        );

        await db.close();
      },
    );
  });

  group('Money to Receive UI Tests', () {
    testWidgets(
      'HomeScreen shows Receive tab and FinanceScreen displays Outstanding to Receive',
      (tester) async {
        Get.put(TodoController(storage: storage));
        Get.put(FinanceController(storage: storage));
        Get.put(BorrowedMoneyController(storage: storage));
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));

        receiveCtrl.addLent(
          personName: 'Kiran',
          amount: 1200,
          givenDate: DateTime.now(),
          notes: 'Ticket booking',
        );

        await tester.pumpWidget(const GetMaterialApp(home: HomeScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Receive'), findsOneWidget);

        await tester.tap(find.text('Finance'));
        await tester.pumpAndSettle();

        expect(find.text('Outstanding to Receive'), findsOneWidget);
        expect(find.text('₹1200.00'), findsWidgets);

        await tester.tap(find.text('Receive'));
        await tester.pumpAndSettle();

        expect(find.text('Money to Receive'), findsWidgets);
        expect(find.text('Kiran'), findsWidgets);
        expect(find.text('Pending'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MoneyToReceiveScreen records lent entry, partial payment, and full payment via detail screen',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        Get.put(BorrowedMoneyController(storage: storage));
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));

        await tester.pumpWidget(
          const GetMaterialApp(home: MoneyToReceiveScreen()),
        );
        await tester.pumpAndSettle();

        // Open Lend Money sheet
        await tester.tap(find.text('Lend Money'));
        await tester.pumpAndSettle();

        // Empty validation
        await tester.tap(find.text('Save Lent Record'));
        await tester.pumpAndSettle();
        expect(find.text("Enter the person's name"), findsOneWidget);

        // Fill valid form
        await tester.enterText(
          find.widgetWithText(TextFormField, "Person's Name *"),
          'Sonia',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount Given (₹) *'),
          '1000',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Notes'),
          'Medical emergency',
        );
        await tester.tap(find.text('Save Lent Record'));
        await tester.pumpAndSettle();

        expect(receiveCtrl.entries.length, 1);
        expect(find.text('Sonia'), findsOneWidget);
        expect(find.text('Pending'), findsWidgets);

        // Record partial payment
        await tester.tap(find.text('Receive Payment'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Received Amount (₹) *'),
          '1500',
        );
        await tester.tap(find.text('Save Payment'));
        await tester.pumpAndSettle();
        expect(
          find.text('Cannot exceed pending balance (₹1000.00)'),
          findsOneWidget,
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Received Amount (₹) *'),
          '400',
        );
        await tester.tap(find.text('Save Payment'));
        await tester.pumpAndSettle();

        expect(
          receiveCtrl.entries.first.status,
          ReceiveStatus.partiallyReceived,
        );
        expect(receiveCtrl.entries.first.pendingAmount, 600.0);
        expect(find.text('Partially Received'), findsOneWidget);

        // Open detail screen and complete full payment
        await tester.tap(find.text('Sonia'));
        await tester.pumpAndSettle();

        expect(find.text('Lent Details'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Repayment History (1)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Repayment History (1)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Record Received Payment'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Record Received Payment'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Receive Full'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Payment'));
        await tester.pumpAndSettle();

        expect(receiveCtrl.entries.first.status, ReceiveStatus.fullyReceived);
        expect(find.text('Fully Received'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Repayment History (2)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Repayment History (2)'), findsOneWidget);

        // Verify FinanceScreen shows 0 as earned income, 0 as expense, and lists lent repayment separately
        final now = DateTime.now();
        expect(financeCtrl.expensesFor(now), 0.0);
        expect(financeCtrl.incomeFor(now), 0.0);
        expect(financeCtrl.receivedIncomeFor(now, receiveCtrl), 0.0);
        expect(receiveCtrl.receivedFor(now), 1000.0);

        Get.offAll(() => FinanceScreen());
        await tester.pumpAndSettle();
        expect(find.text('Added to cash balance'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Lent repayments received (2)'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Lent repayments received (2)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinanceScreen and ReportsScreen show ₹1000 income unchanged after lending ₹300 and receiving ₹300 back',
      (tester) async {
        final financeCtrl = Get.put(FinanceController(storage: storage));
        Get.put(BorrowedMoneyController(storage: storage));
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        Get.put(RecurringTransactionController());
        Get.put(ReminderController());

        final now = DateTime.now();
        financeCtrl.addIncome(title: 'Salary', amount: 1000, date: now);
        receiveCtrl.addLent(personName: 'Arjun', amount: 300, givenDate: now);

        await tester.pumpWidget(GetMaterialApp(home: FinanceScreen()));
        await tester.pumpAndSettle();

        // After lending ₹300: Available Balance ₹700, Income ₹1000, Receivable ₹300
        expect(find.text('₹700.00'), findsOneWidget);
        expect(find.text('₹1000.00'), findsOneWidget);
        expect(find.text('₹300.00'), findsWidgets);

        // Receive ₹200 partial + ₹100 remaining
        receiveCtrl.addReceivedPayment(
          receiveId: receiveCtrl.entries.first.id,
          amount: 200,
          date: now,
        );
        await tester.pumpAndSettle();
        expect(find.text('₹900.00'), findsOneWidget);
        expect(find.text('₹100.00'), findsOneWidget);

        receiveCtrl.addReceivedPayment(
          receiveId: receiveCtrl.entries.first.id,
          amount: 100,
          date: now,
        );
        await tester.pumpAndSettle();

        // Available Balance restored to ₹1000, Monthly Income still ₹1000, Receivable ₹0
        expect(find.text('₹1000.00'), findsWidgets);
        expect(find.text('₹300.00'), findsWidgets);
        expect(find.text('Added to cash balance'), findsOneWidget);

        // Verify ReportsScreen consistency
        await tester.pumpWidget(GetMaterialApp(home: ReportsScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Earned Income'), findsOneWidget);
        expect(find.text('Lent Repayments Received'), findsOneWidget);
        expect(find.text('₹1000.00'), findsWidgets);
        expect(find.text('₹300.00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MoneyToReceiveDetailScreen allows navigating directly to detail view',
      (tester) async {
        final receiveCtrl = Get.put(MoneyToReceiveController(storage: storage));
        receiveCtrl.addLent(
          personName: 'Dev',
          amount: 500,
          givenDate: DateTime(2026, 12, 1),
          notes: 'Books',
        );

        await tester.pumpWidget(
          GetMaterialApp(
            home: MoneyToReceiveDetailScreen(
              entryId: receiveCtrl.entries.first.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dev'), findsWidgets);
        expect(find.text('Books'), findsOneWidget);
        expect(find.text('₹500.00'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
