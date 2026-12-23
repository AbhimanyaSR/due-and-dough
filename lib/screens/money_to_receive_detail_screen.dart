import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/money_to_receive_sheets.dart';

class MoneyToReceiveDetailScreen extends StatelessWidget {
  final String entryId;

  const MoneyToReceiveDetailScreen({super.key, required this.entryId});

  MoneyToReceiveController get _controller =>
      Get.isRegistered<MoneyToReceiveController>()
      ? Get.find<MoneyToReceiveController>()
      : Get.put(MoneyToReceiveController());

  Future<void> _confirmDeleteEntry(
    BuildContext context,
    MoneyToReceiveEntry entry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete lent record?'),
        content: Text(
          'This will permanently remove the record for ${entry.personName} and all of its repayment history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _controller.deleteLent(entry.id);
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _confirmDeletePayment(
    BuildContext context,
    MoneyToReceiveEntry entry,
    ReceivedPaymentEntry payment,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete received payment?'),
        content: Text(
          'Remove payment of ${formatMoney(payment.amount)} on ${formatShortDate(payment.date)}? Pending balance will update automatically.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _controller.deleteReceivedPayment(
        receiveId: entry.id,
        paymentId: payment.id,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    return Obx(() {
      final entry = controller.findById(entryId);
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Money to Receive')),
          body: const Center(
            child: Text('This record is no longer available.'),
          ),
        );
      }

      final statusColor = receiveStatusColor(entry.status);
      final overdue = entry.isOverdue();

      return Scaffold(
        appBar: AppBar(
          title: Text(entry.personName),
          actions: [
            IconButton(
              tooltip: 'Edit',
              onPressed: () => showMoneyToReceiveFormSheet(
                context,
                controller: controller,
                defaultMonth: entry.givenDate,
                existing: entry,
              ),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Delete',
              onPressed: () => _confirmDeleteEntry(context, entry),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            entry.status.label,
                            style: TextStyle(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        if (overdue)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Overdue',
                              style: TextStyle(
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Remaining Pending Amount',
                      style: TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatMoney(entry.pendingAmount),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                        color: entry.pendingAmount <= 0
                            ? Colors.green.shade700
                            : Colors.teal.shade700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: entry.progress,
                        minHeight: 9,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _metricColumn(
                            'Given',
                            formatMoney(entry.amount),
                            Colors.indigo.shade700,
                          ),
                        ),
                        Expanded(
                          child: _metricColumn(
                            'Received',
                            formatMoney(entry.totalReceived),
                            Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (entry.pendingAmount > 0)
              FilledButton.icon(
                onPressed: () => showReceivePaymentFormSheet(
                  context,
                  controller: controller,
                  entry: entry,
                ),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Record Received Payment'),
              ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lent Details',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    _detailRow(
                      Icons.person_outline,
                      'Person',
                      entry.personName,
                    ),
                    _detailRow(
                      Icons.calendar_today_outlined,
                      'Given Date',
                      formatShortDate(entry.givenDate),
                    ),
                    _detailRow(
                      Icons.event_outlined,
                      'Expected Return',
                      entry.expectedReturnDate != null
                          ? formatShortDate(entry.expectedReturnDate!)
                          : 'No expected return date',
                    ),
                    _detailRow(
                      Icons.folder_outlined,
                      'Month',
                      formatMonthName(entry.givenDate),
                    ),
                    if (entry.notes.isNotEmpty)
                      _detailRow(Icons.notes_outlined, 'Notes', entry.notes),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Repayment History (${entry.repayments.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (entry.repayments.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No repayments received yet.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              ...entry.repayments.map(
                (r) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.green.withValues(alpha: 0.12),
                      child: Icon(
                        Icons.check_circle_outline,
                        color: Colors.green.shade700,
                      ),
                    ),
                    title: Text(
                      formatMoney(r.amount),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      r.note.isNotEmpty
                          ? '${formatShortDate(r.date)} • ${r.note}'
                          : formatShortDate(r.date),
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete payment',
                      onPressed: () => _confirmDeletePayment(context, entry, r),
                      icon: const Icon(Icons.delete_outline, size: 20),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget _metricColumn(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.grey)),
      const SizedBox(height: 4),
      Text(
        value,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    ],
  );

  Widget _detailRow(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey.shade700),
        const SizedBox(width: 10),
        SizedBox(
          width: 120,
          child: Text(label, style: TextStyle(color: Colors.grey.shade700)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}
