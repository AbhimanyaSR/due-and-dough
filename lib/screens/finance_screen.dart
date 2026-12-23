import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/screens/borrowed_money_detail_screen.dart';
import 'package:todo_app/screens/borrowed_money_screen.dart';
import 'package:todo_app/screens/budget_planner_screen.dart';
import 'package:todo_app/screens/money_to_receive_detail_screen.dart';
import 'package:todo_app/screens/money_to_receive_screen.dart';
import 'package:todo_app/screens/profile/profile_screen.dart';
import 'package:todo_app/screens/recurring_transactions_screen.dart';
import 'package:todo_app/screens/reminders_screen.dart';
import 'package:todo_app/screens/reports_screen.dart';
import 'package:todo_app/screens/savings_goals_screen.dart';
import 'package:todo_app/screens/wallets_screen.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/borrowed_money_sheets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/money_to_receive_sheets.dart';
import 'package:todo_app/widgets/onboarding_finance_sheets.dart';

class FinanceScreen extends StatelessWidget {
  final VoidCallback? onOpenBorrowedTab;
  final VoidCallback? onOpenReceiveTab;

  FinanceScreen({super.key, this.onOpenBorrowedTab, this.onOpenReceiveTab});

  final FinanceController controller = Get.isRegistered<FinanceController>()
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

  final WalletController walletController = Get.isRegistered<WalletController>()
      ? Get.find<WalletController>()
      : Get.put(WalletController());

  final BudgetController budgetController = Get.isRegistered<BudgetController>()
      ? Get.find<BudgetController>()
      : Get.put(BudgetController());

  final SavingsGoalController goalController =
      Get.isRegistered<SavingsGoalController>()
      ? Get.find<SavingsGoalController>()
      : Get.put(SavingsGoalController());

  final RecurringTransactionController recurringController =
      Get.isRegistered<RecurringTransactionController>()
      ? Get.find<RecurringTransactionController>()
      : Get.put(RecurringTransactionController());

  final ReminderController reminderController =
      Get.isRegistered<ReminderController>()
      ? Get.find<ReminderController>()
      : Get.put(ReminderController());

