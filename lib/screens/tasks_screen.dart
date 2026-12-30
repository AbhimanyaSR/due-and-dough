import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/todo_model.dart';
// TEMPORARILY DISABLED – PROFILE SECTION
// import 'package:todo_app/screens/profile/profile_screen.dart';
import 'package:todo_app/screens/todo_screen.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  static const Color _bgColor = Color(0xFFF6F4FB);
  static const Color _primaryPurple = Color(0xFF6C4CE0);
  static const Color _softPurple = Color(0xFFEDE8FA);
  static const Color _inkColor = Color(0xFF1E1B2E);

  bool _showCompleted = true;

  TodoController get _controller => Get.isRegistered<TodoController>()
      ? Get.find<TodoController>()
      : Get.put(TodoController());

  String _formatHeaderDate(DateTime date) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String _formatDueLabel(Todo todo, TodoController controller) {
    if (todo.dueDate == null) return 'No due date';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final due = DateTime(
      todo.dueDate!.year,
      todo.dueDate!.month,
      todo.dueDate!.day,
    );
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    if (due == today) return 'Today';
    if (due == tomorrow) return 'Tomorrow';
    final formatted = '${months[due.month - 1]} ${due.day}';
    if (controller.isOverdue(todo, now)) {
      return 'Overdue • $formatted';
    }
    return formatted;
  }

  String _formatReminderLabel(DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day}/${dt.month} • $hour:$minute $period';
  }

  Color _priorityColor(TodoPriority priority) {
    switch (priority) {
      case TodoPriority.high:
        return const Color(0xFFE5484D);
      case TodoPriority.medium:
        return _primaryPurple;
      case TodoPriority.low:
        return const Color(0xFF0E9F6E);
    }
  }

  void _deleteWithUndo(TodoController controller, Todo todo) {
    final index = controller.indexOfTodo(todo);
    if (index == -1) return;
    final removed = controller.removeTodo(todo);
    if (removed == null) return;

    Get.snackbar(
      'Task Removed',
      'The task "${removed.text}" was removed.',
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.all(14),
      mainButton: TextButton(
        onPressed: () {
          controller.insertTodoAt(index, removed);
          if (Get.isSnackbarOpen) Get.back();
        },
        child: const Text('Undo'),
      ),
    );
  }

  Future<void> _openTaskSettingsSheet(
    BuildContext context,
    TodoController controller,
  ) async {
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheetCtx) => Obx(() {
        final total = controller.totalCount;
        final done = controller.completedCount;
        final pending = controller.pendingCount;
        final pct = (controller.completionRate * 100).round();

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Task Overview & Preferences',
                  style: Theme.of(sheetCtx).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: _inkColor,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _bgColor,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _miniStat('Total', '$total'),
                      _miniStat('Done', '$done'),
                      _miniStat('Pending', '$pending'),
                      _miniStat('Rate', '$pct%'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show Completed Tasks section'),
                  value: _showCompleted,
                  activeThumbColor: _primaryPurple,
                  onChanged: (v) {
                    setState(() => _showCompleted = v);
                    Navigator.of(sheetCtx).pop();
                  },
                ),
                if (done > 0) ...[
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: () {
                      controller.clearCompleted();
                      Navigator.of(sheetCtx).pop();
                    },
                    icon: const Icon(Icons.cleaning_services_outlined),
                    label: Text('Clear Completed ($done)'),
                  ),
                ],
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _miniStat(String label, String value) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: _primaryPurple,
        ),
      ),
      const SizedBox(height: 2),
      Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    return ColoredBox(
      color: _bgColor,
      child: SafeArea(
        child: Obx(() {
          final todays = controller.todaysTasks;
          final upcoming = controller.upcomingTasks;
          final completed = controller.completedTasks;
          final total = controller.totalCount;
          final doneCount = controller.completedCount;
          final pendingCount = controller.pendingCount;
          final rate = controller.completionRate;

          return LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth > 640
                  ? 28.0
                  : 18.0;
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      16,
                      horizontalPadding,
                      96,
                    ),
                    children: [
                      _buildHeader(context, controller),
                      const SizedBox(height: 18),
                      _buildProductivitySummary(
                        total: total,
                        completed: doneCount,
                        pending: pendingCount,
                        rate: rate,
                      ),
                      const SizedBox(height: 22),
                      if (total == 0)
                        _buildEmptyWorkspace()
                      else ...[
                        _buildSectionHeader(
                          title: "Today's Tasks",
                          count: todays.length,
                          icon: Icons.wb_sunny_outlined,
                        ),
                        const SizedBox(height: 10),
                        if (todays.isEmpty)
                          _buildEmptySectionCard(
                            "No pending tasks for today. You're all caught up!",
                          )
                        else
                          ...todays.map(
                            (t) => _buildTaskCard(context, controller, t),
                          ),
                        const SizedBox(height: 20),
                        _buildSectionHeader(
                          title: 'Upcoming Tasks',
                          count: upcoming.length,
                          icon: Icons.upcoming_outlined,
                        ),
                        const SizedBox(height: 10),
                        if (upcoming.isEmpty)
                          _buildEmptySectionCard(
                            'No upcoming scheduled tasks yet.',
                          )
                        else
                          ...upcoming.map(
                            (t) => _buildTaskCard(context, controller, t),
                          ),
                        const SizedBox(height: 20),
                        _buildSectionHeader(
                          title: 'Completed Tasks',
                          count: completed.length,
                          icon: Icons.task_alt_outlined,
                          trailing: completed.isNotEmpty
                              ? TextButton(
                                  onPressed: () => setState(
                                    () => _showCompleted = !_showCompleted,
                                  ),
                                  child: Text(_showCompleted ? 'Hide' : 'Show'),
                                )
                              : null,
                        ),
                        const SizedBox(height: 10),
                        if (!_showCompleted && completed.isNotEmpty)
                          _buildEmptySectionCard(
                            '${completed.length} completed task(s) hidden.',
                          )
                        else if (completed.isEmpty)
                          _buildEmptySectionCard(
                            'Complete a task to see it celebrated here.',
                          )
                        else
                          ...completed.map(
                            (t) => _buildTaskCard(context, controller, t),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        }),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, TodoController controller) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'My Tasks',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: _inkColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _formatHeaderDate(DateTime.now()),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
        // TEMPORARILY DISABLED – PROFILE SECTION
        // Material(
        //   color: Colors.white,
        //   elevation: 0,
        //   shape: RoundedRectangleBorder(
        //     borderRadius: BorderRadius.circular(14),
        //     side: BorderSide(color: _primaryPurple.withValues(alpha: 0.14)),
        //   ),
        //   child: InkWell(
        //     borderRadius: BorderRadius.circular(14),
        //     onTap: () => Get.to(() => const ProfileScreen()),
        //     child: const Padding(
        //       padding: EdgeInsets.all(11),
        //       child: Icon(
        //         Icons.person_outline,
        //         color: _primaryPurple,
        //         size: 22,
        //       ),
        //     ),
        //   ),
        // ),
        // const SizedBox(width: 8),
        Material(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: _primaryPurple.withValues(alpha: 0.14)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openTaskSettingsSheet(context, controller),
            child: const Padding(
              padding: EdgeInsets.all(11),
              child: Icon(Icons.tune_rounded, color: _primaryPurple, size: 22),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProductivitySummary({
    required int total,
    required int completed,
    required int pending,
    required double rate,
  }) {
    final percent = (rate * 100).round();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _primaryPurple.withValues(alpha: 0.1)),
        boxShadow: [
          BoxShadow(
            color: _primaryPurple.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Productivity Summary',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      total == 0
                          ? 'Ready to plan your day'
                          : '$completed of $total tasks completed',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _inkColor,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _softPurple,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$percent%',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: _primaryPurple,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: rate.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 8,
                backgroundColor: _softPurple,
                color: _primaryPurple,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _summaryPill(
                  label: 'Total',
                  value: '$total',
                  accent: _inkColor,
                  bg: const Color(0xFFF3F1F9),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _summaryPill(
                  label: 'Completed',
                  value: '$completed',
                  accent: const Color(0xFF0E9F6E),
                  bg: const Color(0xFFECFDF5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _summaryPill(
                  label: 'Pending',
                  value: '$pending',
                  accent: _primaryPurple,
                  bg: _softPurple,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryPill({
    required String label,
    required String value,
    required Color accent,
    required Color bg,
  }) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: accent,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.grey.shade700,
          ),
        ),
      ],
    ),
  );

  Widget _buildSectionHeader({
    required String title,
    required int count,
    required IconData icon,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: _primaryPurple),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _inkColor,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: _softPurple,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _primaryPurple,
            ),
          ),
        ),
        const Spacer(),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _buildEmptyWorkspace() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _primaryPurple.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: _softPurple,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_rounded,
              size: 34,
              color: _primaryPurple,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'No tasks yet',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _inkColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tap the Add Task button below to create your first task with priority and due date.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptySectionCard(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _primaryPurple.withValues(alpha: 0.07)),
      ),
      child: Text(
        message,
        style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
      ),
    );
  }

  Widget _buildTaskCard(
    BuildContext context,
    TodoController controller,
    Todo todo,
  ) {
    final priorityColor = _priorityColor(todo.priority);
    final overdue = controller.isOverdue(todo);
    final dueLabel = _formatDueLabel(todo, controller);
    final itemKey = todo.id.isNotEmpty
        ? '${todo.id}_${todo.done}'
        : '${todo.text}_${controller.indexOfTodo(todo)}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey(itemKey),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: const Color(0xFFFEE2E2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: Color(0xFFDC2626),
          ),
        ),
        onDismissed: (_) => _deleteWithUndo(controller, todo),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: todo.done ? 0.78 : 1.0,
          child: Material(
            color: todo.done ? const Color(0xFFFBFAFE) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                final idx = controller.indexOfTodo(todo);
                if (idx != -1) {
                  Get.to(() => TodoScreen(index: idx));
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: todo.done
                        ? Colors.grey.withValues(alpha: 0.14)
                        : _primaryPurple.withValues(alpha: 0.1),
                  ),
                  boxShadow: todo.done
                      ? null
                      : [
                          BoxShadow(
                            color: _primaryPurple.withValues(alpha: 0.05),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => controller.toggleTodo(todo),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: todo.done
                                ? _primaryPurple
                                : Colors.transparent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: todo.done
                                  ? _primaryPurple
                                  : _primaryPurple.withValues(alpha: 0.45),
                              width: 2,
                            ),
                          ),
                          child: todo.done
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 15,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            todo.text,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: todo.done
                                  ? Colors.grey.shade500
                                  : _inkColor,
                              decoration: todo.done
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          if (todo.notes.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              todo.notes,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _metaChip(
                                icon: Icons.calendar_today_outlined,
                                label: dueLabel,
                                textColor: overdue
                                    ? const Color(0xFFDC2626)
                                    : Colors.grey.shade700,
                                bgColor: overdue
                                    ? const Color(0xFFFEE2E2)
                                    : const Color(0xFFF3F2F7),
                              ),
                              _metaChip(
                                label: todo.category,
                                textColor: _primaryPurple,
                                bgColor: _softPurple,
                              ),
                              if (todo.reminderAt != null)
                                _metaChip(
                                  icon: Icons.notifications_active_outlined,
                                  label: _formatReminderLabel(todo.reminderAt!),
                                  textColor: todo.done
                                      ? Colors.grey.shade600
                                      : const Color(0xFFB45309),
                                  bgColor: todo.done
                                      ? const Color(0xFFF3F2F7)
                                      : const Color(0xFFFEF3C7),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: priorityColor.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: priorityColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      todo.priority.label,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: priorityColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete task',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _deleteWithUndo(controller, todo),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _metaChip({
    IconData? icon,
    required String label,
    required Color textColor,
    required Color bgColor,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: bgColor,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: textColor),
          const SizedBox(width: 4),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    ),
  );
}
