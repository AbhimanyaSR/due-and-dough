import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/todo_model.dart';

class TodoScreen extends StatefulWidget {
  final int? index;
  final DateTime Function()? nowProvider;

  const TodoScreen({super.key, this.index, this.nowProvider});

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> {
  static const Color _bgColor = Color(0xFFF6F4FB);
  static const Color _primaryPurple = Color(0xFF6C4CE0);

  late final TodoController _todoController;
  late final TextEditingController _textCtrl;
  late final TextEditingController _notesCtrl;
  late bool _isEditing;
  DateTime? _dueDate;
  TodoPriority _priority = TodoPriority.medium;
  String _category = 'Personal';
  bool _setReminder = false;
  DateTime? _reminderDate;
  TimeOfDay? _reminderTime;
  String? _reminderError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _todoController = Get.isRegistered<TodoController>()
        ? Get.find<TodoController>()
        : Get.put(TodoController());

    _isEditing =
        widget.index != null &&
        widget.index! >= 0 &&
        widget.index! < _todoController.todos.length;

    final existing = _isEditing ? _todoController.todos[widget.index!] : null;
    _textCtrl = TextEditingController(text: existing?.text ?? '');
    _notesCtrl = TextEditingController(text: existing?.notes ?? '');
    _dueDate = existing?.dueDate;
    _priority = existing?.priority ?? TodoPriority.medium;
    _category = existing?.category ?? 'Personal';

    DateTime? existingReminderAt = existing?.reminderAt;
    if (existing != null && Get.isRegistered<ReminderController>()) {
      final linked = Get.find<ReminderController>().findByTaskId(existing.id);
      if (linked != null) {
        existingReminderAt = linked.remindAt;
      }
    }
    if (existingReminderAt != null) {
      _setReminder = true;
      _reminderDate = DateTime(
        existingReminderAt.year,
        existingReminderAt.month,
        existingReminderAt.day,
      );
      _reminderTime = TimeOfDay(
        hour: existingReminderAt.hour,
        minute: existingReminderAt.minute,
      );
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  String _formatDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

  DateTime _now() => (widget.nowProvider ?? DateTime.now)();

  DateTime _defaultReminderDateTime() {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    if (_dueDate != null) {
      final dueOnly = DateTime(_dueDate!.year, _dueDate!.month, _dueDate!.day);
      if (dueOnly.isAfter(today)) {
        return DateTime(dueOnly.year, dueOnly.month, dueOnly.day, 9, 0);
      }
    }
    final plusOneHour = now.add(const Duration(hours: 1));
    return DateTime(
      plusOneHour.year,
      plusOneHour.month,
      plusOneHour.day,
      plusOneHour.hour,
      plusOneHour.minute,
    );
  }

  void _toggleReminder(bool enabled) {
    setState(() {
      _setReminder = enabled;
      _reminderError = null;
      if (enabled && (_reminderDate == null || _reminderTime == null)) {
        final def = _defaultReminderDateTime();
        _reminderDate ??= DateTime(def.year, def.month, def.day);
        _reminderTime ??= TimeOfDay(hour: def.hour, minute: def.minute);
      }
    });
  }

  Future<void> _pickReminderDate() async {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _reminderDate ?? _defaultReminderDateTime();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _reminderDate = DateTime(picked.year, picked.month, picked.day);
        _reminderError = null;
      });
    }
  }

  Future<void> _pickReminderTime() async {
    final initial =
        _reminderTime ?? TimeOfDay.fromDateTime(_defaultReminderDateTime());
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null && mounted) {
      setState(() {
        _reminderTime = picked;
        _reminderError = null;
      });
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      Get.snackbar('Error', 'Todo cannot be empty');
      return;
    }

    DateTime? reminderAt;
    if (_setReminder) {
      if (_reminderDate == null || _reminderTime == null) {
        setState(() {
          _reminderError = 'Select both reminder date and time.';
        });
        return;
      }
      final candidate = DateTime(
        _reminderDate!.year,
        _reminderDate!.month,
        _reminderDate!.day,
        _reminderTime!.hour,
        _reminderTime!.minute,
      );
      if (!candidate.isAfter(_now())) {
        setState(() {
          _reminderError = 'Reminder date and time must be in the future.';
        });
        return;
      }
      reminderAt = candidate;
    }

    setState(() {
      _isSaving = true;
      _reminderError = null;
    });

    try {
      if (_isEditing) {
        final existing = _todoController.todos[widget.index!];
        await _todoController.updateTodoAndSync(
          widget.index!,
          existing.copyWith(
            text: text,
            notes: _notesCtrl.text.trim(),
            dueDate: _dueDate,
            clearDueDate: _dueDate == null,
            reminderAt: reminderAt,
            clearReminderAt: !_setReminder,
            priority: _priority,
            category: _category,
          ),
        );
      } else {
        await _todoController.addTodoAndSync(
          text: text,
          notes: _notesCtrl.text.trim(),
          dueDate: _dueDate,
          reminderAt: reminderAt,
          priority: _priority,
          category: _category,
        );
      }

      if (mounted) {
        Get.back();
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));

    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _bgColor,
        title: Text(_isEditing ? 'Edit Task' : 'New Task'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: _primaryPurple.withValues(alpha: 0.06),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _textCtrl,
                          autofocus: !_isEditing,
                          decoration: const InputDecoration(
                            labelText: 'Task Title *',
                            hintText: 'What do you want to do?',
                            border: OutlineInputBorder(),
                          ),
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _notesCtrl,
                          maxLines: 3,
                          minLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Notes (Optional)',
                            hintText: 'Add context or checklist details',
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Priority',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: TodoPriority.values.map((p) {
                            final selected = _priority == p;
                            return ChoiceChip(
                              label: Text(p.label),
                              selected: selected,
                              onSelected: (_) => setState(() => _priority = p),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Category',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: Todo.defaultCategories.map((c) {
                            return ChoiceChip(
                              label: Text(c),
                              selected: _category == c,
                              onSelected: (_) => setState(() => _category = c),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Due Date',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.today, size: 16),
                              label: const Text('Today'),
                              onPressed: () => setState(() => _dueDate = today),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.event, size: 16),
                              label: const Text('Tomorrow'),
                              onPressed: () =>
                                  setState(() => _dueDate = tomorrow),
                            ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _dueDate ?? today,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100),
                                );
                                if (picked != null) {
                                  setState(() => _dueDate = picked);
                                }
                              },
                              icon: const Icon(Icons.calendar_month, size: 18),
                              label: Text(
                                _dueDate == null
                                    ? 'Pick Date'
                                    : _formatDate(_dueDate!),
                              ),
                            ),
                            if (_dueDate != null)
                              IconButton(
                                tooltip: 'Clear due date',
                                onPressed: () =>
                                    setState(() => _dueDate = null),
                                icon: const Icon(Icons.clear),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(
                            Icons.notifications_active_outlined,
                            color: _primaryPurple,
                          ),
                          title: const Text(
                            'Set Reminder',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: const Text(
                            'Schedule an offline local notification',
                            style: TextStyle(fontSize: 12.5),
                          ),
                          value: _setReminder,
                          activeThumbColor: _primaryPurple,
                          onChanged: _isSaving ? null : _toggleReminder,
                        ),
                        if (_setReminder) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const ValueKey(
                                    'task_reminder_date_button',
                                  ),
                                  onPressed: _isSaving
                                      ? null
                                      : _pickReminderDate,
                                  icon: const Icon(
                                    Icons.calendar_today,
                                    size: 17,
                                  ),
                                  label: Text(
                                    _reminderDate == null
                                        ? 'Reminder Date'
                                        : _formatDate(_reminderDate!),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const ValueKey(
                                    'task_reminder_time_button',
                                  ),
                                  onPressed: _isSaving
                                      ? null
                                      : _pickReminderTime,
                                  icon: const Icon(Icons.access_time, size: 17),
                                  label: Text(
                                    _reminderTime == null
                                        ? 'Reminder Time'
                                        : _reminderTime!.format(context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_reminderError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _reminderError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _isSaving ? null : () => Get.back(),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _isSaving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: _primaryPurple,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: Text(_isEditing ? 'Save Changes' : 'Add Task'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
