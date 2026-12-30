import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

/// Shows a modal bottom sheet to create or edit a [BorrowedMoneyEntry].
Future<bool> showBorrowedMoneyFormSheet(
  BuildContext context, {
  required BorrowedMoneyController controller,
  required DateTime defaultMonth,
  BorrowedMoneyEntry? existing,
  String? initialPersonName,
}) async {
  final isEditing = existing != null;
  final nameCtrl = TextEditingController(
    text: existing?.personName ?? initialPersonName ?? '',
  );
  final existingNames = isEditing
      ? const <String>[]
      : controller.distinctPersonNames();
  final amountCtrl = TextEditingController(
    text: existing != null ? existing.amount.toStringAsFixed(2) : '',
  );
  final descCtrl = TextEditingController(text: existing?.description ?? '');

  final now = DateTime.now();
  DateTime borrowedDate =
      existing?.borrowedDate ??
      ((defaultMonth.year == now.year && defaultMonth.month == now.month)
          ? now
          : DateTime(defaultMonth.year, defaultMonth.month, 1));
  DateTime? dueDate = existing?.dueDate;
  final formKey = GlobalKey<FormState>();
  String? submitError;
  bool saved = false;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (ctx, setState) => SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 8,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEditing ? 'Edit Borrowed Money' : 'Add Borrowed Money',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'Borrowed money is tracked separately from earned income.',
                style: Theme.of(
                  ctx,
                ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade700),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: "Person's Name *",
                  hintText: 'e.g. Rahul, Alex',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? "Enter the person's name"
                    : null,
              ),
              if (existingNames.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: existingNames.take(6).map((name) {
                    return ActionChip(
                      label: Text(name),
                      onPressed: () {
                        nameCtrl.text = name;
                        setState(() => submitError = null);
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Borrowed Amount (₹) *',
                  prefixIcon: const Icon(Icons.currency_rupee),
                  border: const OutlineInputBorder(),
                  helperText: isEditing && existing.totalRepaid > 0
                      ? 'Already repaid: ${formatMoney(existing.totalRepaid)}'
                      : null,
                ),
                validator: (v) {
                  final parsed = double.tryParse(v?.trim() ?? '');
                  if (parsed == null || roundCurrency(parsed) <= 0) {
                    return 'Enter a valid amount greater than 0';
                  }
                  if (isEditing &&
                      roundCurrency(parsed) < existing.totalRepaid - 0.009) {
                    return 'Cannot be less than repaid (${formatMoney(existing.totalRepaid)})';
                  }
                  return null;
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
                          initialDate: borrowedDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() {
                            borrowedDate = picked;
                            submitError = null;
                          });
                        }
                      },
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text('Borrowed: ${formatShortDate(borrowedDate)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: dueDate ?? borrowedDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() {
                            dueDate = picked;
                            submitError = null;
                          });
                        }
                      },
                      icon: const Icon(Icons.event_available, size: 18),
                      label: Text(
                        dueDate == null
                            ? 'Due Date (Optional)'
                            : 'Due: ${formatShortDate(dueDate!)}',
                      ),
                    ),
                  ),
                  if (dueDate != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Clear due date',
                      onPressed: () => setState(() {
                        dueDate = null;
                        submitError = null;
                      }),
                      icon: const Icon(Icons.clear),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: descCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description / Notes',
                  hintText: 'Reason or details (optional)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (submitError != null) ...[
                const SizedBox(height: 10),
                Text(
                  submitError!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  final amount = double.parse(amountCtrl.text.trim());
                  final String? error;
                  if (isEditing) {
                    error = controller.updateBorrowed(
                      id: existing.id,
                      personName: nameCtrl.text.trim(),
                      amount: amount,
                      borrowedDate: borrowedDate,
                      dueDate: dueDate,
                      clearDueDate: dueDate == null,
                      description: descCtrl.text.trim(),
                    );
                  } else {
                    error = controller.addBorrowed(
                      personName: nameCtrl.text.trim(),
                      amount: amount,
                      borrowedDate: borrowedDate,
                      dueDate: dueDate,
                      description: descCtrl.text.trim(),
                    );
                  }

                  if (error != null) {
                    setState(() => submitError = error);
                    return;
                  }

                  saved = true;
                  Navigator.of(sheetCtx).pop();
                },
                child: Text(
                  isEditing ? 'Save Changes' : 'Save Borrowed Record',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  return saved;
}

/// Shows a modal bottom sheet to record a partial or full repayment.
Future<bool> showRepaymentFormSheet(
  BuildContext context, {
  required BorrowedMoneyController controller,
  required BorrowedMoneyEntry entry,
  WalletController? walletController,
  FinanceController? financeController,
}) async {
  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  final resolvedWalletCtrl =
      walletController ??
      (Get.isRegistered<WalletController>()
          ? Get.find<WalletController>()
          : null);
  final resolvedFinanceCtrl =
      financeController ??
      (Get.isRegistered<FinanceController>()
          ? Get.find<FinanceController>()
          : null);
  final availableWallets =
      resolvedWalletCtrl?.wallets.toList() ?? const <WalletAccount>[];
  String? selectedWalletId = resolvedWalletCtrl?.primaryWallet?.id;

  final now = DateTime.now();
  final borrowedOnly = DateTime(
    entry.borrowedDate.year,
    entry.borrowedDate.month,
    entry.borrowedDate.day,
  );
  final todayOnly = DateTime(now.year, now.month, now.day);
  DateTime repaymentDate = todayOnly.isBefore(borrowedOnly)
      ? borrowedOnly
      : now;

  final formKey = GlobalKey<FormState>();
  final submissionKey = 'ui_${DateTime.now().microsecondsSinceEpoch}';
  String? submitError;
  bool isSubmitting = false;
  bool saved = false;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (ctx, setState) => SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 8,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Record Repayment',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(
                    ctx,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.personName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Borrowed: ${formatMoney(entry.amount)} • Repaid: ${formatMoney(entry.totalRepaid)}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pending Balance: ${formatMoney(entry.remainingAmount)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.orange.shade800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Repayment Amount (₹) *',
                  prefixIcon: const Icon(Icons.payments_outlined),
                  border: const OutlineInputBorder(),
                  suffixIcon: TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            amountCtrl.text = entry.remainingAmount
                                .toStringAsFixed(2);
                            setState(() => submitError = null);
                          },
                    child: const Text('Pay Full'),
                  ),
                ),
                validator: (v) {
                  final parsed = double.tryParse(v?.trim() ?? '');
                  if (parsed == null || roundCurrency(parsed) <= 0) {
                    return 'Enter a valid amount greater than 0';
                  }
                  if (roundCurrency(parsed) > entry.remainingAmount + 0.009) {
                    return 'Cannot exceed pending balance (${formatMoney(entry.remainingAmount)})';
                  }
                  return null;
                },
              ),
              if (availableWallets.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: selectedWalletId,
                  decoration: const InputDecoration(
                    labelText: 'Wallet / Account',
                    prefixIcon: Icon(Icons.account_balance_wallet_outlined),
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
                  onChanged: isSubmitting
                      ? null
                      : (v) => setState(() {
                          selectedWalletId = v;
                          submitError = null;
                        }),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: repaymentDate,
                          firstDate: borrowedOnly,
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() {
                            repaymentDate = picked;
                            submitError = null;
                          });
                        }
                      },
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(
                  'Repayment Date: ${formatShortDate(repaymentDate)}',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (Optional)',
                  hintText: 'e.g. UPI, Cash, Bank transfer',
                  border: OutlineInputBorder(),
                ),
              ),
              if (submitError != null) ...[
                const SizedBox(height: 10),
                Text(
                  submitError!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setState(() {
                          isSubmitting = true;
                          submitError = null;
                        });
                        final amount = double.parse(amountCtrl.text.trim());
                        final error = await controller.recordRepayment(
                          borrowId: entry.id,
                          amount: amount,
                          date: repaymentDate,
                          note: noteCtrl.text.trim(),
                          walletId: selectedWalletId,
                          walletController: resolvedWalletCtrl,
                          financeController: resolvedFinanceCtrl,
                          idempotencyKey: submissionKey,
                        );
                        if (error != null) {
                          if (ctx.mounted) {
                            setState(() {
                              submitError = error;
                              isSubmitting = false;
                            });
                          }
                          return;
                        }
                        saved = true;
                        if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop();
                        }
                      },
                icon: const Icon(Icons.check),
                label: const Text('Save Repayment'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  return saved;
}

