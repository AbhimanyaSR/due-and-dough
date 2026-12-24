import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/screens/reminders_screen.dart';

/// Abstraction over the local notifications plugin so scheduling, permissions,
/// and cancellation can be unit-tested without native platform channels.
abstract class ReminderNotificationBackend {
  Future<bool> initialize({void Function(String? payload)? onNotificationTap});

  Future<String> getLocalTimeZoneIdentifier();

  Future<bool> areNotificationsEnabled();

  Future<bool> requestNotificationsPermission();

  Future<bool> canScheduleExactNotifications();

  Future<bool> requestExactAlarmsPermission();

  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode scheduleMode,
    String? payload,
  });

  Future<void> cancel(int id);

  Future<List<int>> pendingNotificationIds();
}

/// Real [ReminderNotificationBackend] backed by `flutter_local_notifications`,
/// `timezone`, and `flutter_timezone`. Works 100% offline.
class FlutterLocalNotificationsBackend implements ReminderNotificationBackend {
  static const String channelId = 'due_and_dough_reminders';
  static const String channelName = 'Reminders';
  static const String channelDescription =
      'Scheduled local reminders for bills, tasks, and financial follow-ups.';

  final FlutterLocalNotificationsPlugin _plugin;

  FlutterLocalNotificationsBackend({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android {
    if (!_isPlatformRegistered) return null;
    return _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
  }

  bool get _isPlatformRegistered {
    if (kIsWeb) return false;
    try {
      _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return true;
    } on MissingPluginException {
      return false;
    } on Error {
      // FlutterLocalNotificationsPlatform.instance is a static `late` field that
      // throws LateInitializationError in VM tests when registerWith() hasn't run.
      return false;
    }
  }

  @override
  Future<bool> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {
    if (kIsWeb || !_isPlatformRegistered) return false;
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
      );

      final initialized =
          await _plugin.initialize(
            settings: initSettings,
            onDidReceiveNotificationResponse: (response) {
              onNotificationTap?.call(response.payload);
            },
          ) ??
          true;

      await _android?.createNotificationChannel(
        const AndroidNotificationChannel(
          channelId,
          channelName,
          description: channelDescription,
          importance: Importance.max,
          enableVibration: true,
          playSound: true,
        ),
      );
      return initialized;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<String> getLocalTimeZoneIdentifier() async {
    if (kIsWeb || !_isPlatformRegistered) return 'UTC';
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      if (info.identifier.trim().isNotEmpty) {
        return info.identifier.trim();
      }
    } on MissingPluginException {
      // Fallback handled below when running outside native channels (e.g. tests).
    } on PlatformException {
      // Fallback handled below.
    } catch (_) {
      // Fallback handled below.
    }
    return 'UTC';
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    if (kIsWeb || !_isPlatformRegistered) return true;
    try {
      final android = _android;
      if (android == null) return true;
      return await android.areNotificationsEnabled() ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> requestNotificationsPermission() async {
    if (kIsWeb || !_isPlatformRegistered) return false;
    try {
      final android = _android;
      if (android != null) {
        return await android.requestNotificationsPermission() ?? false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        return await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> canScheduleExactNotifications() async {
    if (kIsWeb || !_isPlatformRegistered) return false;
    try {
      final android = _android;
      if (android == null) return true;
      return await android.canScheduleExactNotifications() ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> requestExactAlarmsPermission() async {
    if (kIsWeb || !_isPlatformRegistered) return false;
    try {
      final android = _android;
      if (android == null) return true;
      return await android.requestExactAlarmsPermission() ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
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
    if (kIsWeb || !_isPlatformRegistered) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        enableVibration: true,
        playSound: true,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
      macOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
        payload: payload,
      );
    } on MissingPluginException {
      // Safe no-op when running inside unit/widget tests without native channels.
    }
  }

  @override
  Future<void> cancel(int id) async {
    if (kIsWeb || !_isPlatformRegistered) return;
    try {
      await _plugin.cancel(id: id);
    } on MissingPluginException {
      // Safe no-op when running in tests.
    } on PlatformException {
      // Safe no-op on transient platform errors.
    }
  }

  @override
  Future<List<int>> pendingNotificationIds() async {
    if (kIsWeb || !_isPlatformRegistered) return const [];
    try {
      final pending = await _plugin.pendingNotificationRequests();
      return pending.map((r) => r.id).toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    } catch (_) {
      return const [];
    }
  }
}

/// Manages offline local push notifications for [LocalReminder] records.
class ReminderNotificationService {
  static final ReminderNotificationService instance =
      ReminderNotificationService();

  static bool _timeZonesInitialized = false;

  final ReminderNotificationBackend _backend;
  final DateTime Function() _nowProvider;

  Future<bool>? _initFuture;
  bool _initialized = false;
  bool _initializeResult = false;
  Future<bool>? _permissionFuture;
  bool _exactAlarmPrompted = false;

  ReminderNotificationService({
    ReminderNotificationBackend? backend,
    DateTime Function()? nowProvider,
  }) : _backend = backend ?? FlutterLocalNotificationsBackend(),
       _nowProvider = nowProvider ?? DateTime.now;

  /// Deterministic positive 31-bit integer notification ID derived from
  /// [reminderId]. Guarantees the same reminder always maps to the same ID
  /// so edits/reschedules overwrite rather than creating duplicate notifications.
  static int notificationIdForReminder(String reminderId) {
    var hash = 0x811c9dc5;
    for (final unit in reminderId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  Future<bool> initialize() async {
    if (_initialized) return _initializeResult;
    final inFlight = _initFuture;
    if (inFlight != null) return inFlight;

    final future = _performInitialize();
    _initFuture = future;
    try {
      final result = await future;
      _initializeResult = result;
      _initialized = true;
      return result;
    } finally {
      if (identical(_initFuture, future)) {
        _initFuture = null;
      }
    }
  }

  Future<bool> _performInitialize() async {
    if (!_timeZonesInitialized) {
      tz_data.initializeTimeZones();
      _timeZonesInitialized = true;
    }

    final tzIdentifier = await _backend.getLocalTimeZoneIdentifier();
    try {
      tz.setLocalLocation(tz.getLocation(tzIdentifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('UTC'));
    }

    return _backend.initialize(onNotificationTap: _handleNotificationTap);
  }

  void _handleNotificationTap(String? payload) {
    if (Get.context != null && Get.key.currentState != null) {
      Get.to(() => RemindersScreen());
    }
  }

  /// Requests Android 13+ notification permission if not yet granted.
  /// Serialized so overlapping permission requests cannot throw
  /// `permissionRequestInProgress`.
  Future<bool> requestPermissionsIfNeeded() {
    final inFlight = _permissionFuture;
    if (inFlight != null) return inFlight;

    final future = _performRequestPermissions();
    _permissionFuture = future;
    future.whenComplete(() {
      if (identical(_permissionFuture, future)) {
        _permissionFuture = null;
      }
    });
    return future;
  }

  Future<bool> _performRequestPermissions() async {
    await initialize();
    final alreadyEnabled = await _backend.areNotificationsEnabled();
    if (alreadyEnabled) return true;
    return _backend.requestNotificationsPermission();
  }

  /// Schedules (or reschedules) a local notification for [reminder].
  ///
  /// - Cancels any existing notification with the same deterministic ID first to
  ///   prevent duplicates.
  /// - Skips scheduling and keeps the ID cancelled if [reminder] is done or
  ///   scheduled in the past.
  /// - Uses exact alarms when permitted on Android, falling back cleanly to
  ///   [AndroidScheduleMode.inexactAllowWhileIdle] if exact scheduling is not
  ///   available or rejected by Android 14+.
  Future<void> scheduleReminder(
    LocalReminder reminder, {
    bool promptPermissions = true,
  }) async {
    await initialize();
    final notificationId = notificationIdForReminder(reminder.id);

    // Always cancel first to guarantee zero duplicate notifications.
    await _backend.cancel(notificationId);

    final now = _nowProvider();
    if (reminder.isDone || !reminder.remindAt.isAfter(now)) {
      return;
    }

    if (promptPermissions) {
      await requestPermissionsIfNeeded();
    }

    var canExact = await _backend.canScheduleExactNotifications();
    if (!canExact && promptPermissions && !_exactAlarmPrompted) {
      _exactAlarmPrompted = true;
      await _backend.requestExactAlarmsPermission();
      canExact = await _backend.canScheduleExactNotifications();
    }

    final scheduledDate = tz.TZDateTime.from(reminder.remindAt, tz.local);
    final body = reminder.notes.trim().isNotEmpty
        ? '${reminder.relatedType.label} • ${reminder.notes.trim()}'
        : '${reminder.relatedType.label} reminder';

    final primaryMode = canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      await _backend.zonedSchedule(
        id: notificationId,
        title: reminder.title,
        body: body,
        scheduledDate: scheduledDate,
        scheduleMode: primaryMode,
        payload: reminder.id,
      );
    } on PlatformException catch (e) {
      if (primaryMode == AndroidScheduleMode.exactAllowWhileIdle &&
          e.code == 'exact_alarms_not_permitted') {
        await _backend.zonedSchedule(
          id: notificationId,
          title: reminder.title,
          body: body,
          scheduledDate: scheduledDate,
          scheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: reminder.id,
        );
      }
    }
  }

  /// Cancels any pending or displayed notification for [reminderId].
  Future<void> cancelReminder(String reminderId) async {
    await initialize();
    await _backend.cancel(notificationIdForReminder(reminderId));
  }

  /// Reconciles pending scheduled notifications against [reminders] (e.g. on
  /// app startup or after device reboot). Cancels stale/completed/overdue
  /// notifications and schedules all active future reminders without duplicates.
  Future<void> reschedulePendingReminders(
    Iterable<LocalReminder> reminders,
  ) async {
    await initialize();
    final now = _nowProvider();
    final reminderList = reminders.toList();
    final activeIds = <int>{};

    for (final reminder in reminderList) {
      final id = notificationIdForReminder(reminder.id);
      if (!reminder.isDone && reminder.remindAt.isAfter(now)) {
        activeIds.add(id);
      }
    }

    final existingPendingIds = await _backend.pendingNotificationIds();
    for (final pendingId in existingPendingIds) {
      if (!activeIds.contains(pendingId)) {
        await _backend.cancel(pendingId);
      }
    }

    for (final reminder in reminderList) {
      if (!reminder.isDone && reminder.remindAt.isAfter(now)) {
        await scheduleReminder(reminder, promptPermissions: false);
      } else {
        final id = notificationIdForReminder(reminder.id);
        if (existingPendingIds.contains(id)) {
          await _backend.cancel(id);
        }
      }
    }
  }
}
