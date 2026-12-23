import 'package:flutter/material.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

IconData walletTypeIcon(WalletType type) {
  switch (type) {
    case WalletType.cash:
      return Icons.payments_outlined;
    case WalletType.bank:
      return Icons.account_balance_outlined;
    case WalletType.upi:
      return Icons.qr_code_2_outlined;
    case WalletType.card:
      return Icons.credit_card_outlined;
    case WalletType.other:
      return Icons.account_balance_wallet_outlined;
  }
}

Future<void> showWalletFormSheet(
  BuildContext context, {
  required WalletController controller,
  WalletAccount? existing,
}) async {
  final isEdit = existing != null;
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final balanceCtrl = TextEditingController(
    text: existing != null ? existing.currentBalance.toStringAsFixed(2) : '',
  );
  WalletType selectedType = existing?.type ?? WalletType.cash;
  bool isPrimary = existing?.isPrimary ?? controller.wallets.isEmpty;
  final formKey = GlobalKey<FormState>();
  String? errorText;
  final symbol = currencySymbol(existing?.currency);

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
                  isEdit ? 'Edit Wallet / Account' : 'Add Wallet / Account',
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
                DropdownButtonFormField<WalletType>(
                  initialValue: selectedType,
                  decoration: const InputDecoration(
                    labelText: 'Account Type',
                    border: OutlineInputBorder(),
                  ),
                  items: WalletType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    setState(() {
                      final next = v ?? WalletType.cash;
                      if (!isEdit &&
                          (nameCtrl.text.trim().isEmpty ||
                              nameCtrl.text.trim() == selectedType.label)) {
                        nameCtrl.text = next.label;
                      }
                      selectedType = next;
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Account Name *',
                    hintText: 'e.g. Cash Wallet, HDFC Savings',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Enter an account name'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: balanceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: isEdit
                        ? 'Current Balance ($symbol) *'
                        : 'Opening Balance ($symbol)',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final raw = (v ?? '').trim();
                    if (!isEdit && raw.isEmpty) return null;
                    if (double.tryParse(raw) == null) {
                      return 'Enter a valid number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Set as Primary Wallet',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Selected by default when adding transactions',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: isPrimary,
                  onChanged: (v) => setState(() => isPrimary = v),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MyLedgerTheme.primaryPurple,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () async {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    final parsedBalance =
                        double.tryParse(balanceCtrl.text.trim()) ?? 0.0;
                    final err = isEdit
                        ? await controller.updateWallet(
                            id: existing.id,
                            name: nameCtrl.text.trim(),
                            type: selectedType,
                            currentBalance: parsedBalance,
                            isPrimary: isPrimary,
                          )
                        : await controller.addWallet(
                            name: nameCtrl.text.trim(),
                            type: selectedType,
                            openingBalance: parsedBalance,
                            isPrimary: isPrimary,
                          );
                    if (err != null) {
                      setState(() => errorText = err);
                      return;
                    }
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                  child: Text(isEdit ? 'Save Account' : 'Add Account'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> showBudgetFormSheet(
  BuildContext context, {
  required BudgetController controller,
  required DateTime month,
  MonthlyBudget? existing,
}) async {
  final incomeCtrl = TextEditingController(
    text: existing != null && existing.monthlyIncomeTarget > 0
        ? existing.monthlyIncomeTarget.toStringAsFixed(2)
        : '',
  );
  final limitCtrl = TextEditingController(
    text: existing != null && existing.monthlyBudgetLimit > 0
        ? existing.monthlyBudgetLimit.toStringAsFixed(2)
        : '',
  );
  final formKey = GlobalKey<FormState>();
  String? errorText;
  final symbol = currencySymbol(existing?.currency);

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
                  'Budget for ${formatMonthName(month)}',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: MyLedgerTheme.darkPurple,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Set your monthly income goal and spending limit. Estimated income does not create fake income transactions.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: MyLedgerTheme.subtitleInk,
                  ),
                ),
                const SizedBox(height: 14),
                if (errorText != null) ...[
                  AuthStatusBanner(message: errorText!, isError: true),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: incomeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Monthly Income Target ($symbol)',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final raw = (v ?? '').trim();
                    if (raw.isEmpty) return null;
                    final n = double.tryParse(raw);
                    return n == null || n < 0 ? 'Enter a valid amount' : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: limitCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Monthly Budget Limit ($symbol)',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final raw = (v ?? '').trim();
                    if (raw.isEmpty) return null;
                    final n = double.tryParse(raw);
                    return n == null || n < 0 ? 'Enter a valid amount' : null;
                  },
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MyLedgerTheme.primaryPurple,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () async {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    final inc = double.tryParse(incomeCtrl.text.trim()) ?? 0.0;
                    final lim = double.tryParse(limitCtrl.text.trim()) ?? 0.0;
                    final err = await controller.saveBudget(
                      month: month,
                      monthlyIncomeTarget: inc,
                      monthlyBudgetLimit: lim,
                    );
                    if (err != null) {
                      setState(() => errorText = err);
                      return;
                    }
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                  child: const Text('Save Monthly Budget'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> showSavingsGoalFormSheet(
  BuildContext context, {
  required SavingsGoalController controller,
  SavingsGoal? existing,
}) async {
  final isEdit = existing != null;
  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final targetCtrl = TextEditingController(
    text: existing != null ? existing.targetAmount.toStringAsFixed(2) : '',
  );
  final savedCtrl = TextEditingController(
    text: existing != null ? existing.currentAmount.toStringAsFixed(2) : '',
  );
  DateTime? targetDate = existing?.targetDate;
  final formKey = GlobalKey<FormState>();
  String? errorText;
  final symbol = currencySymbol(existing?.currency);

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
                  isEdit ? 'Edit Savings Goal' : 'New Savings Goal',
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
                    labelText: 'Goal Name *',
                    hintText: 'e.g. Emergency Fund',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Enter a goal name'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: targetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Target Amount ($symbol) *',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').trim());
                    return n == null || n <= 0
                        ? 'Enter a target greater than 0'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: savedCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: isEdit
                        ? 'Saved Amount ($symbol)'
                        : 'Initial Saved Amount ($symbol)',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final raw = (v ?? '').trim();
                    if (raw.isEmpty) return null;
                    final n = double.tryParse(raw);
                    return n == null || n < 0 ? 'Enter a valid amount' : null;
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate:
                                targetDate ??
                                DateTime.now().add(const Duration(days: 90)),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setState(() => targetDate = picked);
                          }
                        },
                        icon: const Icon(Icons.event_outlined, size: 18),
                        label: Text(
                          targetDate == null
                              ? 'Target Date (Optional)'
                              : 'Target: ${formatShortDate(targetDate!)}',
                        ),
                      ),
                    ),
                    if (targetDate != null) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Clear target date',
                        onPressed: () => setState(() => targetDate = null),
                        icon: const Icon(Icons.clear),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MyLedgerTheme.primaryPurple,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () async {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    final target = double.parse(targetCtrl.text.trim());
                    final saved = double.tryParse(savedCtrl.text.trim()) ?? 0.0;
                    final err = isEdit
                        ? await controller.updateGoal(
                            id: existing.id,
                            title: titleCtrl.text.trim(),
                            targetAmount: target,
                            currentAmount: saved,
                            targetDate: targetDate,
                            clearTargetDate: targetDate == null,
                          )
                        : await controller.addGoal(
                            title: titleCtrl.text.trim(),
                            targetAmount: target,
                            initialAmount: saved,
                            targetDate: targetDate,
                          );
                    if (err != null) {
                      setState(() => errorText = err);
                      return;
                    }
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                  child: Text(isEdit ? 'Save Goal' : 'Create Goal'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> showGoalContributionSheet(
  BuildContext context, {
  required SavingsGoalController goalController,
  required WalletController walletController,
  required SavingsGoal goal,
}) async {
  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final wallets = walletController.wallets.toList();
  String? selectedWalletId = walletController.primaryWallet?.id;
  final formKey = GlobalKey<FormState>();
  String? errorText;
  final symbol = currencySymbol(goal.currency);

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
                  'Allocate to ${goal.title}',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: MyLedgerTheme.darkPurple,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Remaining: ${formatMoney(goal.remainingAmount, currencyCode: goal.currency)} • Treated as a savings allocation, not an expense.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: MyLedgerTheme.subtitleInk,
                  ),
                ),
                const SizedBox(height: 14),
                if (errorText != null) ...[
                  AuthStatusBanner(message: errorText!, isError: true),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Allocation Amount ($symbol) *',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').trim());
                    return n == null || n <= 0
                        ? 'Enter an amount greater than 0'
                        : null;
                  },
                ),
                if (wallets.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: selectedWalletId,
                    decoration: const InputDecoration(
                      labelText: 'Transfer From Wallet (Optional)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('External / Do not deduct wallet'),
                      ),
                      ...wallets.map(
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
                TextFormField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note (Optional)',
                    hintText: 'e.g. Monthly savings transfer',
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
                    final amount = double.parse(amountCtrl.text.trim());
                    final sourceWallet = walletController.findById(
                      selectedWalletId,
                    );
                    final err = await goalController.contributeToGoal(
                      goalId: goal.id,
                      amount: amount,
                      sourceWallet: sourceWallet,
                      walletController: walletController,
                      note: noteCtrl.text.trim(),
                    );
                    if (err != null) {
                      setState(() => errorText = err);
                      return;
                    }
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                  child: const Text('Save Allocation'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
