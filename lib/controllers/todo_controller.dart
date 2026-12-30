import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/services/local_database.dart';
import 'package:todo_app/services/reminder_notification_service.dart';

class TodoController extends GetxController {
  final GetStorage _storage;
  final LocalDatabase _db;
  final ReminderController? _reminderControllerOverride;
  final ReminderNotificationService? _notificationServiceOverride;
  var todos = <Todo>[].obs;
  int _idSequence = 0;

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;

  TodoController({
    GetStorage? storage,
    LocalDatabase? db,
    ReminderController? reminderController,
    ReminderNotificationService? notificationService,
  }) : _storage = storage ?? GetStorage(),
       _db = db ?? LocalDatabase.instance,
       _reminderControllerOverride = reminderController,
       _notificationServiceOverride = notificationService;

  Future<void> get ready => _readyCompleter.future;

  ReminderController? get _reminderController =>
      _reminderControllerOverride ??
      (Get.isRegistered<ReminderController>()
          ? Get.find<ReminderController>()
          : null);

  ReminderNotificationService get _notifications =>
      _notificationServiceOverride ?? ReminderNotificationService.instance;

  String nextId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

  @override
  void onInit() {
    // Seed synchronously from GetStorage if present so callers/tests that inspect
    // immediately after Get.put(...) see existing records while SQLite opens.
    final List? storedTodos = _storage.read<List>('todos');
    if (storedTodos != null) {
      final loaded = <Todo>[];
      for (int i = 0; i < storedTodos.length; i++) {
        final raw = storedTodos[i];
        if (raw is Map) {
          final todo = Todo.fromJson(Map<String, dynamic>.from(raw));
          if (todo.id.isEmpty) {
            todo.id = 'legacy_task_$i';
          }
          loaded.add(todo);
        }
      }
      todos.assignAll(loaded);
    }

    super.onInit();
    if (_db.isOpen) {
      unawaited(loadFromDatabase());
    } else if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  Future<void> loadFromDatabase() async {
    try {
      await _db.migrateFromGetStorageIfNeeded(_storage);
      final dbTodos = await _db.fetchTasks();
      if (!_mutatedBeforeLoad) {
        todos.assignAll(dbTodos);
      } else {
        final existingIds = todos.map((t) => t.id).toSet();
        final merged = [
          ...todos,
          ...dbTodos.where((t) => !existingIds.contains(t.id)),
        ];
        todos.assignAll(merged);
        await _db.replaceAllTasks(todos.toList());
      }
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  void _persistTodos() {
    _mutatedBeforeLoad = true;
    if (_db.isOpen) {
      _db.trackWrite(_db.replaceAllTasks(todos.toList()));
    } else {
      _storage.write('todos', todos.map((e) => e.toJson()).toList());
    }
  }

  int get totalCount => todos.length;

  int get completedCount => todos.where((t) => t.done).length;

  int get pendingCount => todos.where((t) => !t.done).length;

  double get completionRate =>
      todos.isEmpty ? 0.0 : completedCount / todos.length;

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool _isAfterToday(DateTime date, [DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return _dateOnly(date).isAfter(_dateOnly(now));
  }

  bool isOverdue(Todo todo, [DateTime? reference]) {
    if (todo.done || todo.dueDate == null) return false;
    final now = reference ?? DateTime.now();
    return _dateOnly(todo.dueDate!).isBefore(_dateOnly(now));
  }

  /// Pending tasks due today, overdue, or without a due date (including legacy tasks).
  List<Todo> get todaysTasks => todos
      .where(
        (t) => !t.done && (t.dueDate == null || !_isAfterToday(t.dueDate!)),
      )
      .toList();

  /// Pending tasks scheduled for a future date.
  List<Todo> get upcomingTasks {
    final list = todos
        .where((t) => !t.done && t.dueDate != null && _isAfterToday(t.dueDate!))
        .toList();
    list.sort((a, b) => a.dueDate!.compareTo(b.dueDate!));
    return list;
  }

  List<Todo> get completedTasks => todos.where((t) => t.done).toList();

  int indexOfTodo(Todo todo) {
    if (todo.id.isNotEmpty) {
      final byId = todos.indexWhere((t) => t.id == todo.id);
      if (byId != -1) return byId;
    }
    return todos.indexOf(todo);
  }

  Future<void> _syncReminderForTodo(Todo todo) async {
    final rc = _reminderController;
    if (todo.reminderAt == null) {
      if (rc != null || _notificationServiceOverride != null) {
        await _deleteReminderForTodo(todo);
      }
      return;
    }

    if (rc != null) {
      await rc.upsertTaskReminder(
        todoId: todo.id,
        title: todo.text,
        remindAt: todo.reminderAt!,
        notes: todo.notes,
        isDone: todo.done,
      );
      return;
    }

    final reminderId = ReminderController.taskReminderId(todo.id);
    if (todo.done) {
      await _notifications.cancelReminder(reminderId);
      return;
    }
    await _notifications.scheduleReminder(
      LocalReminder(
        id: reminderId,
        title: todo.text,
        notes: todo.notes,
        remindAt: todo.reminderAt!,
        relatedType: ReminderRelatedType.task,
        relatedId: todo.id,
        isDone: todo.done,
      ),
    );
  }

  Future<void> _setReminderDoneForTodo(Todo todo) async {
    final rc = _reminderController;
    final hasReminder =
        todo.reminderAt != null || (rc?.findByTaskId(todo.id) != null);
    if (!hasReminder && _notificationServiceOverride == null) return;

    if (rc != null) {
      await rc.setTaskReminderDone(todo.id, todo.done);
      return;
    }
    final reminderId = ReminderController.taskReminderId(todo.id);
    if (todo.done) {
      await _notifications.cancelReminder(reminderId);
    } else if (todo.reminderAt != null) {
      await _notifications.scheduleReminder(
        LocalReminder(
          id: reminderId,
          title: todo.text,
          notes: todo.notes,
          remindAt: todo.reminderAt!,
          relatedType: ReminderRelatedType.task,
          relatedId: todo.id,
          isDone: false,
        ),
      );
    }
  }

  Future<void> _deleteReminderForTodo(Todo todo) async {
    final rc = _reminderController;
    final hasReminder =
        todo.reminderAt != null || (rc?.findByTaskId(todo.id) != null);
    if (!hasReminder && _notificationServiceOverride == null) return;

    if (rc != null) {
      await rc.deleteTaskReminder(todo.id);
      return;
    }
    await _notifications.cancelReminder(
      ReminderController.taskReminderId(todo.id),
    );
  }

  void clearReminderMetadata(String todoId) {
    final idx = todos.indexWhere((t) => t.id == todoId);
    if (idx == -1 || todos[idx].reminderAt == null) return;
    todos[idx] = todos[idx].copyWith(clearReminderAt: true);
    _persistTodos();
  }

  void addTodo({
    required String text,
    DateTime? dueDate,
    DateTime? reminderAt,
    TodoPriority priority = TodoPriority.medium,
    String category = 'Personal',
    String notes = '',
  }) {
    final todo = Todo(
      id: nextId(),
      text: text.trim(),
      dueDate: dueDate,
      reminderAt: reminderAt,
      priority: priority,
      category: category,
      notes: notes.trim(),
    );
    todos.add(todo);
    _persistTodos();
    if (reminderAt != null) {
      unawaited(_syncReminderForTodo(todo));
    }
  }

  Future<void> addTodoAndSync({
    required String text,
    DateTime? dueDate,
    DateTime? reminderAt,
    TodoPriority priority = TodoPriority.medium,
    String category = 'Personal',
    String notes = '',
  }) async {
    final todo = Todo(
      id: nextId(),
      text: text.trim(),
      dueDate: dueDate,
      reminderAt: reminderAt,
      priority: priority,
      category: category,
      notes: notes.trim(),
    );
    todos.add(todo);
    _persistTodos();
    await _syncReminderForTodo(todo);
  }

  void updateTodoAt(int index, Todo updated) {
    if (index < 0 || index >= todos.length) return;
    final previous = todos[index];
    final nextTodo = updated.id.isEmpty
        ? updated.copyWith(id: nextId())
        : updated;
    todos[index] = nextTodo;
    _persistTodos();
    if (previous.reminderAt != null || nextTodo.reminderAt != null) {
      unawaited(_syncReminderForTodo(nextTodo));
    }
  }

  Future<void> updateTodoAndSync(int index, Todo updated) async {
    if (index < 0 || index >= todos.length) return;
    final nextTodo = updated.id.isEmpty
        ? updated.copyWith(id: nextId())
        : updated;
    todos[index] = nextTodo;
    _persistTodos();
    await _syncReminderForTodo(nextTodo);
  }

  void toggleTodo(Todo todo) {
    final idx = indexOfTodo(todo);
    if (idx == -1) return;
    final current = todos[idx];
    final updated = current.copyWith(done: !current.done);
    todos[idx] = updated;
    _persistTodos();
    unawaited(_setReminderDoneForTodo(updated));
  }

  Todo? removeTodo(Todo todo) {
    final idx = indexOfTodo(todo);
    if (idx == -1) return null;
    final removed = todos.removeAt(idx);
    _persistTodos();
    unawaited(_deleteReminderForTodo(removed));
    return removed;
  }

  void insertTodoAt(int index, Todo todo) {
    final safeIndex = index.clamp(0, todos.length);
    todos.insert(safeIndex, todo);
    _persistTodos();
    if (todo.reminderAt != null) {
      unawaited(_syncReminderForTodo(todo));
    }
  }

  void clearCompleted() {
    final completed = todos.where((t) => t.done).toList();
    todos.removeWhere((t) => t.done);
    _persistTodos();
    for (final todo in completed) {
      unawaited(_deleteReminderForTodo(todo));
    }
  }
}
