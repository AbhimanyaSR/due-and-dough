import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/screens/money_to_receive_detail_screen.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/money_to_receive_sheets.dart';

class MoneyToReceiveScreen extends StatefulWidget {
  const MoneyToReceiveScreen({super.key});

  @override
  State<MoneyToReceiveScreen> createState() => _MoneyToReceiveScreenState();
}

class _MoneyToReceiveScreenState extends State<MoneyToReceiveScreen> {
  ReceiveStatus? _statusFilter;

  FinanceController get _financeController =>
      Get.isRegistered<FinanceController>()
      ? Get.find<FinanceController>()
      : Get.put(FinanceController());

  BorrowedMoneyController get _borrowedController =>
      Get.isRegistered<BorrowedMoneyController>()
      ? Get.find<BorrowedMoneyController>()
      : Get.put(BorrowedMoneyController());

  MoneyToReceiveController get _controller =>
      Get.isRegistered<MoneyToReceiveController>()
      ? Get.find<MoneyToReceiveController>()
      : Get.put(MoneyToReceiveController());

  @override
  Widget build(BuildContext context) {
    final financeController = _financeController;
    final borrowedController = _borrowedController;
    final controller = _controller;

    return Obx(() {
      final month = financeController.selectedMonth.value;
      final monthAll = controller.entriesForMonth(month);
      final filtered = controller.entriesForMonth(
        month,
        statusFilter: _statusFilter,
      );
      final priorPending = _statusFilter == ReceiveStatus.fullyReceived
          ? const <MoneyToReceiveEntry>[]
          : controller.outstandingPriorEntries(month).where((e) {
              if (_statusFilter == null) return true;
              return e.status == _statusFilter;
            }).toList();

      final monthGiven = controller.givenFor(month);
      final monthReceived = controller.receivedFor(month);
      final monthLoansPending = controller.pendingForMonthLoans(month);
      final totalPendingAsOfMonth = controller.pendingToReceiveAsOf(month);
      final totalGivenAll = controller.totalGivenOverall();
      final totalReceivedAll = controller.totalReceivedOverall();

      return Scaffold(
        appBar: AppBar(
          title: const Text('Money to Receive'),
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
                borrowedController: borrowedController,
                receiveController: controller,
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
          onPressed: () => showMoneyToReceiveFormSheet(
            context,
            controller: controller,
            defaultMonth: month,
          ),
          icon: const Icon(Icons.add),
          label: const Text('Lend Money'),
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
                      '${formatMonthName(month)} Lent Summary',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _summaryStat(
                            'Given (Month)',
                            formatMoney(monthGiven),
                            Colors.indigo.shade700,
                          ),
                        ),
                        Expanded(
                          child: _summaryStat(
                            'Received (Month)',
                            formatMoney(monthReceived),
                            Colors.green.shade700,
                          ),
                        ),
                        Expanded(
                          child: _summaryStat(
                            'Pending',
                            formatMoney(totalPendingAsOfMonth),
                            Colors.teal.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Overall Given: ${formatMoney(totalGivenAll)} • Overall Received: ${formatMoney(totalReceivedAll)}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey.shade700,
                      ),
                    ),
                    if ((totalPendingAsOfMonth - monthLoansPending).abs() >
                        0.01) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Pending from ${formatMonthName(month)} loans: ${formatMoney(monthLoansPending)} • Total pending up to ${formatMonthName(month)}: ${formatMoney(totalPendingAsOfMonth)}',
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
                    label: 'All (${monthAll.length})',
                    selected: _statusFilter == null,
                    onSelected: () => setState(() => _statusFilter = null),
                  ),
                  const SizedBox(width: 8),
                  ...ReceiveStatus.values.map((status) {
                    final count = monthAll
                        .where((e) => e.status == status)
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
              'Records for ${formatMonthName(month)} (${filtered.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (filtered.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    monthAll.isEmpty
                        ? 'No lent money recorded for ${formatMonthName(month)}. Tap "Lend Money" to add one.'
                        : 'No records match the selected status filter.',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              ...filtered.map(
                (entry) => _receivableCard(context, controller, entry),
              ),
            if (priorPending.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Outstanding from Previous Months (${priorPending.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              ...priorPending.map(
                (entry) => _receivableCard(context, controller, entry),
              ),
            ],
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

  Widget _receivableCard(
    BuildContext context,
    MoneyToReceiveController controller,
    MoneyToReceiveEntry entry,
  ) {
    final statusColor = receiveStatusColor(entry.status);
    final overdue = entry.isOverdue();

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () =>
            Get.to(() => MoneyToReceiveDetailScreen(entryId: entry.id)),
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
                    child: Icon(
                      Icons.call_received_outlined,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.personName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          entry.expectedReturnDate != null
                              ? 'Given ${formatShortDate(entry.givenDate)} • Return ${formatShortDate(entry.expectedReturnDate!)}'
                              : 'Given ${formatShortDate(entry.givenDate)}',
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
                          entry.status.label,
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
              if (entry.notes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  entry.notes,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                ),
              ],
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: entry.progress,
                  minHeight: 6,
                  color: statusColor,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Given: ${formatMoney(entry.amount)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Received: ${formatMoney(entry.totalReceived)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.green.shade700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Pending: ${formatMoney(entry.pendingAmount)}',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: entry.pendingAmount <= 0
                            ? Colors.green.shade700
                            : Colors.teal.shade700,
                      ),
                    ),
                  ),
                ],
              ),
              if (entry.pendingAmount > 0) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () => showReceivePaymentFormSheet(
                        context,
                        controller: controller,
                        entry: entry,
                      ),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Receive Payment'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
