import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:path/path.dart' as p;
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/recurring_transaction_model.dart';
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/screens/profile/profile_screen.dart';
import 'package:todo_app/screens/recurring_transactions_screen.dart';
import 'package:todo_app/screens/reminders_screen.dart';
import 'package:todo_app/screens/reports_screen.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/services/supabase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'sqlite_test_box_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  Future<LocalDatabase> createTestDb(String suffix) async {
    final dbPath = p.join(tempDir.path, 'test_$suffix.db');
    final db = LocalDatabase.custom(databasePath: dbPath);
    await db.initialize();
    return db;
  }

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_sqlite_test_');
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
    } catch (_) {}
  });

  late GetStorage storage;

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    storage = await createTestStorage();
  });

  group('SQLite Persistence, Migration & Local-Only Mode', () {
    test(
      'migrates existing GetStorage records to SQLite strictly once without duplicates',
      () async {
        final now = DateTime(2026, 12, 10);

        await storage.write('myledger_active_currency', 'USD');
        await storage.write('todos', [
          Todo(
            id: 't1',
            text: 'Pay Internet',
            priority: TodoPriority.high,
          ).toJson(),
          {'text': 'Legacy task without id', 'done': true},
        ]);
        await storage.write('finance_incomes', [
          IncomeEntry(
            id: 'inc1',
            title: 'Salary',
            amount: 5000,
            date: now,
          ).toJson(),
        ]);
        await storage.write('finance_expenses', [
          ExpenseEntry(
            id: 'exp1',
            title: 'Groceries',
            category: 'Food',
            amount: 250,
            date: now,
          ).toJson(),
        ]);
        await storage.write(BorrowedMoneyController.storageKey, {
          monthKeyFor(now): [
            BorrowedMoneyEntry(
              id: 'b1',
              personName: 'Arjun',
              amount: 400,
              borrowedDate: now,
              repayments: [
                RepaymentEntry(id: 'r1', amount: 150, date: now, note: 'UPI'),
              ],
            ).toJson(),
          ],
        });
        await storage.write(MoneyToReceiveController.storageKey, {
          monthKeyFor(now): [
            MoneyToReceiveEntry(
              id: 'm1',
              personName: 'Kiran',
              amount: 900,
              givenDate: now,
              repayments: [
                ReceivedPaymentEntry(id: 'rp1', amount: 300, date: now),
              ],
            ).toJson(),
          ],
        });
        await storage.write('wallets_guest', [
          WalletAccount(
            id: 'w1',
            name: 'Main Cash',
            type: WalletType.cash,
            openingBalance: 1000,
            currentBalance: 1200,
            currency: 'USD',
            isPrimary: true,
          ).toJson(),
        ]);
        await storage.write('budgets_guest', [
          MonthlyBudget(
            id: 'bg1',
            monthKey: monthKeyFor(now),
            monthlyIncomeTarget: 6000,
            monthlyBudgetLimit: 2500,
            currency: 'USD',
          ).toJson(),
        ]);
        await storage.write('savings_goals_guest', [
          SavingsGoal(
            id: 'sg1',
            title: 'Laptop',
            targetAmount: 2000,
            currentAmount: 500,
            currency: 'USD',
          ).toJson(),
        ]);
        await storage.write('savings_contributions_guest', [
          SavingsContribution(
            id: 'sc1',
            goalId: 'sg1',
            amount: 500,
            date: now,
            walletId: 'w1',
            walletName: 'Main Cash',
          ).toJson(),
        ]);

        final db = await createTestDb('migration_once');
        final firstRun = await db.migrateFromGetStorageIfNeeded(storage);
        final secondRun = await db.migrateFromGetStorageIfNeeded(storage);

        expect(firstRun, isTrue);
        expect(secondRun, isFalse);

        final tasks = await db.fetchTasks();
        final txs = await db.fetchTransactions();
        final borrowed = await db.fetchBorrowedEntries();
        final receive = await db.fetchMoneyToReceiveEntries();
        final wallets = await db.fetchWallets();
        final budgets = await db.fetchBudgets();
        final goals = await db.fetchSavingsGoals();
        final contribs = await db.fetchSavingsContributions();
        final profile = await db.fetchProfile(LocalDatabase.localUserId);

        expect(tasks.length, 2);
        expect(txs.incomes.length, 1);
        expect(txs.expenses.length, 1);
        expect(borrowed.length, 1);
        expect(borrowed.first.repayments.length, 1);
        expect(receive.length, 1);
        expect(receive.first.repayments.length, 1);
        expect(wallets.length, 1);
        expect(budgets.length, 1);
        expect(goals.length, 1);
        expect(contribs.length, 1);
        expect(profile?.currency, 'USD');

        // Legacy GetStorage data remains intact
        expect((storage.read<List>('todos') ?? []).length, 2);
        await db.close();
      },
    );

    test(
      'persists all finance, task, wallet, budget, goal, borrowed, lent, recurring, reminder, and profile data across restarts',
      () async {
        final dbPath = p.join(tempDir.path, 'test_restart_persist.db');

        // Session 1: Create and mutate records across all controllers
        var db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        await db.migrateFromGetStorageIfNeeded(storage);

        final authBackend = LocalAuthBackend(db: db);
        var auth = Get.put(
          AuthController(backend: authBackend, storage: storage),
        );
        await auth.restoreSession();
        expect(auth.authState.value, AuthGateState.authenticated);
        expect(auth.destinationScreen(), isA<HomeScreen>());
        expect(SupabaseService.instance.isInitialized, isFalse);

        // Update local profile + local avatar
        await auth.updateProfile(
          auth.profile.value!.copyWith(
            fullName: 'Ananya',
            currency: 'USD',
            country: 'United States',
          ),
        );
        await auth.uploadProfilePhoto(
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          fileExtension: 'png',
        );
        expect(auth.profile.value?.avatarPath, isNotNull);
        expect(File(auth.profile.value!.avatarPath!).existsSync(), isTrue);

        var todos = Get.put(TodoController(storage: storage, db: db));
        var wallets = Get.put(
          WalletController(backend: authBackend, storage: storage, db: db),
        );
        var finance = Get.put(
          FinanceController(backend: authBackend, storage: storage, db: db),
        );
        var budgets = Get.put(
          BudgetController(backend: authBackend, storage: storage, db: db),
        );
        var goals = Get.put(
          SavingsGoalController(backend: authBackend, storage: storage, db: db),
        );
        var borrowed = Get.put(
          BorrowedMoneyController(storage: storage, db: db),
        );
        var receive = Get.put(
          MoneyToReceiveController(storage: storage, db: db),
        );
        var recurring = Get.put(RecurringTransactionController(db: db));
        var reminders = Get.put(ReminderController(db: db));

        await Future.wait([
          todos.ready,
          wallets.ready,
          finance.ready,
          budgets.ready,
          goals.ready,
          borrowed.ready,
          receive.ready,
          recurring.ready,
          reminders.ready,
        ]);

        final now = DateTime.now();
        todos.addTodo(text: 'File taxes', priority: TodoPriority.high);
        await wallets.addWallet(
          name: 'Checking',
          type: WalletType.bank,
          openingBalance: 2000,
          isPrimary: true,
        );
        final checking = wallets.primaryWallet!;
        finance.addIncome(
          title: 'Consulting',
          amount: 1500,
          date: now,
          walletId: checking.id,
          walletName: checking.name,
          walletController: wallets,
        );
        finance.addExpense(
          title: 'Rent',
          category: 'Rent',
          amount: 700,
          date: now,
          walletId: checking.id,
          walletName: checking.name,
          walletController: wallets,
        );
        await budgets.saveBudget(
          month: now,
          monthlyIncomeTarget: 3000,
          monthlyBudgetLimit: 1800,
        );
        await goals.addGoal(title: 'Emergency Fund', targetAmount: 5000);
        await goals.contributeToGoal(
          goalId: goals.goals.first.id,
          amount: 300,
          sourceWallet: checking,
          walletController: wallets,
        );
        borrowed.addBorrowed(
          personName: 'Rohan',
          amount: 200,
          borrowedDate: now,
        );
        borrowed.addRepayment(
          borrowId: borrowed.entries.first.id,
          amount: 50,
          date: now,
        );
        receive.addLent(personName: 'Neha', amount: 600, givenDate: now);
        receive.addReceivedPayment(
          receiveId: receive.entries.first.id,
          amount: 250,
          date: now,
        );

        await recurring.addRecurring(
          txType: RecurringTxType.expense,
          title: 'Cloud Storage',
          amount: 15,
          frequency: RecurrenceFrequency.monthly,
          nextRunOn: now.subtract(const Duration(days: 1)),
          category: 'Bills',
          walletId: checking.id,
          walletName: checking.name,
        );
        final processed = await recurring.processDueTransactions(
          financeController: finance,
          walletController: wallets,
          asOf: now,
        );
        expect(processed, 1);

        await reminders.addReminder(
          title: 'Pay Credit Card',
          remindAt: now.add(const Duration(days: 1)),
          relatedType: ReminderRelatedType.budget,
        );

        await db.close();
        Get.reset();
        Get.testMode = true;

        // Session 2: Reopen SQLite database from disk and reload all controllers
        db = LocalDatabase.custom(databasePath: dbPath);
        await db.initialize();
        final authBackend2 = LocalAuthBackend(db: db);
        auth = Get.put(AuthController(backend: authBackend2, storage: storage));
        await auth.restoreSession();

        todos = Get.put(TodoController(storage: storage, db: db));
        wallets = Get.put(
          WalletController(backend: authBackend2, storage: storage, db: db),
        );
        finance = Get.put(
          FinanceController(backend: authBackend2, storage: storage, db: db),
        );
        budgets = Get.put(
          BudgetController(backend: authBackend2, storage: storage, db: db),
        );
        goals = Get.put(
          SavingsGoalController(
            backend: authBackend2,
            storage: storage,
            db: db,
          ),
        );
        borrowed = Get.put(BorrowedMoneyController(storage: storage, db: db));
        receive = Get.put(MoneyToReceiveController(storage: storage, db: db));
        recurring = Get.put(RecurringTransactionController(db: db));
        reminders = Get.put(ReminderController(db: db));

        await Future.wait([
          todos.ready,
          wallets.ready,
          finance.ready,
          budgets.ready,
          goals.ready,
          borrowed.ready,
          receive.ready,
          recurring.ready,
          reminders.ready,
        ]);

        expect(auth.profile.value?.fullName, 'Ananya');
        expect(auth.currentCurrency, 'USD');
        expect(todos.todos.length, 1);
        expect(todos.todos.first.text, 'File taxes');
        // 2000 + 1500 - 700 - 300 (goal) - 15 (recurring) = 2485
        expect(wallets.primaryWallet?.currentBalance, 2485);
        expect(finance.incomes.length, 1);
        expect(
          finance.expenses.length,
          3,
        ); // Rent + recurring Cloud Storage + borrowed repayment
        expect(budgets.budgetForMonth(now)?.monthlyBudgetLimit, 1800);
        expect(goals.goals.first.currentAmount, 300);
        expect(goals.contributions.length, 1);
        expect(borrowed.entries.first.remainingAmount, 150);
        expect(receive.entries.first.pendingAmount, 350);
        expect(recurring.items.first.nextRunOn.isAfter(now), isTrue);
        expect(reminders.reminders.length, 1);
        expect(reminders.reminders.first.title, 'Pay Credit Card');

        await db.close();
      },
    );

    test('monthly recurrence clamps month-end dates safely', () {
      final jan31 = DateTime(2026, 1, 31);
      final feb = RecurrenceFrequency.monthly.nextDateFrom(jan31);
      expect(feb, DateTime(2026, 2, 28));
    });

    test(
      'default AuthController and MigrationController run in local-only mode and disable cloud auth, Google Sign-In, and cloud migration',
      () async {
        final testDb = await createTestDb('local_only_defaults');
        await LocalDatabase.setInstanceForTesting(testDb);
        try {
          final auth = Get.put(AuthController(storage: storage));
          final migration = Get.put(MigrationController(storage: storage));

          expect(auth.isLocalOnlyMode, isTrue);
          expect(auth.isSupabaseConfigured, isFalse);
          expect(SupabaseService.instance.isInitialized, isFalse);

          await auth.restoreSession();
          expect(auth.authState.value, AuthGateState.authenticated);
          expect(auth.destinationScreen(), isA<HomeScreen>());

          final googleRes = await auth.signInWithGoogle();
          expect(googleRes.success, isFalse);
          expect(googleRes.errorMessage, contains('local-only'));

          final signUpRes = await auth.signUpWithEmail(
            fullName: 'Offline User',
            email: 'offline@example.com',
            password: 'Password123',
          );
          expect(signUpRes.success, isFalse);

          final signInRes = await auth.signInWithEmail(
            email: 'offline@example.com',
            password: 'Password123',
          );
          expect(signInRes.success, isFalse);

          expect(await auth.deleteAccount(), isFalse);
          await auth.signOut();
          expect(auth.session.value, isNotNull);

          expect(
            await migration.shouldPromptMigration(LocalDatabase.localUserId),
            isFalse,
          );
          expect(
            await migration.runMigration(LocalDatabase.localUserId),
            isFalse,
          );
        } finally {
          await LocalDatabase.instance.close();
        }
      },
    );
  });

  group('Recurring, Reminders, Reports & Local Profile UI Tests', () {
    testWidgets(
      'RecurringTransactionsScreen, RemindersScreen, ReportsScreen, and ProfileScreen render and interact offline',
      (tester) async {
        Get.put(TodoController(storage: storage));
        final finance = Get.put(FinanceController(storage: storage));
        Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(storage: storage));
        Get.put(BudgetController(storage: storage));
        Get.put(SavingsGoalController(storage: storage));
        final recurring = Get.put(RecurringTransactionController());
        final reminders = Get.put(ReminderController());
        final auth = Get.put(AuthController(storage: storage));
        auth.profile.value = const UserProfile(
          id: LocalDatabase.localUserId,
          userId: LocalDatabase.localUserId,
          fullName: 'Personal Ledger',
          email: 'Offline Personal Mode',
          currency: 'INR',
          onboardingCompleted: true,
        );
        auth.session.value = LocalAuthBackend.defaultLocalSession;

        finance.addIncome(title: 'Salary', amount: 10000, date: DateTime.now());
        finance.addExpense(
          title: 'Dinner',
          category: 'Food',
          amount: 1200,
          date: DateTime.now(),
        );

        // 1. RecurringTransactionsScreen
        await tester.pumpWidget(
          GetMaterialApp(home: RecurringTransactionsScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Recurring Transactions'), findsOneWidget);
        expect(find.text('No Recurring Transactions Yet'), findsOneWidget);

        await tester.tap(find.text('Add Recurring'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Title / Bill Name *'),
          'Gym',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount (₹) *'),
          '999',
        );
        final addRecBtn = find.widgetWithText(FilledButton, 'Add Recurring');
        await tester.ensureVisible(addRecBtn);
        await tester.tap(addRecBtn);
        await tester.pumpAndSettle();
        expect(recurring.items.length, 1);
        expect(find.text('Gym'), findsOneWidget);

        // 2. RemindersScreen
        Get.offAll(() => RemindersScreen());
        await tester.pumpAndSettle();
        expect(find.text('Reminders'), findsOneWidget);
        await tester.tap(find.text('Add Reminder'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Reminder Title *'),
          'Insurance Renewal',
        );
        final saveRemBtn = find.widgetWithText(FilledButton, 'Save Reminder');
        await tester.ensureVisible(saveRemBtn);
        await tester.tap(saveRemBtn);
        await tester.pumpAndSettle();
        expect(reminders.reminders.length, 1);
        expect(find.text('Insurance Renewal'), findsOneWidget);

        // 3. ReportsScreen
        Get.offAll(() => ReportsScreen());
        await tester.pumpAndSettle();
        expect(find.text('Financial Reports'), findsOneWidget);
        expect(find.text('Expense Breakdown by Category'), findsOneWidget);
        expect(find.text('Food'), findsOneWidget);
        expect(find.text('6-Month Cashflow Trend'), findsOneWidget);

        // 4. Local ProfileScreen (hides cloud-only logout/delete/migration)
        Get.offAll(() => const ProfileScreen());
        await tester.pumpAndSettle();
        expect(find.textContaining('Local-Only Personal Mode'), findsOneWidget);
        expect(find.text('Cloud Backup & Migration'), findsNothing);
        expect(find.text('Delete Account'), findsNothing);
        expect(find.text('Log Out'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
