enum TodoPriority { low, medium, high }

extension TodoPriorityX on TodoPriority {
  String get label {
    switch (this) {
      case TodoPriority.low:
        return 'Low';
      case TodoPriority.medium:
        return 'Medium';
      case TodoPriority.high:
        return 'High';
    }
  }

  static TodoPriority fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'low':
        return TodoPriority.low;
      case 'high':
        return TodoPriority.high;
      case 'medium':
      default:
        return TodoPriority.medium;
    }
  }
}

class Todo {
  static const List<String> defaultCategories = [
    'Personal',
    'Work',
    'Finance',
    'Health',
    'Shopping',
    'General',
  ];

  String id;
  String text;
  bool done;
  DateTime? dueDate;
  DateTime? reminderAt;
  TodoPriority priority;
  String category;
  String notes;

  Todo({
    this.id = '',
    required this.text,
    this.done = false,
    this.dueDate,
    this.reminderAt,
    this.priority = TodoPriority.medium,
    this.category = 'Personal',
    this.notes = '',
  });

  // Use this to create a modified copy (immutable-style updates)
  Todo copyWith({
    String? id,
    String? text,
    bool? done,
    DateTime? dueDate,
    bool clearDueDate = false,
    DateTime? reminderAt,
    bool clearReminderAt = false,
    TodoPriority? priority,
    String? category,
    String? notes,
  }) {
    return Todo(
      id: id ?? this.id,
      text: text ?? this.text,
      done: done ?? this.done,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      reminderAt: clearReminderAt ? null : (reminderAt ?? this.reminderAt),
      priority: priority ?? this.priority,
      category: category ?? this.category,
      notes: notes ?? this.notes,
    );
  }

  // Convenience for toggling done state
  void toggleDone() {
    done = !done;
  }

  factory Todo.fromJson(Map<String, dynamic> json) {
    final rawDue = json['dueDate']?.toString();
    final rawReminder = (json['reminderAt'] ?? json['reminder_at'])?.toString();
    return Todo(
      id: json['id']?.toString() ?? '',
      text: json['text'] as String? ?? '',
      done: json['done'] as bool? ?? false,
      dueDate: rawDue != null && rawDue.isNotEmpty
          ? DateTime.tryParse(rawDue)
          : null,
      reminderAt: rawReminder != null && rawReminder.isNotEmpty
          ? DateTime.tryParse(rawReminder)
          : null,
      priority: TodoPriorityX.fromString(json['priority']?.toString()),
      category: (json['category']?.toString().trim().isNotEmpty ?? false)
          ? json['category'].toString()
          : 'Personal',
      notes: json['notes']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'done': done,
    'dueDate': dueDate?.toIso8601String(),
    'reminderAt': reminderAt?.toIso8601String(),
    'priority': priority.name,
    'category': category,
    'notes': notes,
  };
}
