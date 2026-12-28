import 'package:flutter/material.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/widgets/finance_formatters.dart';

/// Shows a modal bottom sheet to create or edit a [MoneyToReceiveEntry].
Future<bool> showMoneyToReceiveFormSheet(
  BuildContext context, {
  required MoneyToReceiveController controller,
  required DateTime defaultMonth,
  MoneyToReceiveEntry? existing,
}) async {
  final isEditing = existing != null;
  final nameCtrl = TextEditingController(text: existing?.personName ?? '');
  final amountCtrl = TextEditingController(
    text: existing != null ? existing.amount.toStringAsFixed(2) : '',
  );
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');

  final now = DateTime.now();
  DateTime givenDate =
      existing?.givenDate ??
      ((defaultMonth.year == now.year && defaultMonth.month == now.month)
          ? now
          : DateTime(defaultMonth.year, defaultMonth.month, 1));
  DateTime? expectedReturnDate = existing?.expectedReturnDate;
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
                isEditing ? 'Edit Lent Money' : 'Record Money Given',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'Money given is not counted as an expense or income. Repayments restore available balance without counting as earned income.',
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
                  hintText: 'e.g. Aman, Neha',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? "Enter the person's name"
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount Given (₹) *',
                  prefixIcon: const Icon(Icons.currency_rupee),
                  border: const OutlineInputBorder(),
                  helperText: isEditing && existing.totalReceived > 0
                      ? 'Already received: ${formatMoney(existing.totalReceived)}'
                      : null,
                ),
                validator: (v) {
                  final parsed = double.tryParse(v?.trim() ?? '');
                  if (parsed == null || roundCurrency(parsed) <= 0) {
                    return 'Enter a valid amount greater than 0';
                  }
                  if (isEditing &&
                      roundCurrency(parsed) < existing.totalReceived - 0.009) {
                    return 'Cannot be less than received (${formatMoney(existing.totalReceived)})';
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
                          initialDate: givenDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() {
                            givenDate = picked;
                            submitError = null;
                          });
                        }
                      },
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text('Given: ${formatShortDate(givenDate)}'),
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
                          initialDate: expectedReturnDate ?? givenDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() {
                            expectedReturnDate = picked;
                            submitError = null;
                          });
                        }
                      },
                      icon: const Icon(Icons.event_available, size: 18),
                      label: Text(
                        expectedReturnDate == null
                            ? 'Expected Return Date (Optional)'
                            : 'Expected: ${formatShortDate(expectedReturnDate!)}',
                      ),
                    ),
                  ),
                  if (expectedReturnDate != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Clear expected return date',
                      onPressed: () => setState(() {
                        expectedReturnDate = null;
                        submitError = null;
                      }),
                      icon: const Icon(Icons.clear),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: notesCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes',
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
                    error = controller.updateLent(
                      id: existing.id,
                      personName: nameCtrl.text.trim(),
                      amount: amount,
                      givenDate: givenDate,
                      expectedReturnDate: expectedReturnDate,
                      clearExpectedReturnDate: expectedReturnDate == null,
                      notes: notesCtrl.text.trim(),
                    );
                  } else {
                    error = controller.addLent(
                      personName: nameCtrl.text.trim(),
                      amount: amount,
                      givenDate: givenDate,
                      expectedReturnDate: expectedReturnDate,
                      notes: notesCtrl.text.trim(),
                    );
                  }

                  if (error != null) {
                    setState(() => submitError = error);
                    return;
                  }

                  saved = true;
                  Navigator.of(sheetCtx).pop();
                },
                child: Text(isEditing ? 'Save Changes' : 'Save Lent Record'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  return saved;
}

/// Shows a modal bottom sheet to record a partial or full payment received.
Future<bool> showReceivePaymentFormSheet(
  BuildContext context, {
  required MoneyToReceiveController controller,
  required MoneyToReceiveEntry entry,
}) async {
  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  final now = DateTime.now();
  final givenOnly = DateTime(
    entry.givenDate.year,
    entry.givenDate.month,
    entry.givenDate.day,
  );
  final todayOnly = DateTime(now.year, now.month, now.day);
  DateTime receivedDate = todayOnly.isBefore(givenOnly) ? givenOnly : now;

  final formKey = GlobalKey<FormState>();
  final submissionKey = 'mtr_${DateTime.now().microsecondsSinceEpoch}';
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
                'Record Received Payment',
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
                      'Given: ${formatMoney(entry.amount)} • Received: ${formatMoney(entry.totalReceived)}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pending Balance: ${formatMoney(entry.pendingAmount)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.teal.shade800,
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
                  labelText: 'Received Amount (₹) *',
                  prefixIcon: const Icon(Icons.payments_outlined),
                  border: const OutlineInputBorder(),
                  suffixIcon: TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            amountCtrl.text = entry.pendingAmount
                                .toStringAsFixed(2);
                            setState(() => submitError = null);
                          },
                    child: const Text('Receive Full'),
                  ),
                ),
                validator: (v) {
                  final parsed = double.tryParse(v?.trim() ?? '');
                  if (parsed == null || roundCurrency(parsed) <= 0) {
                    return 'Enter a valid amount greater than 0';
                  }
                  if (roundCurrency(parsed) > entry.pendingAmount + 0.009) {
                    return 'Cannot exceed pending balance (${formatMoney(entry.pendingAmount)})';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: receivedDate,
                    firstDate: givenOnly,
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() {
                      receivedDate = picked;
                      submitError = null;
                    });
                  }
                },
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text('Received Date: ${formatShortDate(receivedDate)}'),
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
                    : () {
                        if (!formKey.currentState!.validate()) return;
                        setState(() {
                          isSubmitting = true;
                          submitError = null;
                        });
                        final amount = double.parse(amountCtrl.text.trim());
                        final error = controller.addReceivedPayment(
                          receiveId: entry.id,
                          amount: amount,
                          date: receivedDate,
                          note: noteCtrl.text.trim(),
                          idempotencyKey: submissionKey,
                        );
                        if (error != null) {
                          setState(() {
                            submitError = error;
                            isSubmitting = false;
                          });
                          return;
                        }
                        saved = true;
                        Navigator.of(sheetCtx).pop();
                      },
                icon: const Icon(Icons.check),
                label: const Text('Save Payment'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  return saved;
}