  Future<void> _addEntry(BuildContext context, {required bool income}) async {
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    String category = 'Food';
    final availableWallets = walletController.wallets.toList();
    String? selectedWalletId = walletController.primaryWallet?.id;
    final symbol = currencySymbol();
    final selectedMonth = controller.selectedMonth.value;
    final now = DateTime.now();
    DateTime date =
        (selectedMonth.year == now.year && selectedMonth.month == now.month)
        ? now
        : DateTime(selectedMonth.year, selectedMonth.month, 1);
    const categories = [
      'Food',
      'Travel',
      'Rent',
      'Shopping',
      'Bills',
      'Health',
      'Entertainment',
      'Other',
    ];
    final formKey = GlobalKey<FormState>();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    income ? 'Add income' : 'Add expense',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: income ? 'Income source' : 'Description',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount ($symbol)',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      return n == null || n <= 0
                          ? 'Enter a valid amount'
                          : null;
                    },
                  ),
                  if (!income) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                      ),
                      items: categories
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => category = v ?? 'Other'),
                    ),
                  ],
                  if (availableWallets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: selectedWalletId,
                      decoration: const InputDecoration(
                        labelText: 'Wallet / Account',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Unassigned (No wallet update)'),
                        ),
                        ...availableWallets.map(
                          (w) => DropdownMenuItem<String?>(
                            value: w.id,
                            child: Text(
                              '${w.name} (${formatMoney(w.currentBalance, currencyCode: w.currency)})',
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => selectedWalletId = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: date,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => date = picked);
                    },
                    icon: const Icon(Icons.calendar_today),
                    label: Text('Date: ${formatShortDate(date)}'),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () {
                      if (!formKey.currentState!.validate()) return;
                      final amount = double.parse(amountCtrl.text.trim());
                      final selectedWallet = walletController.findById(
                        selectedWalletId,
                      );
                      if (income) {
                        controller.addIncome(
                          title: titleCtrl.text.trim(),
                          amount: amount,
                          date: date,
                          walletId: selectedWallet?.id,
                          walletName: selectedWallet?.name,
                          walletController: walletController,
                        );
                      } else {
                        controller.addExpense(
                          title: titleCtrl.text.trim(),
                          category: category,
                          amount: amount,
                          date: date,
                          walletId: selectedWallet?.id,
                          walletName: selectedWallet?.name,
                          walletController: walletController,
                        );
                      }
                      Navigator.of(sheetContext).pop();
                    },
                    child: const Text('Save'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openBorrowedManager() {
    if (onOpenBorrowedTab != null) {
      onOpenBorrowedTab!();
    } else {
      Get.to(() => const BorrowedMoneyScreen());
    }
  }

  void _openReceiveManager() {
    if (onOpenReceiveTab != null) {
      onOpenReceiveTab!();
    } else {
      Get.to(() => const MoneyToReceiveScreen());
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final month = controller.selectedMonth.value;
    final earnedIncome = controller.incomeFor(month);
    final lentReceivedMonth = receiveController.receivedFor(month);
    final income = controller.receivedIncomeFor(month, receiveController);
    final spent = controller.expensesFor(month);
    final borrowedMonth = borrowedController.borrowedFor(month);
    final repaidMonth = borrowedController.repaymentsFor(month);
    final pendingBorrowed = borrowedController.pendingBorrowedAsOf(month);
    final lentMonth = receiveController.givenFor(month);
    final pendingToReceive = receiveController.pendingToReceiveAsOf(month);
    final overallToReceive = receiveController.totalPendingOverall();
    final cashBalance = controller.cashBalanceWithTracking(
      month,
      borrowedController: borrowedController,
      receiveController: receiveController,
    );
    final netAvailable = controller.netAvailableBalanceWithTracking(
      month,
      borrowedController: borrowedController,
      receiveController: receiveController,
    );

    final monthIncomes = controller.incomes
        .where((e) => controller.sameMonth(e.date, month))
        .toList();
    final monthLentRepayments = receiveController.receivedPaymentsForMonth(
      month,
    );
    final monthExpenses = controller.expenses
        .where((e) => controller.sameMonth(e.date, month))
        .toList();
    final monthBorrowed = borrowedController.entriesForMonth(month);
    final monthLent = receiveController.entriesForMonth(month);

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Finance'),
        actions: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: controller.previousMonth,
            icon: const Icon(Icons.chevron_left),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => showMonthHistorySheet(
              context,
              financeController: controller,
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
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            onPressed: controller.nextMonth,
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: 'Profile',
            onPressed: () => Get.to(() => const ProfileScreen()),
            icon: const Icon(Icons.account_circle_outlined),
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
                  const Text(
                    'Net Available Balance',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatMoney(netAvailable),
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      color: netAvailable < 0 ? Colors.red : Colors.green,
                    ),
                  ),
                  Text(
                    'After pending liabilities (${formatMoney(pendingBorrowed)})',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Remaining Cash Balance',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          formatMoney(cashBalance),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: cashBalance < 0
                                ? Colors.red
                                : Colors.blueGrey.shade800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _summary(
                          'Monthly Income',
                          income,
                          Colors.green.shade700,
                          subtitle: lentReceivedMonth > 0
                              ? 'Earned: ${formatMoney(earnedIncome)} + Repaid: ${formatMoney(lentReceivedMonth)}'
                              : null,
                        ),
                      ),
                      Expanded(
                        child: _summary(
                          'Monthly Expenses',
                          spent,
                          Colors.red.shade700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _summary(
                          'Borrowed Money',
                          borrowedMonth,
                          Colors.deepPurple,
                          subtitle: 'Separate from income',
                        ),
                      ),
                      Expanded(
                        child: _summary(
                          'Pending Repayment',
                          pendingBorrowed,
                          Colors.orange.shade800,
                          subtitle:
                              'Repaid this month: ${formatMoney(repaidMonth)}',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _summary(
                          'Outstanding to Receive',
                          pendingToReceive,
                          Colors.teal.shade700,
                          subtitle:
                              (overallToReceive - pendingToReceive).abs() > 0.01
                              ? 'Overall pending: ${formatMoney(overallToReceive)}'
                              : 'Given this month: ${formatMoney(lentMonth)}',
                        ),
                      ),
                      Expanded(
                        child: _summary(
                          'Lent Repaid (Month)',
                          lentReceivedMonth,
                          Colors.indigo.shade700,
                          subtitle: lentReceivedMonth > 0
                              ? 'Counted in monthly income'
                              : 'Only repaid amounts count',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: income <= 0 ? 0 : (spent / income).clamp(0.0, 1.0),
                      minHeight: 9,
                      color: Colors.orange,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    income <= 0
                        ? 'Add earned income to track your spending ratio.'
                        : '${(((income - spent) / income) * 100).toStringAsFixed(1)}% of received income unspent',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _addEntry(context, income: true),
                  icon: const Icon(Icons.add),
                  label: const Text('Add income'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addEntry(context, income: false),
                  icon: const Icon(Icons.remove),
                  label: const Text('Add expense'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showBorrowedMoneyFormSheet(
                    context,
                    controller: borrowedController,
                    defaultMonth: month,
                  ),
                  icon: const Icon(Icons.handshake_outlined),
                  label: const Text('Record Borrowed'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _openBorrowedManager,
                  icon: const Icon(Icons.list_alt_outlined),
                  label: const Text('Manage Borrowed'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showMoneyToReceiveFormSheet(
                    context,
                    controller: receiveController,
                    defaultMonth: month,
                  ),
                  icon: const Icon(Icons.call_received_outlined),
                  label: const Text('Record Lent'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _openReceiveManager,
                  icon: const Icon(Icons.account_balance_outlined),
                  label: const Text('Money to Receive'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Get.to(() => RecurringTransactionsScreen()),
                  icon: const Icon(Icons.repeat_rounded, size: 18),
                  label: Text(
                    recurringController.dueItems().isNotEmpty
                        ? 'Recurring (${recurringController.dueItems().length})'
                        : 'Recurring',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Get.to(() => RemindersScreen()),
                  icon: const Icon(Icons.alarm_outlined, size: 18),
                  label: Text(
                    reminderController.pendingReminders.isNotEmpty
                        ? 'Reminders (${reminderController.pendingReminders.length})'
                        : 'Reminders',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => Get.to(() => ReportsScreen()),
                  icon: const Icon(Icons.bar_chart_rounded, size: 18),
                  label: const Text('Reports', overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildWalletsSection(context),
          const SizedBox(height: 18),
          _buildBudgetPlannerSection(context, month, income, spent),
          const SizedBox(height: 18),
          _buildSavingsGoalsSection(context),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Money to Receive in ${formatMonthName(month)} (${monthLent.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton(
                onPressed: _openReceiveManager,
                child: const Text('See all'),
              ),
            ],
          ),
          if (monthLent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'No money lent in this month.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ...monthLent.map((l) {
            final statusColor = receiveStatusColor(l.status);
            return Card(
              margin: const EdgeInsets.only(top: 7),
              child: ListTile(
                onTap: () =>
                    Get.to(() => MoneyToReceiveDetailScreen(entryId: l.id)),
                leading: CircleAvatar(
                  backgroundColor: statusColor.withValues(alpha: 0.12),
                  child: Icon(Icons.call_received_outlined, color: statusColor),
                ),
                title: Text(l.personName),
                subtitle: Text(
                  '${l.status.label} • Pending: ${formatMoney(l.pendingAmount)} • ${formatShortDate(l.givenDate)}',
                ),
                trailing: Text(
                  formatMoney(l.amount),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.teal.shade700,
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Borrowed in ${formatMonthName(month)} (${monthBorrowed.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton(
                onPressed: _openBorrowedManager,
                child: const Text('See all'),
              ),
            ],
          ),
          if (monthBorrowed.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'No money borrowed in this month.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ...monthBorrowed.map((b) {
            final statusColor = borrowStatusColor(b.status);
            return Card(
              margin: const EdgeInsets.only(top: 7),
              child: ListTile(
                onTap: () =>
                    Get.to(() => BorrowedMoneyDetailScreen(entryId: b.id)),
                leading: CircleAvatar(
                  backgroundColor: statusColor.withValues(alpha: 0.12),
                  child: Icon(Icons.handshake_outlined, color: statusColor),
                ),
                title: Text(b.personName),
                subtitle: Text(
                  '${b.status.label} • Left: ${formatMoney(b.remainingAmount)} • ${formatShortDate(b.borrowedDate)}',
                ),
                trailing: Text(
                  formatMoney(b.amount),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.deepPurple,
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 20),
          Text(
            'Income entries (${monthIncomes.length + monthLentRepayments.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (monthIncomes.isEmpty && monthLentRepayments.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'No income added for this month.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ...monthIncomes.map((e) {
            final walletLabel = walletController.resolveWalletName(
              e.walletId,
              e.walletName,
            );
            return _entryTile(
              context,
              e.title,
              walletLabel.isNotEmpty
                  ? 'Income • ${formatShortDate(e.date)} • $walletLabel'
                  : 'Income • ${formatShortDate(e.date)}',
              e.amount,
              true,
              () => controller.deleteIncome(e.id),
            );
          }),
          ...monthLentRepayments.map(
            (r) => Card(
              margin: const EdgeInsets.only(top: 7),
              child: ListTile(
                onTap: () => Get.to(
                  () => MoneyToReceiveDetailScreen(entryId: r.entry.id),
                ),
                leading: CircleAvatar(
                  backgroundColor: Colors.green.withValues(alpha: .12),
                  child: const Icon(Icons.south_west, color: Colors.green),
                ),
                title: Text('Repaid by ${r.entry.personName}'),
                subtitle: Text(
                  r.payment.note.isNotEmpty
                      ? 'Lent repayment • ${formatShortDate(r.payment.date)} • ${r.payment.note}'
                      : 'Lent repayment • ${formatShortDate(r.payment.date)}',
                ),
                trailing: Text(
                  '+${formatMoney(r.payment.amount)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.green,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Expenses (${monthExpenses.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (monthExpenses.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'No expenses added for this month.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ...monthExpenses.map((e) {
            final walletLabel = walletController.resolveWalletName(
              e.walletId,
              e.walletName,
            );
            return _entryTile(
              context,
              e.title,
              walletLabel.isNotEmpty
                  ? '${e.category} • ${formatShortDate(e.date)} • $walletLabel'
                  : '${e.category} • ${formatShortDate(e.date)}',
              e.amount,
              false,
              () => controller.deleteExpense(e.id),
            );
          }),
          const SizedBox(height: 16),
          const Text(
            'Tip: Tap the month name above to browse monthly history, or tap a lent/borrowed item to record repayments.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  });

  Widget _buildWalletsSection(BuildContext context) {
    final wallets = walletController.wallets;
    final total = walletController.totalBalance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Wallets & Accounts (${wallets.length})',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              onPressed: () =>
                  showWalletFormSheet(context, controller: walletController),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add'),
            ),
            TextButton(
              onPressed: () => Get.to(() => WalletsScreen()),
              child: const Text('Manage'),
            ),
          ],
        ),
        if (walletController.isLoading.value)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (wallets.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: MyLedgerTheme.softLavender,
                    child: Icon(
                      Icons.account_balance_wallet_outlined,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'No wallets or bank accounts yet. Add one to track balances.',
                      style: TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ),
                  TextButton(
                    onPressed: () => showWalletFormSheet(
                      context,
                      controller: walletController,
                    ),
                    child: const Text('Add Wallet'),
                  ),
                ],
              ),
            ),
          )
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Across Accounts',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        formatMoney(total),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: MyLedgerTheme.darkPurple,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  ...wallets.map(
                    (w) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      onTap: () => showWalletFormSheet(
                        context,
                        controller: walletController,
                        existing: w,
                      ),
                      leading: CircleAvatar(
                        radius: 18,
                        backgroundColor: MyLedgerTheme.softLavender,
                        child: Icon(
                          walletTypeIcon(w.type),
                          size: 18,
                          color: MyLedgerTheme.primaryPurple,
                        ),
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              w.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (w.isPrimary) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: MyLedgerTheme.softLavender,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Primary',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: MyLedgerTheme.primaryPurple,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(w.type.label),
                      trailing: Text(
                        formatMoney(w.currentBalance, currencyCode: w.currency),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: w.currentBalance < 0
                              ? Colors.red.shade700
                              : MyLedgerTheme.darkPurple,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBudgetPlannerSection(
    BuildContext context,
    DateTime month,
    double actualIncome,
    double actualSpent,
  ) {
    final budget = budgetController.budgetForMonth(month);
    final limit = budget?.monthlyBudgetLimit ?? 0.0;
    final incomeTarget = budget?.monthlyIncomeTarget ?? 0.0;
    final remaining = roundCurrency(limit - actualSpent);
    final usageRatio = limit <= 0 ? 0.0 : (actualSpent / limit).clamp(0.0, 1.0);
    final barColor = (limit > 0 && actualSpent > limit)
        ? Colors.red.shade600
        : (usageRatio >= 0.75 ? Colors.orange.shade700 : Colors.green.shade600);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Budget Planner • ${formatMonthName(month)}',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () => Get.to(() => BudgetPlannerScreen()),
              child: const Text('Planner'),
            ),
          ],
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: (budget == null || !budget.hasAnyTarget)
                ? Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: MyLedgerTheme.softLavender,
                        child: Icon(
                          Icons.pie_chart_outline,
                          color: MyLedgerTheme.primaryPurple,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No budget targets set for ${formatMonthName(month)}.',
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => showBudgetFormSheet(
                          context,
                          controller: budgetController,
                          month: month,
                        ),
                        child: const Text('Set Budget'),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _summary(
                              'Income Target',
                              incomeTarget,
                              MyLedgerTheme.darkPurple,
                              subtitle:
                                  'Actual: ${formatMoney(actualIncome, currencyCode: budget.currency)}',
                            ),
                          ),
                          Expanded(
                            child: _summary(
                              'Budget Limit',
                              limit,
                              MyLedgerTheme.primaryPurple,
                              subtitle: limit > 0
                                  ? (remaining < 0
                                        ? 'Over by ${formatMoney(remaining.abs(), currencyCode: budget.currency)}'
                                        : 'Remaining: ${formatMoney(remaining, currencyCode: budget.currency)}')
                                  : null,
                            ),
                          ),
                        ],
                      ),
                      if (limit > 0) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: usageRatio,
                            minHeight: 8,
                            backgroundColor: MyLedgerTheme.softLavender,
                            color: barColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${formatMoney(actualSpent, currencyCode: budget.currency)} spent of ${formatMoney(limit, currencyCode: budget.currency)} (${((actualSpent / limit) * 100).toStringAsFixed(0)}%)',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => showBudgetFormSheet(
                            context,
                            controller: budgetController,
                            month: month,
                            existing: budget,
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text('Update Budget'),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildSavingsGoalsSection(BuildContext context) {
    final goals = goalController.goals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Savings Goals (${goals.length})',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              onPressed: () =>
                  showSavingsGoalFormSheet(context, controller: goalController),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New'),
            ),
            TextButton(
              onPressed: () => Get.to(() => SavingsGoalsScreen()),
              child: const Text('See all'),
            ),
          ],
        ),
        if (goals.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: MyLedgerTheme.softLavender,
                    child: Icon(
                      Icons.savings_outlined,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'No savings goals yet. Set a target to track your savings allocations.',
                      style: TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ),
                  TextButton(
                    onPressed: () => showSavingsGoalFormSheet(
                      context,
                      controller: goalController,
                    ),
                    child: const Text('Add Goal'),
                  ),
                ],
              ),
            ),
          )
        else
          ...goals.map((g) {
            final pct = (g.progress * 100).toStringAsFixed(0);
            return Card(
              margin: const EdgeInsets.only(top: 7),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Get.to(() => SavingsGoalsScreen()),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              g.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Text(
                            g.isCompleted ? 'Completed' : '$pct%',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: g.isCompleted
                                  ? Colors.green.shade700
                                  : MyLedgerTheme.primaryPurple,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: g.progress,
                          minHeight: 8,
                          backgroundColor: MyLedgerTheme.softLavender,
                          color: g.isCompleted
                              ? Colors.green.shade600
                              : MyLedgerTheme.primaryPurple,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Saved: ${formatMoney(g.currentAmount, currencyCode: g.currency)} / ${formatMoney(g.targetAmount, currencyCode: g.currency)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => showGoalContributionSheet(
                              context,
                              goalController: goalController,
                              walletController: walletController,
                              goal: g,
                            ),
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('Contribute'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _summary(
    String label,
    double amount,
    Color color, {
    String? subtitle,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      const SizedBox(height: 4),
      Text(
        formatMoney(amount),
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
        ),
      ],
    ],
  );

  Widget _entryTile(
    BuildContext context,
    String title,
    String subtitle,
    double amount,
    bool income,
    VoidCallback onDelete,
  ) => Card(
    margin: const EdgeInsets.only(top: 7),
    child: ListTile(
      title: Text(title),
      subtitle: Text(subtitle),
      leading: CircleAvatar(
        backgroundColor: income
            ? Colors.green.withValues(alpha: .12)
            : Colors.red.withValues(alpha: .12),
        child: Icon(
          income ? Icons.south_west : Icons.north_east,
          color: income ? Colors.green : Colors.red,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${income ? '+' : '-'}${formatMoney(amount)}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: income ? Colors.green : Colors.red,
            ),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: () => showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Delete entry?'),
                content: const Text('This entry will be removed permanently.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () {
                      onDelete();
                      Navigator.pop(ctx);
                    },
                    child: const Text('Delete'),
                  ),
                ],
              ),
            ),
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
        ],
      ),
    ),
  );
}
