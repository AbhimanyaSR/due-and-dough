import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:timezone/timezone.dart' as tz;
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/services/reminder_notification_service.dart';

class _ScheduledRecord {
  final int id;
  final String title;
  final String body;
  final tz.TZDateTime scheduledDate;
  final AndroidScheduleMode scheduleMode;
  final String? payload;

  _ScheduledRecord({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledDate,
    required this.scheduleMode,
    this.payload,
  });
}

class _FakeNotificationBackend implements ReminderNotificationBackend {
  bool notificationsEnabled = true;
  bool permissionGrantedOnRequest = true;
  bool exactAlarmsAllowed = true;
  bool exactAlarmsGrantedOnRequest = true;
  bool throwExactNotPermittedOnce = false;
  String timezoneId = 'Asia/Kolkata';

  int initializeCalls = 0;
  int requestNotificationsCalls = 0;
  int requestExactAlarmsCalls = 0;
  final List<int> cancelledIds = [];
  final Map<int, _ScheduledRecord> scheduledById = {};

  @override
  Future<bool> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {
    initializeCalls++;
    return true;
  }

  @override
  Future<String> getLocalTimeZoneIdentifier() async => timezoneId;

  @override
  Future<bool> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool> requestNotificationsPermission() async {
    requestNotificationsCalls++;
    notificationsEnabled = permissionGrantedOnRequest;
    return notificationsEnabled;
  }

  @override
  Future<bool> canScheduleExactNotifications() async => exactAlarmsAllowed;

