import 'dart:async';

import 'package:get/get.dart';
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/services/reminder_notification_service.dart';

class ReminderController extends GetxController {
  final LocalDatabase _db;
  final ReminderNotificationService _notifications;
  final reminders = <LocalReminder>[].obs;

  final Completer<void> _readyCompleter = Completer<void>();
  int _idSequence = 0;

  ReminderController({
    LocalDatabase? db,
    ReminderNotificationService? notificationService,
  }) : _db = db ?? LocalDatabase.instance,
       _notifications =
           notificationService ?? ReminderNotificationService.instance;

  Future<void> get ready => _readyCompleter.future;

  String _nextId() =>
      'rem_${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

  @override
  void onInit() {
    super.onInit();
    if (_db.isOpen) {
      unawaited(loadFromDatabase());
    } else if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  Future<void> loadFromDatabase() async {
    try {
      await _db.initialize();
      final rows = await _db.fetchReminderRows();
      reminders.assignAll(rows.map(LocalReminder.fromRow).toList());
      await reschedulePendingReminders();
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  Future<void> reschedulePendingReminders() async {
    await _notifications.reschedulePendingReminders(reminders);
  }

  List<LocalReminder> get pendingReminders =>
      reminders.where((r) => !r.isDone).toList();

  List<LocalReminder> overdueReminders([DateTime? reference]) =>
      reminders.where((r) => r.isOverdue(reference)).toList();

  List<LocalReminder> upcomingReminders([DateTime? reference]) =>
      reminders.where((r) => !r.isDone && !r.isOverdue(reference)).toList();

  List<LocalReminder> get completedReminders =>
      reminders.where((r) => r.isDone).toList();

  Future<String?> addReminder({
    required String title,
    required DateTime remindAt,
    String notes = '',
    ReminderRelatedType relatedType = ReminderRelatedType.general,
    String? relatedId,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Reminder title is required.';

    final reminder = LocalReminder(
      id: _nextId(),
      title: cleanTitle,
      notes: notes.trim(),
      remindAt: remindAt,
      relatedType: relatedType,
      relatedId: relatedId,
    );
    reminders.add(reminder);
    _sortReminders();
    if (_db.isOpen) {
      await _db.upsertReminderRow(reminder.toRow());
    }
    await _notifications.scheduleReminder(reminder);
    return null;
  }

  Future<String?> updateReminder({
    required String id,
    required String title,
    required DateTime remindAt,
    String notes = '',
    ReminderRelatedType? relatedType,
  }) async {
    final idx = reminders.indexWhere((r) => r.id == id);
    if (idx == -1) return 'Reminder not found.';
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Reminder title is required.';

    final updated = reminders[idx].copyWith(
      title: cleanTitle,
      notes: notes.trim(),
      remindAt: remindAt,
      relatedType: relatedType,
    );
    reminders[idx] = updated;
    _sortReminders();
    if (_db.isOpen) {
      await _db.upsertReminderRow(updated.toRow());
    }
    await _notifications.scheduleReminder(updated);
    return null;
  }

  Future<void> toggleDone(String id) async {
    final idx = reminders.indexWhere((r) => r.id == id);
    if (idx == -1) return;
    final updated = reminders[idx].copyWith(isDone: !reminders[idx].isDone);
    reminders[idx] = updated;
    _sortReminders();
    if (_db.isOpen) {
      await _db.upsertReminderRow(updated.toRow());
    }
    if (updated.isDone) {
      await _notifications.cancelReminder(id);
    } else {
      await _notifications.scheduleReminder(updated);
    }
  }

  Future<void> deleteReminder(String id) async {
    reminders.removeWhere((r) => r.id == id);
    if (_db.isOpen) {
      await _db.deleteReminderRow(id);
    }
    await _notifications.cancelReminder(id);
  }

  Future<void> clearCompleted() async {
    final doneIds = reminders.where((r) => r.isDone).map((r) => r.id).toList();
    reminders.removeWhere((r) => r.isDone);
    if (_db.isOpen) {
      for (final id in doneIds) {
        await _db.deleteReminderRow(id);
      }
    }
    for (final id in doneIds) {
      await _notifications.cancelReminder(id);
    }
  }

  void _sortReminders() {
    reminders.sort((a, b) {
      if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
      return a.remindAt.compareTo(b.remindAt);
    });
  }
}
