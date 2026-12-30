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
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/main.dart';
import 'package:todo_app/screens/reports_screen.dart';
import 'package:todo_app/services/supabase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_widget_smoke_');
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

  setUp(() {
    Get.testMode = true;
    Get.reset();
  });

  testWidgets(
    'MyApp launches directly to HomeScreen offline without Supabase',
    (WidgetTester tester) async {
      Get.put(TodoController());
      Get.put(FinanceController());
      Get.put(BorrowedMoneyController());
      Get.put(MoneyToReceiveController());
      Get.put(WalletController(), permanent: true);
      Get.put(BudgetController(), permanent: true);
      Get.put(SavingsGoalController(), permanent: true);
      Get.put(RecurringTransactionController(), permanent: true);
      Get.put(ReminderController(), permanent: true);
      Get.put(AuthController(), permanent: true);

      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();

      expect(SupabaseService.instance.isInitialized, isFalse);
      expect(find.text('My Tasks'), findsOneWidget);
      expect(find.text('Tasks'), findsOneWidget);
      expect(find.text('Finance'), findsOneWidget);
      expect(find.text('Borrowed'), findsOneWidget);
      expect(find.text('Receive'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Reports'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Profile'),
        ),
        findsNothing,
      );
      expect(find.text('Create Account'), findsNothing);
      expect(find.text('Login'), findsNothing);

      // Switch to Reports tab and verify ReportsScreen opens
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Reports'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ReportsScreen),
          matching: find.text('Reports'),
        ),
        findsOneWidget,
      );

      // Switch back to Tasks tab
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Tasks'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My Tasks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
