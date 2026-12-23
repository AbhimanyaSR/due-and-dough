enum ReminderRelatedType { general, budget, borrowed, moneyToReceive, task }

extension ReminderRelatedTypeX on ReminderRelatedType {
  String get dbValue {
    switch (this) {
      case ReminderRelatedType.general:
        return 'general';
      case ReminderRelatedType.budget:
        return 'budget';
      case ReminderRelatedType.borrowed:
        return 'borrowed';
      case ReminderRelatedType.moneyToReceive:
        return 'money_to_receive';
      case ReminderRelatedType.task:
        return 'task';
    }
  }

  String get label {
    switch (this) {
      case ReminderRelatedType.general:
        return 'General';
      case ReminderRelatedType.budget:
        return 'Bill / Budget';
      case ReminderRelatedType.borrowed:
        return 'Borrowed';
      case ReminderRelatedType.moneyToReceive:
        return 'To Receive';
      case ReminderRelatedType.task:
        return 'Task';
    }
  }

  static ReminderRelatedType fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'budget':
        return ReminderRelatedType.budget;
      case 'borrowed':
        return ReminderRelatedType.borrowed;
      case 'money_to_receive':
        return ReminderRelatedType.moneyToReceive;
      case 'task':
        return ReminderRelatedType.task;
      case 'general':
      default:
        return ReminderRelatedType.general;
    }
  }
}

class LocalReminder {
  final String id;
  final String title;
  final String notes;
  final DateTime remindAt;
  final ReminderRelatedType relatedType;
  final String? relatedId;
  final bool isDone;
  final DateTime createdAt;
  final DateTime updatedAt;

  LocalReminder({
    required this.id,
    required this.title,
    this.notes = '',
    required this.remindAt,
    this.relatedType = ReminderRelatedType.general,
    this.relatedId,
    this.isDone = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  bool isOverdue([DateTime? reference]) {
    if (isDone) return false;
    return remindAt.isBefore(reference ?? DateTime.now());
  }

  LocalReminder copyWith({
    String? id,
    String? title,
    String? notes,
    DateTime? remindAt,
    ReminderRelatedType? relatedType,
    String? relatedId,
    bool? isDone,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return LocalReminder(
      id: id ?? this.id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      remindAt: remindAt ?? this.remindAt,
      relatedType: relatedType ?? this.relatedType,
      relatedId: relatedId ?? this.relatedId,
      isDone: isDone ?? this.isDone,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  factory LocalReminder.fromRow(Map<String, dynamic> row) {
    return LocalReminder(
      id: row['id']?.toString() ?? '',
      title: row['title']?.toString() ?? '',
      notes: row['notes']?.toString() ?? '',
      remindAt:
          DateTime.tryParse(row['remind_at']?.toString() ?? '') ??
          DateTime.now(),
      relatedType: ReminderRelatedTypeX.fromString(
        row['related_type']?.toString(),
      ),
      relatedId: row['related_id']?.toString(),
      isDone: (row['is_done'] as int? ?? 0) == 1,
      createdAt:
          DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(row['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toRow() => {
    'id': id,
    'title': title.trim(),
    'notes': notes.trim(),
    'remind_at': remindAt.toIso8601String(),
    'related_type': relatedType.dbValue,
    'related_id': relatedId,
    'is_done': isDone ? 1 : 0,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
