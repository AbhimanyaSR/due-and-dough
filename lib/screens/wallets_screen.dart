import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/onboarding_finance_sheets.dart';

class WalletsScreen extends StatelessWidget {
  WalletsScreen({super.key});

  final WalletController walletController =
      Get.isRegistered<WalletController>()
      ? Get.find<WalletController>()
      : Get.put(WalletController());

  final FinanceController financeController =
      Get.isRegistered<FinanceController>()
      ? Get.find<FinanceController>()
      : Get.put(FinanceController());

  int _linkedTxCount(String walletId) {
    final incCount = financeController.incomes
        .where((i) => i.walletId == walletId)
        .length;
    final expCount = financeController.expenses
        .where((e) => e.walletId == walletId)
        .length;
    return incCount + expCount;
  }

  Future<void> _confirmDelete(BuildContext context, WalletAccount w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Wallet / Account?'),
        content: Text(
          'Remove "${w.name}"? Existing transactions will stay intact without a linked wallet.',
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
      await walletController.deleteWallet(w.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: AppBar(
        backgroundColor: MyLedgerTheme.bgColor,
        title: const Text('Wallets & Accounts'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'addWalletFab',
        backgroundColor: MyLedgerTheme.primaryPurple,
        foregroundColor: Colors.white,
        onPressed: () =>
            showWalletFormSheet(context, controller: walletController),
        icon: const Icon(Icons.add),
        label: const Text('Add Account'),
      ),
      body: Obx(() {
        final wallets = walletController.wallets;
        final total = walletController.totalBalance;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
          children: [
            if (walletController.isLoading.value)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: LinearProgressIndicator(),
              ),
            if (walletController.errorMessage.value != null) ...[
              AuthStatusBanner(
                message: walletController.errorMessage.value!,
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
                    'Total Account Balance',
                    style: TextStyle(
                      color: MyLedgerTheme.subtitleInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatMoney(total),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: total < 0
                          ? Colors.red.shade700
                          : MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${wallets.length} active account${wallets.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                      color: MyLedgerTheme.subtitleInk,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (wallets.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 48,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No Wallets or Accounts Yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: MyLedgerTheme.darkPurple,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Add your cash wallet, bank account, UPI, or card to track balances alongside your transactions.',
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
                      onPressed: () => showWalletFormSheet(
                        context,
                        controller: walletController,
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Add First Account'),
                    ),
                  ],
                ),
              )
            else
              ...wallets.map((w) {
                final txCount = _linkedTxCount(w.id);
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
                              backgroundColor: MyLedgerTheme.softLavender,
                              child: Icon(
                                walletTypeIcon(w.type),
                                color: MyLedgerTheme.primaryPurple,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          w.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15.5,
                                            color: MyLedgerTheme.darkPurple,
                                          ),
                                        ),
                                      ),
                                      if (w.isPrimary) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: MyLedgerTheme.softLavender,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: const Text(
                                            'Primary',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  MyLedgerTheme.primaryPurple,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${w.type.label} • Opening: ${formatMoney(w.openingBalance, currencyCode: w.currency)}'
                                    '${txCount > 0 ? ' • $txCount tx' : ''}',
                                    style: const TextStyle(
                                      color: MyLedgerTheme.subtitleInk,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              formatMoney(
                                w.currentBalance,
                                currencyCode: w.currency,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: w.currentBalance < 0
                                    ? Colors.red.shade700
                                    : MyLedgerTheme.darkPurple,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (!w.isPrimary)
                              TextButton.icon(
                                onPressed: () =>
                                    walletController.setPrimaryWallet(w.id),
                                icon: const Icon(Icons.star_outline, size: 18),
                                label: const Text('Make Primary'),
                              ),
                            TextButton.icon(
                              onPressed: () => showWalletFormSheet(
                                context,
                                controller: walletController,
                                existing: w,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('Edit'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.red.shade700,
                              ),
                              onPressed: () => _confirmDelete(context, w),
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('Delete'),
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