  @override
  Future<bool> requestExactAlarmsPermission() async {
    requestExactAlarmsCalls++;
    exactAlarmsAllowed = exactAlarmsGrantedOnRequest;
    return exactAlarmsAllowed;
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode scheduleMode,
    String? payload,
  }) async {
    if (throwExactNotPermittedOnce &&
        scheduleMode == AndroidScheduleMode.exactAllowWhileIdle) {
      throwExactNotPermittedOnce = false;
      throw PlatformException(
        code: 'exact_alarms_not_permitted',
        message: 'Exact alarms are not permitted',
      );
    }
    scheduledById[id] = _ScheduledRecord(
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
  late LocalDatabase db;
  late DateTime fixedNow;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('due_dough_notif_test_');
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
    fixedNow = DateTime(2026, 12, 24, 10, 0);
    db = LocalDatabase.custom(
      databasePath: p.join(
        tempDir.path,
        'notif_${DateTime.now().microsecondsSinceEpoch}.db',
      ),
    );
    await db.initialize();
  });

  tearDown(() async {
    await db.close();
  });

  group('ReminderNotificationService & ReminderController', () {
    test(
      'schedules notification on create, deduplicates on update, and cancels on complete/delete',
      () async {
        final backend = _FakeNotificationBackend();
        final service = ReminderNotificationService(
          backend: backend,
          nowProvider: () => fixedNow,
        );
        final controller = ReminderController(
          db: db,
          notificationService: service,
        );
        await controller.loadFromDatabase();

        final futureTime = fixedNow.add(const Duration(hours: 3));
        final err = await controller.addReminder(
          title: 'Pay Rent',
          remindAt: futureTime,
          notes: 'Transfer to landlord',
          relatedType: ReminderRelatedType.budget,
        );
        expect(err, isNull);
        expect(controller.reminders.length, 1);

        final reminder = controller.reminders.first;
        final notifId = ReminderNotificationService.notificationIdForReminder(
          reminder.id,
        );
        expect(notifId, greaterThan(0));
        expect(backend.scheduledById.length, 1);
        expect(backend.scheduledById[notifId]?.title, 'Pay Rent');
        expect(
          backend.scheduledById[notifId]?.body,
          'Bill / Budget • Transfer to landlord',
        );
        expect(
          backend.scheduledById[notifId]?.scheduleMode,
          AndroidScheduleMode.exactAllowWhileIdle,
        );
        expect(
          backend.scheduledById[notifId]?.scheduledDate.millisecondsSinceEpoch,
          futureTime.millisecondsSinceEpoch,
        );

        // Update reminder -> cancels first and reschedules with the same ID (no duplicate)
        final updatedTime = fixedNow.add(const Duration(hours: 5));
        final updateErr = await controller.updateReminder(
          id: reminder.id,
          title: 'Pay Rent Today',
          remindAt: updatedTime,
          notes: 'Updated note',
        );
        expect(updateErr, isNull);
        expect(backend.scheduledById.length, 1);
        expect(backend.scheduledById[notifId]?.title, 'Pay Rent Today');
        expect(
          backend.scheduledById[notifId]?.scheduledDate.millisecondsSinceEpoch,
          updatedTime.millisecondsSinceEpoch,
        );

        // Complete reminder -> cancels scheduled notification
        await controller.toggleDone(reminder.id);
        expect(controller.reminders.first.isDone, isTrue);
        expect(backend.scheduledById.containsKey(notifId), isFalse);
        expect(backend.cancelledIds, contains(notifId));

        // Uncomplete reminder -> reschedules notification
        await controller.toggleDone(reminder.id);
        expect(controller.reminders.first.isDone, isFalse);
        expect(backend.scheduledById.containsKey(notifId), isTrue);

        // Delete reminder -> cancels scheduled notification
        await controller.deleteReminder(reminder.id);
        expect(controller.reminders, isEmpty);
        expect(backend.scheduledById, isEmpty);
      },
    );

    test(
      'clearCompleted cancels completed reminder notifications and skips past-due reminders',
      () async {
        final backend = _FakeNotificationBackend();
        final service = ReminderNotificationService(
          backend: backend,
          nowProvider: () => fixedNow,
        );
        final controller = ReminderController(
          db: db,
          notificationService: service,
        );
        await controller.loadFromDatabase();

        // Past reminder should save to SQLite without scheduling a past alarm
        await controller.addReminder(
          title: 'Overdue Bill',
          remindAt: fixedNow.subtract(const Duration(hours: 1)),
        );
        expect(controller.reminders.length, 1);
        expect(backend.scheduledById, isEmpty);

        // Future reminder -> schedule then mark done -> clearCompleted
        await controller.addReminder(
          title: 'Call Alex',
          remindAt: fixedNow.add(const Duration(hours: 2)),
        );
        final futureRem = controller.reminders.firstWhere(
          (r) => r.title == 'Call Alex',
        );
        final futureId = ReminderNotificationService.notificationIdForReminder(
          futureRem.id,
        );
        expect(backend.scheduledById.containsKey(futureId), isTrue);

        await controller.toggleDone(futureRem.id);
        expect(backend.scheduledById.containsKey(futureId), isFalse);

        await controller.clearCompleted();
        expect(
          controller.reminders.where((r) => r.id == futureRem.id),
          isEmpty,
        );
        expect(
          backend.cancelledIds.where((id) => id == futureId).length,
          greaterThanOrEqualTo(2),
        );
      },
    );

    test(
      'reschedules pending reminders from SQLite on restart and removes stale alarms',
      () async {
        final backend = _FakeNotificationBackend();
        // Pre-populate stale orphan ID and an ID for a completed reminder
        backend.scheduledById[99999] = _ScheduledRecord(
          id: 99999,
          title: 'Orphan',
          body: 'Orphan',
          scheduledDate: tz.TZDateTime.utc(2026, 12, 25),
          scheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );

        final activeReminder = LocalReminder(
          id: 'rem_active_1',
          title: 'Water Bill',
          remindAt: fixedNow.add(const Duration(days: 1)),
        );
        final doneReminder = LocalReminder(
          id: 'rem_done_1',
          title: 'Already Done',
          remindAt: fixedNow.add(const Duration(days: 2)),
          isDone: true,
        );
        final overdueReminder = LocalReminder(
          id: 'rem_past_1',
          title: 'Past Due',
          remindAt: fixedNow.subtract(const Duration(hours: 2)),
        );

        await db.upsertReminderRow(activeReminder.toRow());
        await db.upsertReminderRow(doneReminder.toRow());
        await db.upsertReminderRow(overdueReminder.toRow());

        final service = ReminderNotificationService(
          backend: backend,
          nowProvider: () => fixedNow,
        );
        final controller = ReminderController(
          db: db,
          notificationService: service,
        );

        await controller.loadFromDatabase();

        final activeNotifId =
            ReminderNotificationService.notificationIdForReminder(
              'rem_active_1',
            );
        expect(backend.scheduledById.keys.toList(), [activeNotifId]);
        expect(backend.scheduledById[activeNotifId]?.title, 'Water Bill');
        expect(backend.cancelledIds, contains(99999));
      },
    );

    test(
      'requests Android 13+ notification permission and falls back to inexact scheduling when exact alarm is unavailable or denied',
      () async {
        final backend = _FakeNotificationBackend()
          ..notificationsEnabled = false
          ..permissionGrantedOnRequest = true
          ..exactAlarmsAllowed = false
          ..exactAlarmsGrantedOnRequest = false;

        final service = ReminderNotificationService(
          backend: backend,
          nowProvider: () => fixedNow,
        );
        final controller = ReminderController(
          db: db,
          notificationService: service,
        );
        await controller.loadFromDatabase();

        await controller.addReminder(
          title: 'Electricity Bill',
          remindAt: fixedNow.add(const Duration(hours: 4)),
        );

        expect(backend.requestNotificationsCalls, 1);
        expect(backend.requestExactAlarmsCalls, 1);

        final remId = ReminderNotificationService.notificationIdForReminder(
          controller.reminders.first.id,
        );
        expect(
          backend.scheduledById[remId]?.scheduleMode,
          AndroidScheduleMode.inexactAllowWhileIdle,
        );

        // Second reminder does not repeatedly re-open exact alarm settings
        await controller.addReminder(
          title: 'Internet Bill',
          remindAt: fixedNow.add(const Duration(hours: 6)),
        );
        expect(backend.requestExactAlarmsCalls, 1);

        // Fallback when exact_alarms_not_permitted is thrown mid-schedule
        backend.exactAlarmsAllowed = true;
        backend.throwExactNotPermittedOnce = true;
        await controller.addReminder(
          title: 'Gas Bill',
          remindAt: fixedNow.add(const Duration(hours: 8)),
        );
        final gasId = ReminderNotificationService.notificationIdForReminder(
          controller.reminders.last.id,
        );
        expect(
          backend.scheduledById[gasId]?.scheduleMode,
          AndroidScheduleMode.inexactAllowWhileIdle,
        );
      },
    );

    test(
      'FlutterLocalNotificationsBackend invokes method channels offline for schedule and cancel',
      () async {
        final recordedCalls = <MethodCall>[];
        const notifChannel = MethodChannel(
          'dexterous.com/flutter/local_notifications',
        );
        const tzChannel = MethodChannel('flutter_timezone');

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(tzChannel, (call) async {
              if (call.method == 'getLocalTimezone') return 'UTC';
              return null;
            });

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(notifChannel, (call) async {
              recordedCalls.add(call);
              switch (call.method) {
                case 'initialize':
                case 'areNotificationsEnabled':
                case 'canScheduleExactNotifications':
                  return true;
                case 'pendingNotificationRequests':
                  return <Map<String, Object?>>[];
                default:
                  return null;
              }
            });

        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(notifChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(tzChannel, null);
        });

        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        AndroidFlutterLocalNotificationsPlugin.registerWith();

        final backend = FlutterLocalNotificationsBackend();
        final now = DateTime.now();
        final service = ReminderNotificationService(
          backend: backend,
          nowProvider: () => now,
        );
        final reminder = LocalReminder(
          id: 'rem_channel_test',
          title: 'Channel Smoke',
          remindAt: now.add(const Duration(hours: 1)),
        );

        await service.scheduleReminder(reminder);
        await service.cancelReminder(reminder.id);

        final methods = recordedCalls.map((c) => c.method).toList();
        expect(methods, contains('initialize'));
        expect(methods, contains('zonedSchedule'));
        expect(methods, contains('cancel'));
      },
    );
  });
}
