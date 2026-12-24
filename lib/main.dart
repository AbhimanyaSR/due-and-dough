import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/services/reminder_notification_service.dart';
// TEMPORARILY DISABLED – LOCAL ONLY MODE
// import 'package:todo_app/screens/splash_screen.dart';
// import 'package:todo_app/services/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init();

  // TEMPORARILY DISABLED – LOCAL ONLY MODE
  // Running in local-only offline personal mode backed by SQLite.
  // Re-enable `await SupabaseService.instance.initialize();` when restoring cloud sync.
  // await SupabaseService.instance.initialize();
  await LocalDatabase.instance.initialize();
  await LocalDatabase.instance.migrateFromGetStorageIfNeeded();
  await ReminderNotificationService.instance.initialize();

  final todoCtrl = Get.put(TodoController());
  final financeCtrl = Get.put(FinanceController());
  final borrowedCtrl = Get.put(BorrowedMoneyController());
  final receiveCtrl = Get.put(MoneyToReceiveController());
  final walletCtrl = Get.put(WalletController(), permanent: true);
  final budgetCtrl = Get.put(BudgetController(), permanent: true);
  final goalCtrl = Get.put(SavingsGoalController(), permanent: true);
  final recurringCtrl = Get.put(
    RecurringTransactionController(),
    permanent: true,
  );
  final reminderCtrl = Get.put(ReminderController(), permanent: true);
  final authCtrl = Get.put(AuthController(), permanent: true);

  await Future.wait<void>([
    todoCtrl.ready,
    financeCtrl.ready,
    borrowedCtrl.ready,
    receiveCtrl.ready,
    walletCtrl.ready,
    budgetCtrl.ready,
    goalCtrl.ready,
    recurringCtrl.ready,
    reminderCtrl.ready,
  ]);

  await authCtrl.restoreSession();
  await recurringCtrl.processDueTransactions(
    financeController: financeCtrl,
    walletController: walletCtrl,
  );

  runApp(const MyApp());
  unawaited(ReminderNotificationService.instance.requestPermissionsIfNeeded());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const GetMaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Due and Dough',
      // TEMPORARILY DISABLED – LOCAL ONLY MODE
      // Bypass Splash / Login / Register / Google Sign-In and open directly to HomeScreen.
      home: HomeScreen(),
    );
  }
}
