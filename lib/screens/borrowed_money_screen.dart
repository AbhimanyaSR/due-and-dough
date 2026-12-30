import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/screens/borrowed_money_detail_screen.dart';
import 'package:todo_app/widgets/borrowed_money_sheets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

class BorrowedMoneyScreen extends StatefulWidget {
  const BorrowedMoneyScreen({super.key});

  @override
  State<BorrowedMoneyScreen> createState() => _BorrowedMoneyScreenState();
}

class _BorrowedMoneyScreenState extends State<BorrowedMoneyScreen> {
  BorrowStatus? _statusFilter;

  FinanceController get _financeController =>
      Get.isRegistered<FinanceController>()
      ? Get.find<FinanceController>()
      : Get.put(FinanceController());

  BorrowedMoneyController get _controller =>
      Get.isRegistered<BorrowedMoneyController>()
      ? Get.find<BorrowedMoneyController>()
      : Get.put(BorrowedMoneyController());

  @override
  Widget build(BuildContext context) {
    final financeController = _financeController;
    final controller = _controller;

    return Obx(() {
      final month = financeController.selectedMonth.value;
      final allGroups = controller.groupedEntriesForMonthView(month);
      final filteredGroups = controller.groupedEntriesForMonthView(
        month,
        statusFilter: _statusFilter,
      );

      final monthBorrowed = controller.borrowedFor(month);
      final monthRepaid = controller.repaymentsFor(month);
      final monthLoansPending = controller.pendingForMonthLoans(month);
      final totalPendingAll = controller.pendingBorrowedAsOf(month);

      return Scaffold(
        appBar: AppBar(
          title: const Text('Borrowed '),
          actions: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: financeController.previousMonth,
              icon: const Icon(Icons.chevron_left),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showMonthHistorySheet(
                context,
                financeController: financeController,
                borrowedController: controller,
                receiveController: Get.isRegistered<MoneyToReceiveController>()
                    ? Get.find<MoneyToReceiveController>()
                    : null,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatMonthName(month),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.arrow_drop_down, size: 18),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: financeController.nextMonth,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => showBorrowedMoneyFormSheet(
            context,
            controller: controller,
            defaultMonth: month,
          ),
          icon: const Icon(Icons.add),
          label: const Text('Borrow Money'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${formatMonthName(month)} Borrowed Summary',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _summaryStat(
                            'Borrowed',
                            formatMoney(monthBorrowed),
                            Colors.deepPurple,
                          ),
                        ),
                        Expanded(
                          child: _summaryStat(
                            'Repaid (Month)',
                            formatMoney(monthRepaid),
                            Colors.green.shade700,
                          ),
                        ),
                        Expanded(
                          child: _summaryStat(
                            'Pending',
                            formatMoney(totalPendingAll),
                            Colors.orange.shade800,
                          ),
                        ),
                      ],
                    ),
                    if ((totalPendingAll - monthLoansPending).abs() > 0.01) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Pending from ${formatMonthName(month)} loans: ${formatMoney(monthLoansPending)} • Total pending (all months up to ${formatMonthName(month)}): ${formatMoney(totalPendingAll)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip(
                    label: 'All (${allGroups.length})',
                    selected: _statusFilter == null,
                    onSelected: () => setState(() => _statusFilter = null),
                  ),
                  const SizedBox(width: 8),
                  ...BorrowStatus.values.map((status) {
                    final count = allGroups
                        .where((g) => g.status == status)
                        .length;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _filterChip(
                        label: '${status.label} ($count)',
                        selected: _statusFilter == status,
                        onSelected: () => setState(() {
                          _statusFilter = _statusFilter == status
                              ? null
                              : status;
                        }),
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Lenders for ${formatMonthName(month)} (${filteredGroups.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (filteredGroups.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    allGroups.isEmpty
                        ? 'No borrowed money recorded for ${formatMonthName(month)}. Tap "Borrow Money" to add one.'
                        : 'No lenders match the selected status filter.',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              ...filteredGroups.map(
                (group) =>
                    _borrowedGroupCard(context, controller, group, month),
              ),
          ],
        ),
      );
    });
  }

  Widget _summaryStat(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ),
    ],
  );

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onSelected(),
  );

  Widget _borrowedGroupCard(
    BuildContext context,
    BorrowedMoneyController controller,
    BorrowedPersonGroup group,
    DateTime month,
  ) {
    final statusColor = borrowStatusColor(group.status);
    final overdue = group.isOverdue();
    final history = group.transactionHistory;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () =>
            Get.to(() => BorrowedPersonDetailScreen(personKey: group.groupKey)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor: statusColor.withValues(alpha: 0.12),
                    child: Icon(Icons.handshake_outlined, color: statusColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.personName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${group.borrowingCount} ${group.borrowingCount == 1 ? 'borrowing' : 'borrowings'} • Latest ${formatShortDate(group.latestBorrowedDate)}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: overdue
                                    ? Colors.red.shade700
                                    : Colors.grey.shade700,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          group.status.label,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (overdue) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Overdue',
                          style: TextStyle(
                            color: Colors.red.shade700,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: group.progress,
                  minHeight: 6,
                  color: statusColor,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _groupMetric(
                      'Total Borrowed',
                      formatMoney(group.totalBorrowed),
                      Colors.deepPurple,
                    ),
                  ),
                  Expanded(
                    child: _groupMetric(
                      'Total Repaid',
                      formatMoney(group.totalRepaid),
                      Colors.green.shade700,
                    ),
                  ),
                  Expanded(
                    child: _groupMetric(
                      'Remaining Debt',
                      formatMoney(group.remainingDebt),
                      group.remainingDebt <= 0.009
                          ? Colors.green.shade700
                          : Colors.orange.shade800,
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.38),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Transaction History (${history.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...history.map((item) => _historyRow(context, item)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => showBorrowedMoneyFormSheet(
                      context,
                      controller: controller,
                      defaultMonth: month,
                      initialPersonName: group.personName,
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Borrow More'),
                  ),
                  if (group.remainingDebt > 0.009) ...[
                    const SizedBox(width: 4),
                    TextButton.icon(
                      onPressed: () => showGroupRepaymentFormSheet(
                        context,
                        controller: controller,
                        group: group,
                      ),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Repay'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _groupMetric(
    String label,
    String value,
    Color color, {
    bool alignEnd = false,
  }) => Column(
    crossAxisAlignment: alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
        child: Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    ],
  );

  Widget _historyRow(BuildContext context, BorrowedGroupHistoryItem item) {
    final isBorrow = item.type == BorrowedHistoryType.borrowed;
    final color = isBorrow ? Colors.deepPurple : Colors.green.shade700;
    final subtitleParts = <String>[
      if (isBorrow && item.dueDate != null)
        'Due ${formatShortDate(item.dueDate!)}',
      if (!isBorrow && item.walletName != null && item.walletName!.isNotEmpty)
        item.walletName!,
      if (item.note.isNotEmpty) item.note,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isBorrow ? Icons.south_west : Icons.check_circle_outline,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${isBorrow ? 'Borrowed' : 'Repaid'} • ${formatShortDate(item.date)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade900,
                  ),
                ),
                if (subtitleParts.isNotEmpty)
                  Text(
                    subtitleParts.join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${isBorrow ? '+' : '-'}${formatMoney(item.amount)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
