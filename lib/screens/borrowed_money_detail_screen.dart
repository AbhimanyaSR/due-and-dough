import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/widgets/borrowed_money_sheets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

class BorrowedMoneyDetailScreen extends StatelessWidget {
  final String entryId;

  const BorrowedMoneyDetailScreen({super.key, required this.entryId});

  BorrowedMoneyController get _controller =>
      Get.isRegistered<BorrowedMoneyController>()
      ? Get.find<BorrowedMoneyController>()
      : Get.put(BorrowedMoneyController());

  Future<void> _confirmDeleteEntry(
    BuildContext context,
    BorrowedMoneyEntry entry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete borrowed record?'),
        content: Text(
          'This will permanently remove the record from ${entry.personName} and all of its repayment history.',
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
      _controller.deleteBorrowed(entry.id);
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _confirmDeleteRepayment(
    BuildContext context,
    BorrowedMoneyEntry entry,
    RepaymentEntry repayment,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete repayment?'),
        content: Text(
          'Remove repayment of ${formatMoney(repayment.amount)} on ${formatShortDate(repayment.date)}? Pending balance will update automatically.',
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
      _controller.deleteRepayment(
        borrowId: entry.id,
        repaymentId: repayment.id,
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
          appBar: AppBar(title: const Text('Borrowed Details')),
          body: const Center(
            child: Text('This record is no longer available.'),
          ),
        );
      }

      final statusColor = borrowStatusColor(entry.status);
      final overdue = entry.isOverdue();

      return Scaffold(
        appBar: AppBar(
          title: Text(entry.personName),
          actions: [
            IconButton(
              tooltip: 'Edit',
              onPressed: () => showBorrowedMoneyFormSheet(
                context,
                controller: controller,
                defaultMonth: entry.borrowedDate,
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
                      formatMoney(entry.remainingAmount),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                        color: entry.remainingAmount <= 0
                            ? Colors.green.shade700
                            : Colors.orange.shade800,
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
                            'Borrowed',
                            formatMoney(entry.amount),
                            Colors.deepPurple,
                          ),
                        ),
                        Expanded(
                          child: _metricColumn(
                            'Repaid',
                            formatMoney(entry.totalRepaid),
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
            if (entry.remainingAmount > 0)
              FilledButton.icon(
                onPressed: () => showRepaymentFormSheet(
                  context,
                  controller: controller,
                  entry: entry,
                ),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Record Repayment'),
              ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Loan Details',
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
                      'Borrowed Date',
                      formatShortDate(entry.borrowedDate),
                    ),
                    _detailRow(
                      Icons.event_outlined,
                      'Due Date',
                      entry.dueDate != null
                          ? formatShortDate(entry.dueDate!)
                          : 'No due date',
                    ),
                    _detailRow(
                      Icons.folder_outlined,
                      'Month',
                      formatMonthName(entry.borrowedDate),
                    ),
                    if (entry.description.isNotEmpty)
                      _detailRow(
                        Icons.notes_outlined,
                        'Notes',
                        entry.description,
                      ),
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
                    'No repayments recorded yet.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              ...entry.repayments.map((r) {
                final walletLabel = Get.isRegistered<WalletController>()
                    ? Get.find<WalletController>().resolveWalletName(
                        r.walletId,
                        r.walletName,
                      )
                    : (r.walletName ?? '');
                final subtitleParts = <String>[
                  formatShortDate(r.date),
                  if (walletLabel.isNotEmpty) walletLabel,
                  if (r.note.isNotEmpty) r.note,
                ];
                return Card(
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
                    subtitle: Text(subtitleParts.join(' • ')),
                    trailing: IconButton(
                      tooltip: 'Delete repayment',
                      onPressed: () =>
                          _confirmDeleteRepayment(context, entry, r),
                      icon: const Icon(Icons.delete_outline, size: 20),
                    ),
                  ),
                );
              }),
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
          width: 110,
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
