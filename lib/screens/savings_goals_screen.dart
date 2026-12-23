import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/onboarding_finance_sheets.dart';

class SavingsGoalsScreen extends StatelessWidget {
  SavingsGoalsScreen({super.key});

  final SavingsGoalController goalController =
      Get.isRegistered<SavingsGoalController>()
      ? Get.find<SavingsGoalController>()
      : Get.put(SavingsGoalController());

  final WalletController walletController = Get.isRegistered<WalletController>()
      ? Get.find<WalletController>()
      : Get.put(WalletController());

  Future<void> _confirmDelete(BuildContext context, SavingsGoal goal) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Savings Goal?'),
        content: Text('Delete "${goal.title}" and its allocation history?'),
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
      await goalController.deleteGoal(goal.id);
    }
  }

  Future<void> _confirmComplete(BuildContext context, SavingsGoal goal) async {
    final wallets = walletController.wallets.toList();
    String? selectedWalletId = walletController.primaryWallet?.id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setState) => AlertDialog(
          title: const Text('Complete Savings Goal?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Allocate the remaining ${formatMoney(goal.remainingAmount, currencyCode: goal.currency)} to mark "${goal.title}" 100% funded.',
              ),
              const SizedBox(height: 8),
              const Text(
                'This is recorded as a savings allocation, not an expense.',
                style: TextStyle(
                  fontSize: 12,
                  color: MyLedgerTheme.subtitleInk,
                ),
              ),
              if (wallets.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: selectedWalletId,
                  decoration: const InputDecoration(
                    labelText: 'Transfer From Wallet',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Do not deduct wallet'),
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
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MyLedgerTheme.primaryPurple,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Complete Goal'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await goalController.completeGoal(
        goalId: goal.id,
        sourceWallet: walletController.findById(selectedWalletId),
        walletController: walletController,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: AppBar(
        backgroundColor: MyLedgerTheme.bgColor,
        title: const Text('Savings Goals'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'addSavingsGoalFab',
        backgroundColor: MyLedgerTheme.primaryPurple,
        foregroundColor: Colors.white,
        onPressed: () =>
            showSavingsGoalFormSheet(context, controller: goalController),
        icon: const Icon(Icons.add),
        label: const Text('New Goal'),
      ),
      body: Obx(() {
        final goals = goalController.goals;
        final totalSaved = goalController.totalSaved;
        final totalTarget = goalController.totalTarget;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
          children: [
            if (goalController.isLoading.value)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: LinearProgressIndicator(),
              ),
            if (goalController.errorMessage.value != null) ...[
              AuthStatusBanner(
                message: goalController.errorMessage.value!,
                isError: true,
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(20),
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
                    'Total Savings Allocated',
                    style: TextStyle(
                      color: MyLedgerTheme.subtitleInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatMoney(totalSaved),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Target: ${formatMoney(totalTarget)} • ${goalController.completedCount}/${goals.length} completed',
                    style: const TextStyle(
                      color: MyLedgerTheme.subtitleInk,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Savings contributions are tracked as transfers/allocations, separate from income and expenses.',
                    style: TextStyle(
                      color: MyLedgerTheme.subtitleInk,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (goals.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.savings_outlined,
                      size: 48,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No Savings Goals Yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: MyLedgerTheme.darkPurple,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Create a goal like an Emergency Fund and allocate funds from your wallets to track progress.',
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
                      onPressed: () => showSavingsGoalFormSheet(
                        context,
                        controller: goalController,
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Create Savings Goal'),
                    ),
                  ],
                ),
              )
            else
              ...goals.map((g) {
                final goalContribs = goalController.contributionsForGoal(g.id);
                final pct = (g.progress * 100).toStringAsFixed(0);
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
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
                                  fontSize: 16,
                                  color: MyLedgerTheme.darkPurple,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: g.isCompleted
                                    ? Colors.green.withValues(alpha: 0.12)
                                    : MyLedgerTheme.softLavender,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                g.isCompleted ? 'Completed' : '$pct% Funded',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: g.isCompleted
                                      ? Colors.green.shade700
                                      : MyLedgerTheme.primaryPurple,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (g.targetDate != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Target date: ${formatShortDate(g.targetDate!)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: MyLedgerTheme.subtitleInk,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: g.progress,
                            minHeight: 9,
                            backgroundColor: MyLedgerTheme.softLavender,
                            color: g.isCompleted
                                ? Colors.green.shade600
                                : MyLedgerTheme.primaryPurple,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _goalStat(
                                'Saved',
                                formatMoney(
                                  g.currentAmount,
                                  currencyCode: g.currency,
                                ),
                                Colors.green.shade700,
                              ),
                            ),
                            Expanded(
                              child: _goalStat(
                                'Target',
                                formatMoney(
                                  g.targetAmount,
                                  currencyCode: g.currency,
                                ),
                                MyLedgerTheme.darkPurple,
                              ),
                            ),
                            Expanded(
                              child: _goalStat(
                                'Remaining',
                                formatMoney(
                                  g.remainingAmount,
                                  currencyCode: g.currency,
                                ),
                                Colors.orange.shade800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => showGoalContributionSheet(
                                context,
                                goalController: goalController,
                                walletController: walletController,
                                goal: g,
                              ),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Contribute'),
                            ),
                            if (!g.isCompleted)
                              OutlinedButton.icon(
                                onPressed: () => _confirmComplete(context, g),
                                icon: const Icon(
                                  Icons.check_circle_outline,
                                  size: 18,
                                ),
                                label: const Text('Complete'),
                              ),
                            IconButton(
                              tooltip: 'Edit goal',
                              onPressed: () => showSavingsGoalFormSheet(
                                context,
                                controller: goalController,
                                existing: g,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 20),
                            ),
                            IconButton(
                              tooltip: 'Delete goal',
                              onPressed: () => _confirmDelete(context, g),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 20,
                                color: Colors.red.shade700,
                              ),
                            ),
                          ],
                        ),
                        if (goalContribs.isNotEmpty) ...[
                          const Divider(height: 20),
                          Text(
                            'Recent Allocations (${goalContribs.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                              color: MyLedgerTheme.subtitleInk,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ...goalContribs
                              .take(3)
                              .map(
                                (c) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${c.note}${c.walletName != null ? ' • From ${c.walletName}' : ''} (${formatShortDate(c.date)})',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      Text(
                                        '+${formatMoney(c.amount, currencyCode: g.currency)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.green.shade700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                        ],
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

  Widget _goalStat(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 11.5,
          color: MyLedgerTheme.subtitleInk,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        value,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    ],
  );
}
