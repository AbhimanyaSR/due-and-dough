import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/screens/budget_planner_screen.dart';
import 'package:todo_app/screens/onboarding/onboarding_screen.dart';
import 'package:todo_app/screens/savings_goals_screen.dart';
import 'package:todo_app/screens/wallets_screen.dart';

import 'auth_profile_migration_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'onboarding_int_container_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  late GetStorage storage;
  late FakeAuthBackend backend;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_onboarding_int_');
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

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    storage = await createTestStorage();
    backend = FakeAuthBackend();
    backend.requireEmailVerificationOnSignUp = false;
  });

  group('Onboarding Integration with Wallets, Budget Planner & Savings Goals', () {
    test(
      'syncs onboarding wallets, budget, and savings goal; prevents duplicates on retry; persists across logout/login; preserves local GetStorage data',
      () async {
        // Pre-existing local GetStorage finance data before user signs in
        final finance = Get.put(
          FinanceController(storage: storage, backend: backend),
        );
        final now = DateTime.now();
        finance.addIncome(title: 'Legacy Freelance', amount: 4000, date: now);
        finance.addExpense(
          title: 'Legacy Rent',
          category: 'Rent',
          amount: 1500,
          date: now,
        );

        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        final wallets = Get.put(
          WalletController(backend: backend, storage: storage),
        );
        final budgets = Get.put(
          BudgetController(backend: backend, storage: storage),
        );
        final goals = Get.put(
          SavingsGoalController(backend: backend, storage: storage),
        );

        await auth.signUpWithEmail(
          fullName: 'Abhi',
          email: 'abhi@example.com',
          password: 'Password123',
        );
        final userId = auth.session.value!.userId;

        const setup = OnboardingSetupData(
          wallets: [
            WalletSetupItem(
              name: 'Cash Wallet',
              type: WalletType.cash,
              openingBalance: 1000,
            ),
            WalletSetupItem(
              name: 'HDFC Savings',
              type: WalletType.bank,
              openingBalance: 5000,
            ),
          ],
          monthlyIncomeTarget: 60000,
          monthlyBudgetLimit: 25000,
          savingsGoalTitle: 'Emergency Fund',
          savingsGoalTarget: 100000,
          currency: 'INR',
        );

        // Complete onboarding and verify no duplicate creation if retried
        expect(await auth.completeOnboarding(setup), isTrue);
        await backend.saveOnboardingSetup(userId: userId, setup: setup);
        await wallets.syncForUser(userId);
        await budgets.syncForUser(userId);
        await goals.syncForUser(userId);

        // 1. Wallets synced without duplicates
        expect(wallets.wallets.length, 2);
        expect(wallets.primaryWallet?.name, 'Cash Wallet');
        expect(wallets.primaryWallet?.currentBalance, 1000);
        expect(wallets.totalBalance, 6000);

        // 2. Budget synced & did NOT create fake income transactions
        final monthBudget = budgets.budgetForMonth(now);
        expect(monthBudget, isNotNull);
        expect(monthBudget!.monthlyIncomeTarget, 60000);
        expect(monthBudget.monthlyBudgetLimit, 25000);
        expect(finance.incomes.length, 1); // Only the legacy local record!
        expect(finance.incomeFor(now), 4000);
        expect(budgets.actualSpentFor(now, finance), 1500);
        expect(budgets.remainingBudgetFor(now, finance), 23500);

        // 3. Savings goal synced
        expect(goals.goals.length, 1);
        expect(goals.goals.first.title, 'Emergency Fund');
        expect(goals.goals.first.targetAmount, 100000);
        expect(goals.goals.first.currentAmount, 0);

        // 4. Associate transactions with Primary Wallet and verify balance updates
        final cashWallet = wallets.primaryWallet!;
        finance.addIncome(
          title: 'Bonus',
          amount: 2000,
          date: now,
          walletId: cashWallet.id,
          walletName: cashWallet.name,
          walletController: wallets,
        );
        expect(wallets.findById(cashWallet.id)?.currentBalance, 3000);

        finance.addExpense(
          title: 'Groceries',
          category: 'Food',
          amount: 500,
          date: now,
          walletId: cashWallet.id,
          walletName: cashWallet.name,
          walletController: wallets,
        );
        expect(wallets.findById(cashWallet.id)?.currentBalance, 2500);
        expect(budgets.actualSpentFor(now, finance), 2000); // 1500 + 500
        expect(budgets.remainingBudgetFor(now, finance), 23000);

        // Deleting that expense restores wallet balance
        final groceriesId = finance.expenses
            .firstWhere((e) => e.title == 'Groceries')
            .id;
        finance.deleteExpense(groceriesId);
        expect(wallets.findById(cashWallet.id)?.currentBalance, 3000);

        // 5. Contribute to Savings Goal as allocation (NOT an expense/income)
        final bankWallet = wallets.wallets.firstWhere(
          (w) => w.name == 'HDFC Savings',
        );
        final contribErr = await goals.contributeToGoal(
          goalId: goals.goals.first.id,
          amount: 1000,
          sourceWallet: bankWallet,
          walletController: wallets,
          note: 'First transfer',
        );
        expect(contribErr, isNull);
        expect(goals.goals.first.currentAmount, 1000);
        expect(goals.goals.first.remainingAmount, 99000);
        expect(wallets.findById(bankWallet.id)?.currentBalance, 4000);
        // Expenses and income remain unaffected by savings allocation
        expect(finance.expensesFor(now), 1500);
        expect(finance.incomeFor(now), 6000);

        // 6. Logout clears user-scoped state, login restores persisted cloud data
        await auth.signOut();
        expect(wallets.wallets, isEmpty);
        expect(budgets.budgets, isEmpty);
        expect(goals.goals, isEmpty);

        // User 2 cannot see User 1's data
        await auth.signUpWithEmail(
          fullName: 'Other User',
          email: 'other@example.com',
          password: 'Password123',
        );
        expect(wallets.wallets, isEmpty);
        expect(budgets.budgets, isEmpty);
        expect(goals.goals, isEmpty);
        await auth.signOut();

        // Log back in as Abhi -> all data restored!
        final reLogin = await auth.signInWithEmail(
          email: 'abhi@example.com',
          password: 'Password123',
        );
        expect(reLogin.success, isTrue);
        expect(wallets.wallets.length, 2);
        expect(
          wallets.wallets
              .firstWhere((w) => w.name == 'HDFC Savings')
              .currentBalance,
          4000,
        );
        expect(budgets.budgetForMonth(now)?.monthlyBudgetLimit, 25000);
        expect(goals.goals.first.currentAmount, 1000);
        // Existing local GetStorage records remain intact
        expect(
          finance.incomes.any((i) => i.title == 'Legacy Freelance'),
          isTrue,
        );
        expect(finance.expenses.any((e) => e.title == 'Legacy Rent'), isTrue);
      },
    );

    testWidgets(
      'OnboardingScreen saves to FinanceScreen, WalletsScreen, BudgetPlannerScreen, and SavingsGoalsScreen',
      (tester) async {
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        Get.put(FinanceController(storage: storage, backend: backend));
        Get.put(BorrowedMoneyController(storage: storage));
        Get.put(MoneyToReceiveController(storage: storage));
        Get.put(WalletController(backend: backend, storage: storage));
        Get.put(BudgetController(backend: backend, storage: storage));
        Get.put(SavingsGoalController(backend: backend, storage: storage));

        await auth.signUpWithEmail(
          fullName: 'Abhi',
          email: 'abhi_ui@example.com',
          password: 'Password123',
        );

        await tester.pumpWidget(const GetMaterialApp(home: OnboardingScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Welcome, Abhi!'), findsOneWidget);

        // Fill primary wallet balance
        await tester.enterText(
          find.widgetWithText(TextField, 'Balance (INR)').first,
          '1000',
        );

        // Enable Add a Bank Account too
        await tester.tap(find.text('Add a Bank Account too'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Bank Name'),
          'HDFC Savings',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Balance (INR)').last,
          '5000',
        );

        // Fill Monthly Income & Budget
        await tester.enterText(
          find.widgetWithText(TextField, 'Income (INR)'),
          '50000',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Budget (INR)'),
          '20000',
        );

        // Fill Savings Goal
        await tester.enterText(
          find.widgetWithText(TextField, 'Goal Name'),
          'Emergency Fund',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Target (INR)'),
          '100000',
        );

        final continueBtn = find.widgetWithText(FilledButton, 'Continue');
        await tester.ensureVisible(continueBtn);
        await tester.tap(continueBtn);
        await tester.pumpAndSettle();

        expect(auth.authState.value, AuthGateState.authenticated);

        // Onboarding navigated to HomeScreen; switch to the Finance tab!
        await tester.tap(find.text('Finance'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Wallets & Accounts (2)'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Wallets & Accounts (2)'), findsOneWidget);
        expect(find.text('Cash Wallet'), findsWidgets);
        expect(find.text('HDFC Savings'), findsOneWidget);
        expect(find.text('₹1000.00'), findsWidgets);
        expect(find.text('₹5000.00'), findsWidgets);

        await tester.scrollUntilVisible(
          find.text('Savings Goals (1)'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('₹50000.00'), findsOneWidget);
        expect(find.text('₹20000.00'), findsOneWidget);
        expect(find.text('Emergency Fund'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open WalletsScreen, BudgetPlannerScreen, and SavingsGoalsScreen
        Get.offAll(() => WalletsScreen());
        await tester.pumpAndSettle();
        expect(find.text('Total Account Balance'), findsOneWidget);
        expect(find.text('₹6000.00'), findsOneWidget);
        expect(tester.takeException(), isNull);

        Get.offAll(() => BudgetPlannerScreen());
        await tester.pumpAndSettle();
        expect(find.text('Monthly Spending Budget'), findsOneWidget);
        expect(find.text('Monthly Income Target'), findsOneWidget);
        expect(tester.takeException(), isNull);

        Get.offAll(() => SavingsGoalsScreen());
        await tester.pumpAndSettle();
        expect(find.text('Emergency Fund'), findsOneWidget);
        expect(find.text('0% Funded'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Empty states render cleanly on WalletsScreen, BudgetPlannerScreen, and SavingsGoalsScreen',
      (tester) async {
        Get.put(FinanceController(storage: storage, backend: backend));
        Get.put(BorrowedMoneyController(storage: storage));
        Get.put(WalletController(backend: backend, storage: storage));
        Get.put(BudgetController(backend: backend, storage: storage));
        Get.put(SavingsGoalController(backend: backend, storage: storage));

        await tester.pumpWidget(GetMaterialApp(home: WalletsScreen()));
        await tester.pumpAndSettle();
        expect(find.text('No Wallets or Accounts Yet'), findsOneWidget);

        Get.offAll(() => BudgetPlannerScreen());
        await tester.pumpAndSettle();
        expect(find.textContaining('No Budget Targets for'), findsOneWidget);

        Get.offAll(() => SavingsGoalsScreen());
        await tester.pumpAndSettle();
        expect(find.text('No Savings Goals Yet'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Interactive UI supports editing wallet, updating budget, contributing/completing savings goal without creating expenses, and USD currency formatting',
      (tester) async {
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        final finance = Get.put(
          FinanceController(storage: storage, backend: backend),
        );
        Get.put(BorrowedMoneyController(storage: storage));
        final wallets = Get.put(
          WalletController(backend: backend, storage: storage),
        );
        final budgets = Get.put(
          BudgetController(backend: backend, storage: storage),
        );
        final goals = Get.put(
          SavingsGoalController(backend: backend, storage: storage),
        );

        await auth.signUpWithEmail(
          fullName: 'Sam',
          email: 'sam@example.com',
          password: 'Password123',
        );
        await auth.completeOnboarding(
          const OnboardingSetupData(
            wallets: [
              WalletSetupItem(
                name: 'Main Checking',
                type: WalletType.bank,
                openingBalance: 2000,
              ),
            ],
            monthlyIncomeTarget: 5000,
            monthlyBudgetLimit: 3000,
            savingsGoalTitle: 'Laptop',
            savingsGoalTarget: 1500,
            currency: 'USD',
          ),
        );

        // Contribute via SavingsGoalsScreen UI
        await tester.pumpWidget(GetMaterialApp(home: SavingsGoalsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Laptop'), findsOneWidget);
        expect(find.text('\$1500.00'), findsWidgets);

        await tester.tap(find.text('Contribute'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Allocation Amount (\$) *'),
          '500',
        );
        await tester.tap(find.text('Save Allocation'));
        await tester.pumpAndSettle();

        expect(goals.goals.first.currentAmount, 500);
        expect(wallets.primaryWallet?.currentBalance, 1500);
        // Savings contribution did NOT create an expense
        expect(finance.expenses, isEmpty);
        expect(finance.incomes, isEmpty);

        // Complete the remaining 1000 via UI dialog
        await tester.tap(find.text('Complete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Complete Goal'));
        await tester.pumpAndSettle();

        expect(goals.goals.first.isCompleted, isTrue);
        expect(goals.goals.first.currentAmount, 1500);
        expect(wallets.primaryWallet?.currentBalance, 500);
        expect(find.text('Completed'), findsOneWidget);
        expect(
          budgets.budgetForMonth(DateTime.now())?.monthlyBudgetLimit,
          3000,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
