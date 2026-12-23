import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/models/reminder_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

class RemindersScreen extends StatelessWidget {
  RemindersScreen({super.key});

  final ReminderController reminderController =
      Get.isRegistered<ReminderController>()
      ? Get.find<ReminderController>()
      : Get.put(ReminderController());

  String _formatDateTime(DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '${formatShortDate(dt)} • $hour:$minute $period';
  }

  Future<void> _openFormSheet(
    BuildContext context, {
    LocalReminder? existing,
  }) async {
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    ReminderRelatedType relatedType =
        existing?.relatedType ?? ReminderRelatedType.general;
    DateTime remindAt =
        existing?.remindAt ?? DateTime.now().add(const Duration(hours: 2));
    final formKey = GlobalKey<FormState>();
    String? errorText;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isEdit ? 'Edit Reminder' : 'New Reminder',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (errorText != null) ...[
                    AuthStatusBanner(message: errorText!, isError: true),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reminder Title *',
                      hintText: 'e.g. Pay electricity bill, Follow up on loan',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter a title' : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<ReminderRelatedType>(
                    initialValue: relatedType,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      border: OutlineInputBorder(),
                    ),
                    items: ReminderRelatedType.values
                        .map(
                          (t) =>
                              DropdownMenuItem(value: t, child: Text(t.label)),
                        )
                        .toList(),
                    onChanged: (v) => setState(
                      () => relatedType = v ?? ReminderRelatedType.general,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: remindAt,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              setState(() {
                                remindAt = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  remindAt.hour,
                                  remindAt.minute,
                                );
                              });
                            }
                          },
                          icon: const Icon(Icons.calendar_today, size: 17),
                          label: Text(formatShortDate(remindAt)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: ctx,
                              initialTime: TimeOfDay.fromDateTime(remindAt),
                            );
                            if (picked != null) {
                              setState(() {
                                remindAt = DateTime(
                                  remindAt.year,
                                  remindAt.month,
                                  remindAt.day,
                                  picked.hour,
                                  picked.minute,
                                );
                              });
                            }
                          },
                          icon: const Icon(Icons.access_time, size: 17),
                          label: Text(
                            TimeOfDay.fromDateTime(remindAt).format(ctx),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes (Optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: MyLedgerTheme.primaryPurple,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      final String? err;
                      if (isEdit) {
                        err = await reminderController.updateReminder(
                          id: existing.id,
                          title: titleCtrl.text.trim(),
                          remindAt: remindAt,
                          notes: notesCtrl.text.trim(),
                          relatedType: relatedType,
                        );
                      } else {
                        err = await reminderController.addReminder(
                          title: titleCtrl.text.trim(),
                          remindAt: remindAt,
                          notes: notesCtrl.text.trim(),
                          relatedType: relatedType,
                        );
                      }
                      if (err != null) {
                        setState(() => errorText = err);
                        return;
                      }
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    child: Text(isEdit ? 'Save Changes' : 'Save Reminder'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: AppBar(
        backgroundColor: MyLedgerTheme.bgColor,
        title: const Text('Reminders'),
        actions: [
          Obx(() {
            final doneCount = reminderController.completedReminders.length;
            if (doneCount == 0) return const SizedBox.shrink();
            return TextButton(
              onPressed: reminderController.clearCompleted,
              child: const Text('Clear Done'),
            );
          }),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'addReminderFab',
        backgroundColor: MyLedgerTheme.primaryPurple,
        foregroundColor: Colors.white,
        onPressed: () => _openFormSheet(context),
        icon: const Icon(Icons.add_alarm),
        label: const Text('Add Reminder'),
      ),
      body: Obx(() {
        final overdue = reminderController.overdueReminders();
        final upcoming = reminderController.upcomingReminders();
        final completed = reminderController.completedReminders;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statTile(
                    'Overdue',
                    '${overdue.length}',
                    overdue.isNotEmpty
                        ? Colors.red.shade700
                        : MyLedgerTheme.darkPurple,
                  ),
                  _statTile(
                    'Upcoming',
                    '${upcoming.length}',
                    MyLedgerTheme.primaryPurple,
                  ),
                  _statTile(
                    'Completed',
                    '${completed.length}',
                    Colors.green.shade700,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (overdue.isEmpty && upcoming.isEmpty && completed.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.notifications_active_outlined,
                      size: 48,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No Reminders Yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: MyLedgerTheme.darkPurple,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Keep track of upcoming bill payments, loan due dates, and financial follow-ups offline.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: MyLedgerTheme.subtitleInk,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: MyLedgerTheme.primaryPurple,
                      ),
                      onPressed: () => _openFormSheet(context),
                      icon: const Icon(Icons.add_alarm),
                      label: const Text('Create Reminder'),
                    ),
                  ],
                ),
              ),
            if (overdue.isNotEmpty) ...[
              _sectionTitle('Overdue (${overdue.length})', Colors.red.shade700),
              ...overdue.map((r) => _reminderCard(context, r, isOverdue: true)),
              const SizedBox(height: 12),
            ],
            if (upcoming.isNotEmpty) ...[
              _sectionTitle(
                'Upcoming (${upcoming.length})',
                MyLedgerTheme.darkPurple,
              ),
              ...upcoming.map((r) => _reminderCard(context, r)),
              const SizedBox(height: 12),
            ],
            if (completed.isNotEmpty) ...[
              _sectionTitle(
                'Completed (${completed.length})',
                Colors.green.shade700,
              ),
              ...completed.map((r) => _reminderCard(context, r)),
            ],
          ],
        );
      }),
    );
  }

  Widget _statTile(String label, String value, Color color) => Column(
    children: [
      Text(
        value,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          color: MyLedgerTheme.subtitleInk,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );

  Widget _sectionTitle(String title, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color),
    ),
  );

  Widget _reminderCard(
    BuildContext context,
    LocalReminder reminder, {
    bool isOverdue = false,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: Checkbox(
          value: reminder.isDone,
          activeColor: MyLedgerTheme.primaryPurple,
          onChanged: (_) => reminderController.toggleDone(reminder.id),
        ),
        title: Text(
          reminder.title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            decoration: reminder.isDone ? TextDecoration.lineThrough : null,
            color: reminder.isDone ? Colors.grey : MyLedgerTheme.darkPurple,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              '${reminder.relatedType.label} • ${_formatDateTime(reminder.remindAt)}',
              style: TextStyle(
                fontSize: 12,
                color: isOverdue
                    ? Colors.red.shade700
                    : MyLedgerTheme.subtitleInk,
                fontWeight: isOverdue ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            if (reminder.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  reminder.notes,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Edit',
              onPressed: () => _openFormSheet(context, existing: reminder),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              tooltip: 'Delete',
              onPressed: () => reminderController.deleteReminder(reminder.id),
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: Colors.red.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
