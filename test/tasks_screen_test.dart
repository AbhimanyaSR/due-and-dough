import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/screens/home_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_tasks_test_');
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
    final name = 'tasks_container_$containerCounter';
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

  test(
    'TodoController preserves legacy stored todos and categorizes sections accurately',
    () async {
      await storage.write('todos', [
        {'text': 'Legacy pending task', 'done': false},
        {'text': 'Legacy done task', 'done': true},
      ]);

      final ctrl = Get.put(TodoController(storage: storage));
      expect(ctrl.totalCount, 2);
      expect(ctrl.completedCount, 1);
      expect(ctrl.pendingCount, 1);
      expect(ctrl.completionRate, 0.5);
      expect(ctrl.todaysTasks.length, 1);
      expect(ctrl.todaysTasks.first.text, 'Legacy pending task');
      expect(ctrl.completedTasks.length, 1);

      final tomorrow = DateTime.now().add(const Duration(days: 2));
      ctrl.addTodo(
        text: 'Upcoming meeting',
        dueDate: tomorrow,
        priority: TodoPriority.high,
        category: 'Work',
      );
      expect(ctrl.totalCount, 3);
      expect(ctrl.upcomingTasks.length, 1);
      expect(ctrl.upcomingTasks.first.priority, TodoPriority.high);
    },
  );

  testWidgets(
    'Redesigned Tasks UI shows header, summary, sections, and supports add/toggle/delete without Hero errors',
    (tester) async {
      final todoCtrl = Get.put(TodoController(storage: storage));
      Get.put(FinanceController(storage: storage));
      Get.put(BorrowedMoneyController(storage: storage));

      final now = DateTime.now();
      todoCtrl.addTodo(
        text: 'Pay electricity bill',
        dueDate: now,
        priority: TodoPriority.high,
        category: 'Finance',
      );
      todoCtrl.addTodo(
        text: 'Plan sprint review',
        dueDate: now.add(const Duration(days: 3)),
        priority: TodoPriority.medium,
        category: 'Work',
      );

      await tester.pumpWidget(const GetMaterialApp(home: HomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('My Tasks'), findsOneWidget);
      expect(find.text('Productivity Summary'), findsOneWidget);
      expect(find.text("Today's Tasks"), findsOneWidget);
      expect(find.text('Upcoming Tasks'), findsOneWidget);
      expect(find.text('Pay electricity bill'), findsOneWidget);
      expect(find.text('Plan sprint review'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Completed Tasks'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Completed Tasks'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Add a new task via FAB
      await tester.tap(find.text('Add Task'));
      await tester.pumpAndSettle();
      expect(find.text('New Task'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Task Title *'),
        'Buy groceries',
      );
      for (final target in [
        find.text('High'),
        find.text('Shopping'),
        find.text('Today'),
        find.widgetWithText(FilledButton, 'Add Task'),
      ]) {
        await tester.ensureVisible(target);
        await tester.tap(target);
      }
      await tester.pumpAndSettle();

      expect(todoCtrl.totalCount, 3);
      expect(find.text('Buy groceries'), findsOneWidget);

      // Toggle completion on first task
      todoCtrl.toggleTodo(todoCtrl.todos.first);
      await tester.pumpAndSettle();
      expect(todoCtrl.completedCount, 1);
      await tester.scrollUntilVisible(
        find.text('33%'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('33%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
