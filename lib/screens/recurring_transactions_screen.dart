import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/recurring_transaction_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

class RecurringTransactionsScreen extends StatelessWidget {
  RecurringTransactionsScreen({super.key});

  final RecurringTransactionController recurringController =
      Get.isRegistered<RecurringTransactionController>()
      ? Get.find<RecurringTransactionController>()
      : Get.put(RecurringTransactionController());

  final FinanceController financeController =
      Get.isRegistered<FinanceController>()
      ? Get.find<FinanceController>()
      : Get.put(FinanceController());

  final WalletController walletController = Get.isRegistered<WalletController>()
      ? Get.find<WalletController>()
      : Get.put(WalletController());

  static const List<String> _expenseCategories = [
    'Bills',
    'Rent',
    'Food',
    'Travel',
    'Shopping',
    'Health',
    'Entertainment',
    'Other',
  ];

  Future<void> _openFormSheet(
    BuildContext context, {
    RecurringTransaction? existing,
  }) async {
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null ? existing.amount.toStringAsFixed(2) : '',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    RecurringTxType txType = existing?.txType ?? RecurringTxType.expense;
    RecurrenceFrequency frequency =
        existing?.frequency ?? RecurrenceFrequency.monthly;
    String category = _expenseCategories.contains(existing?.category)
        ? existing!.category
        : 'Bills';
    DateTime nextRunOn = existing?.nextRunOn ?? DateTime.now();
    final wallets = walletController.wallets.toList();
    String? selectedWalletId =
        existing?.walletId ?? walletController.primaryWallet?.id;
    if (selectedWalletId != null &&
        wallets.every((w) => w.id != selectedWalletId)) {
      selectedWalletId = null;
    }

    final formKey = GlobalKey<FormState>();
    final symbol = currencySymbol();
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
                    isEdit
                        ? 'Edit Recurring Transaction'
                        : 'New Recurring Transaction',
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
                  SegmentedButton<RecurringTxType>(
                    segments: const [
                      ButtonSegment(
                        value: RecurringTxType.expense,
                        label: Text('Expense'),
                        icon: Icon(Icons.north_east),
                      ),
                      ButtonSegment(
                        value: RecurringTxType.income,
                        label: Text('Income'),
                        icon: Icon(Icons.south_west),
                      ),
                    ],
                    selected: {txType},
                    onSelectionChanged: (sel) =>
                        setState(() => txType = sel.first),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: txType == RecurringTxType.income
                          ? 'Income Source *'
                          : 'Title / Bill Name *',
                      hintText: txType == RecurringTxType.income
                          ? 'e.g. Monthly Salary'
                          : 'e.g. Apartment Rent, Internet',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter a title' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount ($symbol) *',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final n = double.tryParse((v ?? '').trim());
                      return n == null || n <= 0
                          ? 'Enter an amount greater than 0'
                          : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<RecurrenceFrequency>(
                    initialValue: frequency,
                    decoration: const InputDecoration(
                      labelText: 'Frequency',
                      border: OutlineInputBorder(),
                    ),
                    items: RecurrenceFrequency.values
                        .map(
                          (f) =>
                              DropdownMenuItem(value: f, child: Text(f.label)),
                        )
                        .toList(),
                    onChanged: (v) => setState(
                      () => frequency = v ?? RecurrenceFrequency.monthly,
                    ),
                  ),
                  if (txType == RecurringTxType.expense) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                      ),
                      items: _expenseCategories
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => category = v ?? 'Bills'),
                    ),
                  ],
                  if (wallets.isNotEmpty) ...[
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
                        ...wallets.map(
                          (w) => DropdownMenuItem<String?>(
                            value: w.id,
                            child: Text(w.name),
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
                        context: ctx,
                        initialDate: nextRunOn,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setState(() => nextRunOn = picked);
                      }
                    },
                    icon: const Icon(Icons.calendar_today),
                    label: Text(
                      'Next Scheduled: ${formatShortDate(nextRunOn)}',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: notesCtrl,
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
                      final parsedAmount = double.parse(amountCtrl.text.trim());
                      final wallet = walletController.findById(
                        selectedWalletId,
                      );
                      final String? err;
                      if (isEdit) {
                        err = await recurringController.updateRecurring(
                          id: existing.id,
                          txType: txType,
                          title: titleCtrl.text.trim(),
                          amount: parsedAmount,
                          frequency: frequency,
                          nextRunOn: nextRunOn,
                          category: category,
                          walletId: wallet?.id,
                          walletName: wallet?.name,
                          notes: notesCtrl.text.trim(),
                        );
                      } else {
                        err = await recurringController.addRecurring(
                          txType: txType,
                          title: titleCtrl.text.trim(),
                          amount: parsedAmount,
                          frequency: frequency,
                          nextRunOn: nextRunOn,
                          category: category,
                          walletId: wallet?.id,
                          walletName: wallet?.name,
                          notes: notesCtrl.text.trim(),
                        );
                      }
                      if (err != null) {
                        setState(() => errorText = err);
                        return;
                      }
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    child: Text(isEdit ? 'Save Changes' : 'Add Recurring'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    RecurringTransaction item,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Recurring Item?'),
        content: Text(
          'Remove "${item.title}"? Past transactions already logged will remain untouched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await recurringController.deleteRecurring(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: AppBar(
        backgroundColor: MyLedgerTheme.bgColor,
        title: const Text('Recurring Transactions'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'addRecurringFab',
        backgroundColor: MyLedgerTheme.primaryPurple,
        foregroundColor: Colors.white,
        onPressed: () => _openFormSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Recurring'),
      ),
      body: Obx(() {
        final items = recurringController.items;
        final dueList = recurringController.dueItems();
        final estIncome = recurringController.estimatedMonthlyIncome;
        final estExpense = recurringController.estimatedMonthlyExpense;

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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Estimated Monthly Schedule',
                    style: TextStyle(
                      color: MyLedgerTheme.subtitleInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Recurring Income',
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatMoney(estIncome),
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Recurring Expenses',
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatMoney(estExpense),
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: Colors.red.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (dueList.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: MyLedgerTheme.primaryPurple,
                      ),
                      onPressed: () async {
                        final count = await recurringController
                            .processDueTransactions(
                              financeController: financeController,
                              walletController: walletController,
                            );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Logged $count scheduled transaction${count == 1 ? '' : 's'}.',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(
                        'Process ${dueList.length} Due Transaction${dueList.length == 1 ? '' : 's'}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (items.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.repeat_rounded,
                      size: 48,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No Recurring Transactions Yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: MyLedgerTheme.darkPurple,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Automate recurring salary, rent, subscriptions, or utility bills locally on your device.',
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
                      icon: const Icon(Icons.add),
                      label: const Text('Add First Schedule'),
                    ),
                  ],
                ),
              )
            else
              ...items.map((item) {
                final isIncome = item.txType == RecurringTxType.income;
                final isDue = item.isDue();
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: isIncome
                                  ? Colors.green.withValues(alpha: 0.12)
                                  : Colors.red.withValues(alpha: 0.12),
                              child: Icon(
                                isIncome ? Icons.south_west : Icons.north_east,
                                color: isIncome ? Colors.green : Colors.red,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15.5,
                                      color: MyLedgerTheme.darkPurple,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${item.frequency.label} • ${isIncome ? 'Income' : item.category}'
                                    '${item.walletName != null && item.walletName!.isNotEmpty ? ' • ${item.walletName}' : ''}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: MyLedgerTheme.subtitleInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${isIncome ? '+' : '-'}${formatMoney(item.amount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: isIncome
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(
                              Icons.schedule,
                              size: 15,
                              color: isDue
                                  ? Colors.orange.shade800
                                  : MyLedgerTheme.subtitleInk,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                isDue
                                    ? 'Due: ${formatShortDate(item.nextRunOn)}'
                                    : 'Next: ${formatShortDate(item.nextRunOn)}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isDue
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isDue
                                      ? Colors.orange.shade800
                                      : MyLedgerTheme.subtitleInk,
                                ),
                              ),
                            ),
                            Switch(
                              value: item.isActive,
                              activeThumbColor: MyLedgerTheme.primaryPurple,
                              onChanged: (_) =>
                                  recurringController.toggleActive(item.id),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () async {
                                await recurringController.logOccurrenceNow(
                                  item.id,
                                  financeController: financeController,
                                  walletController: walletController,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Logged "${item.title}" to transactions.',
                                      ),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(
                                Icons.playlist_add_check,
                                size: 18,
                              ),
                              label: const Text('Log Now'),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  _openFormSheet(context, existing: item),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: const Text('Edit'),
                            ),
                            TextButton.icon(
                              onPressed: () => _confirmDelete(context, item),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 17,
                                color: Colors.red.shade700,
                              ),
                              label: Text(
                                'Delete',
                                style: TextStyle(color: Colors.red.shade700),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        );
      }),
    );
  }
}
