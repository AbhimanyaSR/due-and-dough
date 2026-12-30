import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

class ReportsScreen extends StatelessWidget {
  ReportsScreen({super.key});

  final FinanceController financeController =
      Get.isRegistered<FinanceController>()
      ? Get.find<FinanceController>()
      : Get.put(FinanceController());

  final BorrowedMoneyController borrowedController =
      Get.isRegistered<BorrowedMoneyController>()
      ? Get.find<BorrowedMoneyController>()
      : Get.put(BorrowedMoneyController());

  final MoneyToReceiveController receiveController =
      Get.isRegistered<MoneyToReceiveController>()
      ? Get.find<MoneyToReceiveController>()
      : Get.put(MoneyToReceiveController());

  final BudgetController budgetController = Get.isRegistered<BudgetController>()
      ? Get.find<BudgetController>()
      : Get.put(BudgetController());

  final SavingsGoalController goalController =
      Get.isRegistered<SavingsGoalController>()
      ? Get.find<SavingsGoalController>()
      : Get.put(SavingsGoalController());

  final WalletController walletController = Get.isRegistered<WalletController>()
      ? Get.find<WalletController>()
      : Get.put(WalletController());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: AppBar(
        backgroundColor: MyLedgerTheme.bgColor,
        title: const Text('Reports'),
        actions: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: financeController.previousMonth,
            icon: const Icon(Icons.chevron_left),
          ),
          Obx(
            () => InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showMonthHistorySheet(
                context,
                financeController: financeController,
                borrowedController: borrowedController,
                receiveController: receiveController,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatMonthName(financeController.selectedMonth.value),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Icon(Icons.arrow_drop_down, size: 18),
                  ],
                ),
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
      body: Obx(() {
        final month = financeController.selectedMonth.value;
        final earnedIncome = financeController.incomeFor(month);
        final lentRepaid = receiveController.receivedFor(month);
        final totalIncome = financeController.receivedIncomeFor(
          month,
          receiveController,
        );
        final totalExpenses = financeController.normalExpensesFor(
          month,
          borrowedController,
        );
        final loanRepayments = borrowedController.repaymentsFor(month);
        final pendingBorrowed = borrowedController.pendingBorrowedAsOf(month);
        final netEarned = roundCurrency(totalIncome - totalExpenses);
        final cashBalance = financeController.cashBalanceWithTracking(
          month,
          walletController: walletController,
          borrowedController: borrowedController,
          receiveController: receiveController,
        );
        final savingsRate = totalIncome <= 0
            ? 0.0
            : ((totalIncome - totalExpenses) / totalIncome) * 100;

        // Normal expense category breakdown (excludes loan repayments)
        final monthExpenses = financeController.normalExpenseEntriesFor(
          month,
          borrowedController,
        );
        final byCategory = <String, double>{};
        for (final e in monthExpenses) {
          byCategory[e.category] = roundCurrency(
            (byCategory[e.category] ?? 0.0) + e.amount,
          );
        }
        final sortedCategories = byCategory.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        // 6-month trend ending at selected month
        final trendMonths = List<DateTime>.generate(
          6,
          (i) => DateTime(month.year, month.month - (5 - i)),
        );

        final budget = budgetController.budgetForMonth(month);
        final walletTotal = walletController.totalBalance;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatMonthName(month)} Cashflow Summary',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _metricRow(
                    'Earned Income',
                    formatMoney(earnedIncome),
                    Colors.green.shade700,
                  ),
                  _metricRow(
                    'Lent Repayments Received',
                    formatMoney(lentRepaid),
                    Colors.teal.shade700,
                  ),
                  _metricRow(
                    'Normal Expenses',
                    formatMoney(totalExpenses),
                    Colors.red.shade700,
                  ),
                  _metricRow(
                    'Loan Repayments',
                    formatMoney(loanRepayments),
                    Colors.orange.shade800,
                  ),
                  const Divider(height: 16),
                  _metricRow(
                    'Monthly Net Surplus',
                    formatMoney(netEarned),
                    netEarned >= 0
                        ? Colors.green.shade700
                        : Colors.red.shade700,
                  ),
                  _metricRow(
                    'Savings Rate',
                    '${savingsRate.toStringAsFixed(1)}%',
                    MyLedgerTheme.primaryPurple,
                  ),
                  _metricRow(
                    'Cash Balance',
                    formatMoney(cashBalance),
                    cashBalance >= 0
                        ? Colors.green.shade700
                        : Colors.red.shade700,
                  ),
                  _metricRow(
                    'Pending Debt (Tracked Separately)',
                    formatMoney(pendingBorrowed),
                    Colors.orange.shade800,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Expense Breakdown by Category',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (sortedCategories.isEmpty)
                    const Text(
                      'No expenses recorded for this month.',
                      style: TextStyle(color: Colors.grey),
                    )
                  else
                    ...sortedCategories.map((entry) {
                      final share = totalExpenses <= 0
                          ? 0.0
                          : (entry.value / totalExpenses).clamp(0.0, 1.0);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  entry.key,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${formatMoney(entry.value)} (${(share * 100).toStringAsFixed(0)}%)',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: MyLedgerTheme.darkPurple,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: share,
                                minHeight: 7,
                                backgroundColor: MyLedgerTheme.softLavender,
                                color: MyLedgerTheme.primaryPurple,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '6-Month Cashflow Trend',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...trendMonths.map((m) {
                    final inc = financeController.receivedIncomeFor(
                      m,
                      receiveController,
                    );
                    final exp = financeController.normalExpensesFor(
                      m,
                      borrowedController,
                    );
                    final net = roundCurrency(inc - exp);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(
                              formatMonthName(m),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '+${formatMoney(inc)} / -${formatMoney(exp)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: MyLedgerTheme.subtitleInk,
                              ),
                            ),
                          ),
                          Text(
                            formatMoney(net),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: net >= 0
                                  ? Colors.green.shade700
                                  : Colors.red.shade700,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Wallets, Budgets, Savings & Debt Overview',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _metricRow(
                    'Total Across Wallets (${walletController.wallets.length})',
                    formatMoney(walletTotal),
                    MyLedgerTheme.darkPurple,
                  ),
                  if (budget != null && budget.monthlyBudgetLimit > 0)
                    _metricRow(
                      'Budget Remaining (${formatMonthName(month)})',
                      formatMoney(
                        budgetController.remainingBudgetFor(
                          month,
                          financeController,
                        ),
                      ),
                      budgetController.remainingBudgetFor(
                                month,
                                financeController,
                              ) >=
                              0
                          ? Colors.green.shade700
                          : Colors.red.shade700,
                    ),
                  _metricRow(
                    'Savings Goals Progress',
                    '${formatMoney(goalController.totalSaved)} / ${formatMoney(goalController.totalTarget)}',
                    MyLedgerTheme.primaryPurple,
                  ),
                  const Divider(height: 16),
                  _metricRow(
                    'Overall Borrowed Pending',
                    formatMoney(borrowedController.totalPendingOverall()),
                    Colors.orange.shade800,
                  ),
                  _metricRow(
                    'Overall To Receive Pending',
                    formatMoney(receiveController.totalPendingOverall()),
                    Colors.teal.shade700,
                  ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.06),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: child,
  );

  Widget _metricRow(String label, String value, Color valueColor) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              color: MyLedgerTheme.subtitleInk,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}
