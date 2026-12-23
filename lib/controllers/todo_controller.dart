import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/services/local_database.dart';

class TodoController extends GetxController {
  final GetStorage _storage;
  final LocalDatabase _db;
  var todos = <Todo>[].obs;
  int _idSequence = 0;

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;

  TodoController({GetStorage? storage, LocalDatabase? db})
    : _storage = storage ?? GetStorage(),
      _db = db ?? LocalDatabase.instance;

  Future<void> get ready => _readyCompleter.future;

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

  void addTodo({
    required String text,
    DateTime? dueDate,
    TodoPriority priority = TodoPriority.medium,
    String category = 'Personal',
    String notes = '',
  }) {
    todos.add(
      Todo(
        id: nextId(),
        text: text.trim(),
        dueDate: dueDate,
        priority: priority,
        category: category,
        notes: notes.trim(),
      ),
    );
    _persistTodos();
  }

  void updateTodoAt(int index, Todo updated) {
    if (index < 0 || index >= todos.length) return;
    todos[index] = updated.id.isEmpty
        ? updated.copyWith(id: nextId())
        : updated;
    _persistTodos();
  }

  void toggleTodo(Todo todo) {
    final idx = indexOfTodo(todo);
    if (idx == -1) return;
    final current = todos[idx];
    todos[idx] = current.copyWith(done: !current.done);
    _persistTodos();
  }

  Todo? removeTodo(Todo todo) {
    final idx = indexOfTodo(todo);
    if (idx == -1) return null;
    final removed = todos.removeAt(idx);
    _persistTodos();
    return removed;
  }

  void insertTodoAt(int index, Todo todo) {
    final safeIndex = index.clamp(0, todos.length);
    todos.insert(safeIndex, todo);
    _persistTodos();
  }

  void clearCompleted() {
    todos.removeWhere((t) => t.done);
    _persistTodos();
  }
}
