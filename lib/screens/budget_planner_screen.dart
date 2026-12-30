import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/onboarding_finance_sheets.dart';

class BudgetPlannerScreen extends StatelessWidget {
  BudgetPlannerScreen({super.key});

  final BudgetController budgetController = Get.isRegistered<BudgetController>()
      ? Get.find<BudgetController>()
      : Get.put(BudgetController());

  final FinanceController financeController =
      Get.isRegistered<FinanceController>()
      ? Get.find<FinanceController>()
      : Get.put(FinanceController());

  final BorrowedMoneyController borrowedController =
      Get.isRegistered<BorrowedMoneyController>()
      ? Get.find<BorrowedMoneyController>()
      : Get.put(BorrowedMoneyController());

  final MoneyToReceiveController? receiveController =
      Get.isRegistered<MoneyToReceiveController>()
      ? Get.find<MoneyToReceiveController>()
      : null;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final month = financeController.selectedMonth.value;
      final budget = budgetController.budgetForMonth(month);
      final latest = budgetController.latestBudget;

      final actualIncome = budgetController.actualIncomeFor(
        month,
        financeController,
        receiveController,
      );
      final actualSpent = budgetController.actualSpentFor(
        month,
        financeController,
        borrowedController,
      );

      final incomeTarget = budget?.monthlyIncomeTarget ?? 0.0;
      final budgetLimit = budget?.monthlyBudgetLimit ?? 0.0;
      final remaining = roundCurrency(budgetLimit - actualSpent);
      final usageRatio = budgetLimit <= 0
          ? 0.0
          : (actualSpent / budgetLimit).clamp(0.0, 1.0);
      final incomeRatio = incomeTarget <= 0
          ? 0.0
          : (actualIncome / incomeTarget).clamp(0.0, 1.0);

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

      final Color budgetBarColor;
      if (budgetLimit > 0 && actualSpent > budgetLimit) {
        budgetBarColor = Colors.red.shade600;
      } else if (usageRatio >= 0.75) {
        budgetBarColor = Colors.orange.shade700;
      } else {
        budgetBarColor = Colors.green.shade600;
      }

      return Scaffold(
        backgroundColor: MyLedgerTheme.bgColor,
        appBar: AppBar(
          backgroundColor: MyLedgerTheme.bgColor,
          title: const Text('Budget Planner'),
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
                receiveController: receiveController,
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
          heroTag: 'editBudgetFab',
          backgroundColor: MyLedgerTheme.primaryPurple,
          foregroundColor: Colors.white,
          onPressed: () => showBudgetFormSheet(
            context,
            controller: budgetController,
            month: month,
            existing: budget,
          ),
          icon: Icon(budget == null ? Icons.add : Icons.edit_outlined),
          label: Text(budget == null ? 'Set Budget' : 'Edit Budget'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
          children: [
            if (budgetController.isLoading.value)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: LinearProgressIndicator(),
              ),
            if (budgetController.errorMessage.value != null) ...[
              AuthStatusBanner(
                message: budgetController.errorMessage.value!,
                isError: true,
              ),
              const SizedBox(height: 12),
            ],
            if (budget == null || !budget.hasAnyTarget)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.pie_chart_outline,
                      size: 48,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No Budget Targets for ${formatMonthName(month)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: MyLedgerTheme.darkPurple,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Set a monthly income target and spending limit to track remaining budget against your actual expenses.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: MyLedgerTheme.subtitleInk,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: MyLedgerTheme.primaryPurple,
                          ),
                          onPressed: () => showBudgetFormSheet(
                            context,
                            controller: budgetController,
                            month: month,
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('Set Monthly Budget'),
                        ),
                        if (latest != null && latest.hasAnyTarget)
                          OutlinedButton.icon(
                            onPressed: () => budgetController.saveBudget(
                              month: month,
                              monthlyIncomeTarget: latest.monthlyIncomeTarget,
                              monthlyBudgetLimit: latest.monthlyBudgetLimit,
                              currency: latest.currency,
                            ),
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('Copy Latest Targets'),
                          ),
                      ],
                    ),
                  ],
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Monthly Spending Budget',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: MyLedgerTheme.darkPurple,
                              ),
                        ),
                        Text(
                          budgetLimit > 0
                              ? '${((actualSpent / budgetLimit) * 100).toStringAsFixed(0)}% used'
                              : 'No limit set',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: budgetBarColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: usageRatio,
                        minHeight: 10,
                        backgroundColor: MyLedgerTheme.softLavender,
                        color: budgetBarColor,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _metric(
                            'Budget Limit',
                            formatMoney(
                              budgetLimit,
                              currencyCode: budget.currency,
                            ),
                            MyLedgerTheme.darkPurple,
                          ),
                        ),
                        Expanded(
                          child: _metric(
                            'Actual Spent',
                            formatMoney(
                              actualSpent,
                              currencyCode: budget.currency,
                            ),
                            Colors.red.shade700,
                          ),
                        ),
                        Expanded(
                          child: _metric(
                            remaining < 0 ? 'Over Budget' : 'Remaining',
                            formatMoney(
                              remaining.abs(),
                              currencyCode: budget.currency,
                            ),
                            remaining < 0
                                ? Colors.red.shade700
                                : Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Monthly Income Target',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: MyLedgerTheme.darkPurple,
                              ),
                        ),
                        if (incomeTarget > 0)
                          Text(
                            '${((actualIncome / incomeTarget) * 100).toStringAsFixed(0)}% reached',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Colors.green.shade700,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: incomeRatio,
                        minHeight: 10,
                        backgroundColor: MyLedgerTheme.softLavender,
                        color: Colors.green.shade600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _metric(
                            'Income Target',
                            formatMoney(
                              incomeTarget,
                              currencyCode: budget.currency,
                            ),
                            MyLedgerTheme.darkPurple,
                          ),
                        ),
                        Expanded(
                          child: _metric(
                            'Actual Received',
                            formatMoney(
                              actualIncome,
                              currencyCode: budget.currency,
                            ),
                            Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Income target is an estimate for tracking progress and does not create fake income transactions.',
                      style: TextStyle(
                        fontSize: 12,
                        color: MyLedgerTheme.subtitleInk,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Category Spending (${formatMonthName(month)})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: MyLedgerTheme.darkPurple,
              ),
            ),
            const SizedBox(height: 8),
            if (sortedCategories.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Text(
                  'No expenses recorded for this month yet.',
                  style: TextStyle(color: MyLedgerTheme.subtitleInk),
                ),
              )
            else
              ...sortedCategories.map((entry) {
                final share = actualSpent <= 0
                    ? 0.0
                    : (entry.value / actualSpent).clamp(0.0, 1.0);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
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
                              formatMoney(entry.value),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: share,
                            minHeight: 6,
                            backgroundColor: MyLedgerTheme.softLavender,
                            color: MyLedgerTheme.primaryPurple,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      );
    });
  }

  Widget _metric(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: MyLedgerTheme.subtitleInk),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    ],
  );
}
