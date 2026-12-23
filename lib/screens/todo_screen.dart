import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/todo_model.dart';

class TodoScreen extends StatefulWidget {
  final int? index;

  const TodoScreen({super.key, this.index});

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
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  String _formatDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

  void _save() {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      Get.snackbar('Error', 'Todo cannot be empty');
      return;
    }

    if (_isEditing) {
      final existing = _todoController.todos[widget.index!];
      _todoController.updateTodoAt(
        widget.index!,
        existing.copyWith(
          text: text,
          notes: _notesCtrl.text.trim(),
          dueDate: _dueDate,
          clearDueDate: _dueDate == null,
          priority: _priority,
          category: _category,
        ),
      );
    } else {
      _todoController.addTodo(
        text: text,
        notes: _notesCtrl.text.trim(),
        dueDate: _dueDate,
        priority: _priority,
        category: _category,
      );
    }

    Get.back();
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
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Get.back(),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _save,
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
