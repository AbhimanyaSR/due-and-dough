import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/money_to_receive_model.dart';

const List<String> _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String activeCurrencyCode([String? override]) {
  if (override != null && override.trim().isNotEmpty) {
    return override.trim().toUpperCase();
  }
  if (Get.isRegistered<AuthController>()) {
    return Get.find<AuthController>().currentCurrency.toUpperCase();
  }
  return 'INR';
}

String currencySymbol([String? currencyCode]) {
  switch (activeCurrencyCode(currencyCode)) {
    case 'USD':
      return '\$';
    case 'EUR':
      return '€';
    case 'GBP':
      return '£';
    case 'AED':
      return 'AED ';
    case 'SGD':
      return 'S\$';
    case 'CAD':
      return 'C\$';
    case 'AUD':
      return 'A\$';
    case 'INR':
    default:
      return '₹';
  }
}

String formatMoney(double value, {String? currencyCode}) {
  final sign = value < 0 ? '-' : '';
  final symbol = currencySymbol(currencyCode);
  return '$sign$symbol${value.abs().toStringAsFixed(2)}';
}

String formatMonthName(DateTime d) => '${_monthNames[d.month - 1]} ${d.year}';

String formatShortDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

Color borrowStatusColor(BorrowStatus status) {
  switch (status) {
    case BorrowStatus.pending:
      return Colors.orange.shade700;
    case BorrowStatus.partiallyPaid:
      return Colors.blue.shade700;
    case BorrowStatus.fullyPaid:
      return Colors.green.shade700;
  }
}

Color receiveStatusColor(ReceiveStatus status) {
  switch (status) {
    case ReceiveStatus.pending:
      return Colors.orange.shade700;
    case ReceiveStatus.partiallyReceived:
      return Colors.blue.shade700;
    case ReceiveStatus.fullyReceived:
      return Colors.green.shade700;
  }
}

/// Opens a month-wise history picker so users can jump to any previous month
/// without losing or altering any historical records.
Future<void> showMonthHistorySheet(
  BuildContext context, {
  required FinanceController financeController,
  required BorrowedMoneyController borrowedController,
  MoneyToReceiveController? receiveController,
}) async {
  final months = financeController.availableHistoryMonths(
    borrowedController,
    receiveController,
  );

  await showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetCtx).size.height * 0.65,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Monthly History',
                style: Theme.of(sheetCtx).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Select a month to inspect historical income, expenses, borrowed money, and money to receive.',
                style: Theme.of(
                  sheetCtx,
                ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: months.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final m = months[index];
                    final isSelected =
                        m.year == financeController.selectedMonth.value.year &&
                        m.month == financeController.selectedMonth.value.month;
                    final inc = financeController.receivedIncomeFor(
                      m,
                      receiveController,
                    );
                    final exp = financeController.normalExpensesFor(
                      m,
                      borrowedController,
                    );
                    final bor = borrowedController.borrowedFor(m);
                    final rep = borrowedController.repaymentsFor(m);
                    final lent = receiveController?.givenFor(m) ?? 0.0;
                    final lentRec = receiveController?.receivedFor(m) ?? 0.0;

                    final summaryParts = [
                      'In: ${formatMoney(inc)}',
                      'Exp: ${formatMoney(exp)}',
                      'Borrowed: ${formatMoney(bor)}',
                      'Repaid: ${formatMoney(rep)}',
                      if (receiveController != null) ...[
                        'Lent: ${formatMoney(lent)}',
                        'Rec: ${formatMoney(lentRec)}',
                      ],
                    ];

                    return ListTile(
                      selected: isSelected,
                      leading: Icon(
                        isSelected
                            ? Icons.calendar_month
                            : Icons.history_outlined,
                      ),
                      title: Text(
                        formatMonthName(m),
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(summaryParts.join(' • ')),
                      trailing: isSelected
                          ? const Icon(Icons.check_circle, color: Colors.green)
                          : const Icon(Icons.chevron_right),
                      onTap: () {
                        financeController.setMonth(m);
                        Navigator.of(sheetCtx).pop();
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
