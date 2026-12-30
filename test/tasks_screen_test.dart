import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:path/path.dart' as p;
import 'package:timezone/timezone.dart' as tz;
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/screens/todo_screen.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/services/reminder_notification_service.dart';

class _ScheduledNotificationRecord {
  final int id;
  final String title;
  final String body;
  final tz.TZDateTime scheduledDate;
  final AndroidScheduleMode scheduleMode;
  final String? payload;

  _ScheduledNotificationRecord({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledDate,
    required this.scheduleMode,
    this.payload,
  });
}

class _FakeTaskNotificationBackend implements ReminderNotificationBackend {
  bool notificationsEnabled = true;
  bool exactAlarmsAllowed = true;
  final List<int> cancelledIds = [];
  final Map<int, _ScheduledNotificationRecord> scheduledById = {};

  @override
  Future<bool> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async => true;

  @override
  Future<String> getLocalTimeZoneIdentifier() async => 'UTC';

  @override
  Future<bool> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool> requestNotificationsPermission() async {
    notificationsEnabled = true;
    return true;
  }

  @override
  Future<bool> canScheduleExactNotifications() async => exactAlarmsAllowed;

  @override
  Future<bool> requestExactAlarmsPermission() async => exactAlarmsAllowed;

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode scheduleMode,
    String? payload,
  }) async {
    scheduledById[id] = _ScheduledNotificationRecord(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      scheduleMode: scheduleMode,
      payload: payload,
    );
  }

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
    scheduledById.remove(id);
  }

  @override
  Future<List<int>> pendingNotificationIds() async =>
      scheduledById.keys.toList();
}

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

  group('Task Reminders Integration', () {
    test(
      'creates, updates, disables, completes, and deletes task reminders with SQLite persistence and zero duplicate notifications',
      () async {
        final db = LocalDatabase.custom(
          databasePath: p.join(
            tempDir.path,
            'task_reminders_${DateTime.now().microsecondsSinceEpoch}.db',
          ),
        );
        await db.initialize();

        final fixedNow = DateTime(2026, 12, 30, 10, 0);
        final backend = _FakeTaskNotificationBackend();
        final notifService = ReminderNotificationService(
          backend: backend,
          nowProvider: () => fixedNow,
        );
        final reminderCtrl = Get.put(
          ReminderController(db: db, notificationService: notifService),
        );
        await reminderCtrl.loadFromDatabase();

        final todoCtrl = Get.put(
          TodoController(
            storage: storage,
            db: db,
            reminderController: reminderCtrl,
            notificationService: notifService,
          ),
        );
        await todoCtrl.ready;

        // 1. Add task with reminder
        final remind1 = DateTime(2026, 12, 30, 14, 30);
        await todoCtrl.addTodoAndSync(
          text: 'Submit tax form',
          notes: 'Include receipts',
          dueDate: DateTime(2026, 12, 30),
          reminderAt: remind1,
          priority: TodoPriority.high,
          category: 'Finance',
        );

        expect(todoCtrl.todos.length, 1);
        final task = todoCtrl.todos.first;
        expect(task.reminderAt, remind1);
        expect(reminderCtrl.reminders.length, 1);

        final linkedReminder = reminderCtrl.findByTaskId(task.id);
        expect(linkedReminder, isNotNull);
        expect(linkedReminder!.relatedType, ReminderRelatedType.task);
        expect(linkedReminder.remindAt, remind1);

        final notifId = ReminderNotificationService.notificationIdForReminder(
          linkedReminder.id,
        );
        expect(backend.scheduledById.keys.toList(), [notifId]);
        expect(backend.scheduledById[notifId]?.title, 'Submit tax form');

        // 2. Edit task reminder -> updates same notification ID without duplicates
        final remind2 = DateTime(2026, 12, 31, 9, 0);
        await todoCtrl.updateTodoAndSync(
          0,
          task.copyWith(text: 'Submit tax form ASAP', reminderAt: remind2),
        );
        expect(reminderCtrl.reminders.length, 1);
        expect(reminderCtrl.findByTaskId(task.id)?.remindAt, remind2);
        expect(backend.scheduledById.length, 1);
        expect(backend.scheduledById[notifId]?.title, 'Submit tax form ASAP');
        expect(
          backend.scheduledById[notifId]?.scheduledDate.millisecondsSinceEpoch,
          remind2.millisecondsSinceEpoch,
        );

        // Verify SQLite persists task.reminderAt
        await db.flush();
        final dbTasks = await db.fetchTasks();
        expect(dbTasks.single.reminderAt, remind2);

        // 3. Completing task cancels notification & marks linked reminder done
        todoCtrl.toggleTodo(todoCtrl.todos.first);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(todoCtrl.todos.first.done, isTrue);
        expect(reminderCtrl.findByTaskId(task.id)?.isDone, isTrue);
        expect(backend.scheduledById.containsKey(notifId), isFalse);

        // 4. Uncompleting task reschedules notification
        todoCtrl.toggleTodo(todoCtrl.todos.first);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(todoCtrl.todos.first.done, isFalse);
        expect(reminderCtrl.findByTaskId(task.id)?.isDone, isFalse);
        expect(backend.scheduledById.containsKey(notifId), isTrue);

        // 5. Disabling reminder on edit cancels notification & deletes linked reminder
        await todoCtrl.updateTodoAndSync(
          0,
          todoCtrl.todos.first.copyWith(clearReminderAt: true),
        );
        expect(todoCtrl.todos.first.reminderAt, isNull);
        expect(reminderCtrl.findByTaskId(task.id), isNull);
        expect(backend.scheduledById, isEmpty);

        // 6. Re-enable reminder then delete task -> cancels & removes reminder
        await todoCtrl.updateTodoAndSync(
          0,
          todoCtrl.todos.first.copyWith(reminderAt: remind2),
        );
        expect(backend.scheduledById.containsKey(notifId), isTrue);

        todoCtrl.removeTodo(todoCtrl.todos.first);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(todoCtrl.todos, isEmpty);
        expect(reminderCtrl.reminders, isEmpty);
        expect(backend.scheduledById, isEmpty);

        await db.close();
      },
    );

    testWidgets(
      'Add Task form toggles Set Reminder, validates past date/time, saves task with reminder in one action, and allows editing/disabling',
      (tester) async {
        final fixedNow = DateTime(2026, 12, 30, 10, 0);
        final backend = _FakeTaskNotificationBackend();
        final notifService = ReminderNotificationService(
          backend: backend,
          nowProvider: () => fixedNow,
        );
        final reminderCtrl = Get.put(
          ReminderController(notificationService: notifService),
        );
        final todoCtrl = Get.put(
          TodoController(
            storage: storage,
            reminderController: reminderCtrl,
            notificationService: notifService,
          ),
        );

        // 1. Open Add Task form -> Set Reminder is disabled by default
        await tester.pumpWidget(
          GetMaterialApp(home: TodoScreen(nowProvider: () => fixedNow)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Set Reminder'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('task_reminder_date_button')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('task_reminder_time_button')),
          findsNothing,
        );

        // 2. Enable Set Reminder -> Date and Time selectors appear
        final switchFinder = find.widgetWithText(
          SwitchListTile,
          'Set Reminder',
        );
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('task_reminder_date_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('task_reminder_time_button')),
          findsOneWidget,
        );

        // 3. Pick a past time (09:00 on 2026-12-30 when now is 10:00) -> validation rejects save
        await tester.enterText(
          find.widgetWithText(TextField, 'Task Title *'),
          'Call bank',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('task_reminder_time_button')),
        );
        await tester.tap(
          find.byKey(const ValueKey('task_reminder_time_button')),
        );
        await tester.pumpAndSettle();

        // In Material TimePicker, switch to keyboard input mode and enter 09:00
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await tester.pumpAndSettle();
        final timeInputs = find.byType(TextFormField);
        expect(timeInputs, findsNWidgets(2));
        await tester.enterText(timeInputs.at(0), '9');
        await tester.enterText(timeInputs.at(1), '00');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final addBtn = find.widgetWithText(FilledButton, 'Add Task');
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('Reminder date and time must be in the future.'),
          findsOneWidget,
        );
        expect(todoCtrl.todos, isEmpty);

        // 4. Pick a valid future time (11:30 AM) and save in one action
        await tester.ensureVisible(
          find.byKey(const ValueKey('task_reminder_time_button')),
        );
        await tester.tap(
          find.byKey(const ValueKey('task_reminder_time_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await tester.pumpAndSettle();
        final validTimeInputs = find.byType(TextFormField);
        await tester.enterText(validTimeInputs.at(0), '11');
        await tester.enterText(validTimeInputs.at(1), '30');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        expect(todoCtrl.todos.length, 1);
        final savedTodo = todoCtrl.todos.first;
        expect(savedTodo.text, 'Call bank');
        expect(savedTodo.reminderAt, DateTime(2026, 12, 30, 11, 30));
        expect(reminderCtrl.reminders.length, 1);
        expect(backend.scheduledById.length, 1);

        // 5. Edit existing task and disable Set Reminder -> removes reminder & cancels notification
        await tester.pumpWidget(
          GetMaterialApp(
            home: TodoScreen(
              key: const ValueKey('edit_task_screen'),
              index: 0,
              nowProvider: () => fixedNow,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Date/time selectors are shown initially because task has a reminder
        expect(
          find.byKey(const ValueKey('task_reminder_date_button')),
          findsOneWidget,
        );

        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('task_reminder_date_button')),
          findsNothing,
        );

        final saveChangesBtn = find.widgetWithText(
          FilledButton,
          'Save Changes',
        );
        await tester.ensureVisible(saveChangesBtn);
        await tester.tap(saveChangesBtn);
        await tester.pumpAndSettle();

        expect(todoCtrl.todos.first.reminderAt, isNull);
        expect(reminderCtrl.reminders, isEmpty);
        expect(backend.scheduledById, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