/// Shows a modal bottom sheet to record a partial or full repayment against
/// a person's grouped loans (or delegates to single-loan sheet when only one
/// unpaid loan exists).
Future<bool> showGroupRepaymentFormSheet(
  BuildContext context, {
  required BorrowedMoneyController controller,
  required BorrowedPersonGroup group,
  WalletController? walletController,
  FinanceController? financeController,
}) async {
  final unpaid = group.unpaidEntriesOldestFirst;
  if (unpaid.isEmpty) return false;
  if (unpaid.length == 1) {
    return showRepaymentFormSheet(
      context,
      controller: controller,
      entry: unpaid.first,
      walletController: walletController,
      financeController: financeController,
    );
  }

  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  final resolvedWalletCtrl =
      walletController ??
      (Get.isRegistered<WalletController>()
          ? Get.find<WalletController>()
          : null);
  final resolvedFinanceCtrl =
      financeController ??
      (Get.isRegistered<FinanceController>()
          ? Get.find<FinanceController>()
          : null);
  final availableWallets =
      resolvedWalletCtrl?.wallets.toList() ?? const <WalletAccount>[];
  String? selectedWalletId = resolvedWalletCtrl?.primaryWallet?.id;
  String? selectedBorrowId; // null = allocate oldest first across loans

  final now = DateTime.now();
  final todayOnly = DateTime(now.year, now.month, now.day);
  DateTime earliestBorrowedDate() {
    if (selectedBorrowId != null) {
      final loan = unpaid.firstWhere(
        (e) => e.id == selectedBorrowId,
        orElse: () => unpaid.first,
      );
      return DateTime(
        loan.borrowedDate.year,
        loan.borrowedDate.month,
        loan.borrowedDate.day,
      );
    }
    final first = unpaid.first.borrowedDate;
    return DateTime(first.year, first.month, first.day);
  }

  double maxAllowedAmount() {
    if (selectedBorrowId != null) {
      final loan = unpaid.firstWhere(
        (e) => e.id == selectedBorrowId,
        orElse: () => unpaid.first,
      );
      return loan.remainingAmount;
    }
    return group.remainingDebt;
  }

  final initialBorrowedOnly = earliestBorrowedDate();
  DateTime repaymentDate = todayOnly.isBefore(initialBorrowedOnly)
      ? initialBorrowedOnly
      : now;

  final formKey = GlobalKey<FormState>();
  final submissionKey = 'ui_grp_${DateTime.now().microsecondsSinceEpoch}';
  String? submitError;
  bool isSubmitting = false;
  bool saved = false;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (ctx, setState) {
        final maxAmount = maxAllowedAmount();
        final minDate = earliestBorrowedDate();
        if (DateTime(
          repaymentDate.year,
          repaymentDate.month,
          repaymentDate.day,
        ).isBefore(minDate)) {
          repaymentDate = minDate;
        }
        return SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Record Repayment',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.personName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Total Borrowed: ${formatMoney(group.totalBorrowed)} • Total Repaid: ${formatMoney(group.totalRepaid)}',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Remaining Debt: ${formatMoney(group.remainingDebt)} (${unpaid.length} unpaid loans)',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.orange.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: selectedBorrowId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Apply Repayment To',
                    prefixIcon: Icon(Icons.list_alt_outlined),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Unpaid Loans (Oldest First • ${formatMoney(group.remainingDebt)})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...unpaid.map(
                      (loan) => DropdownMenuItem<String?>(
                        value: loan.id,
                        child: Text(
                          '${formatShortDate(loan.borrowedDate)} • Left ${formatMoney(loan.remainingAmount)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: isSubmitting
                      ? null
                      : (v) => setState(() {
                          selectedBorrowId = v;
                          submitError = null;
                        }),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Repayment Amount (₹) *',
                    prefixIcon: const Icon(Icons.payments_outlined),
                    border: const OutlineInputBorder(),
                    suffixIcon: TextButton(
                      onPressed: isSubmitting
                          ? null
                          : () {
                              amountCtrl.text = maxAmount.toStringAsFixed(2);
                              setState(() => submitError = null);
                            },
                      child: const Text('Pay Full'),
                    ),
                  ),
                  validator: (v) {
                    final parsed = double.tryParse(v?.trim() ?? '');
                    if (parsed == null || roundCurrency(parsed) <= 0) {
                      return 'Enter a valid amount greater than 0';
                    }
                    if (roundCurrency(parsed) > maxAmount + 0.009) {
                      return 'Cannot exceed pending balance (${formatMoney(maxAmount)})';
                    }
                    return null;
                  },
                ),
                if (availableWallets.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: selectedWalletId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Wallet / Account',
                      prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          'Unassigned (No wallet update)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...availableWallets.map(
                        (w) => DropdownMenuItem<String?>(
                          value: w.id,
                          child: Text(
                            '${w.name} (${formatMoney(w.currentBalance, currencyCode: w.currency)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: isSubmitting
                        ? null
                        : (v) => setState(() {
                            selectedWalletId = v;
                            submitError = null;
                          }),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: repaymentDate,
                            firstDate: minDate,
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setState(() {
                              repaymentDate = picked;
                              submitError = null;
                            });
                          }
                        },
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    'Repayment Date: ${formatShortDate(repaymentDate)}',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note (Optional)',
                    hintText: 'e.g. UPI, Cash, Bank transfer',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (submitError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    submitError!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setState(() {
                            isSubmitting = true;
                            submitError = null;
                          });
                          final amount = double.parse(amountCtrl.text.trim());
                          final error = await controller.recordGroupRepayment(
                            personKey: group.groupKey,
                            amount: amount,
                            date: repaymentDate,
                            note: noteCtrl.text.trim(),
                            walletId: selectedWalletId,
                            targetBorrowId: selectedBorrowId,
                            walletController: resolvedWalletCtrl,
                            financeController: resolvedFinanceCtrl,
                            idempotencyKey: submissionKey,
                          );
                          if (error != null) {
                            if (ctx.mounted) {
                              setState(() {
                                submitError = error;
                                isSubmitting = false;
                              });
                            }
                            return;
                          }
                          saved = true;
                          if (sheetCtx.mounted) {
                            Navigator.of(sheetCtx).pop();
                          }
                        },
                  icon: const Icon(Icons.check),
                  label: const Text('Save Repayment'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  return saved;
}
