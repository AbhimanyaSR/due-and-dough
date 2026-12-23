import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/widgets/auth_widgets.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _walletNameCtrl = TextEditingController(text: 'Cash Wallet');
  final _openingBalanceCtrl = TextEditingController();
  final _bankNameCtrl = TextEditingController();
  final _bankBalanceCtrl = TextEditingController();
  final _monthlyIncomeCtrl = TextEditingController();
  final _monthlyBudgetCtrl = TextEditingController();
  final _goalTitleCtrl = TextEditingController();
  final _goalTargetCtrl = TextEditingController();

  WalletType _primaryWalletType = WalletType.cash;
  bool _includeBankAccount = false;
  String _currency = 'INR';

  AuthController get _auth => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : Get.put(AuthController());

  @override
  void initState() {
    super.initState();
    _currency = _auth.profile.value?.currency ?? 'INR';
  }

  @override
  void dispose() {
    _walletNameCtrl.dispose();
    _openingBalanceCtrl.dispose();
    _bankNameCtrl.dispose();
    _bankBalanceCtrl.dispose();
    _monthlyIncomeCtrl.dispose();
    _monthlyBudgetCtrl.dispose();
    _goalTitleCtrl.dispose();
    _goalTargetCtrl.dispose();
    super.dispose();
  }

  Future<void> _skip() async {
    final ok = await _auth.skipOnboarding(currency: _currency);
    if (ok && mounted) {
      Get.offAll(() => const HomeScreen());
    }
  }

  Future<void> _continue() async {
    _auth.clearMessages();

    double? parseOptionalAmount(TextEditingController ctrl, String label) {
      final raw = ctrl.text.trim();
      if (raw.isEmpty) return null;
      final parsed = double.tryParse(raw);
      if (parsed == null || parsed < 0) {
        _auth.errorMessage.value =
            'Enter a valid non-negative amount for $label.';
        return double.nan;
      }
      return parsed;
    }

    final primaryBalance = parseOptionalAmount(
      _openingBalanceCtrl,
      'Primary Balance',
    );
    if (primaryBalance != null && primaryBalance.isNaN) return;

    final bankBalance = _includeBankAccount
        ? parseOptionalAmount(_bankBalanceCtrl, 'Bank Balance')
        : null;
    if (bankBalance != null && bankBalance.isNaN) return;

    final monthlyIncome = parseOptionalAmount(
      _monthlyIncomeCtrl,
      'Monthly Income',
    );
    if (monthlyIncome != null && monthlyIncome.isNaN) return;

    final monthlyBudget = parseOptionalAmount(
      _monthlyBudgetCtrl,
      'Monthly Budget',
    );
    if (monthlyBudget != null && monthlyBudget.isNaN) return;

    final goalTarget = parseOptionalAmount(
      _goalTargetCtrl,
      'Savings Goal Target',
    );
    if (goalTarget != null && goalTarget.isNaN) return;

    final primaryName = _walletNameCtrl.text.trim();
    if (primaryName.isEmpty && (primaryBalance ?? 0) > 0) {
      _auth.errorMessage.value =
          'Enter a Wallet Name for your primary balance.';
      return;
    }

    final bankName = _bankNameCtrl.text.trim();
    if (_includeBankAccount && bankName.isEmpty && (bankBalance ?? 0) > 0) {
      _auth.errorMessage.value =
          'Enter a Bank Name for your bank account balance.';
      return;
    }

    final goalTitle = _goalTitleCtrl.text.trim();
    if (goalTitle.isNotEmpty && (goalTarget == null || goalTarget <= 0)) {
      _auth.errorMessage.value =
          'Enter a target amount greater than 0 for "$goalTitle".';
      return;
    }
    if (goalTitle.isEmpty && (goalTarget ?? 0) > 0) {
      _auth.errorMessage.value =
          'Enter a Goal Name for your savings goal target.';
      return;
    }

    final wallets = <WalletSetupItem>[];
    if (primaryName.isNotEmpty) {
      wallets.add(
        WalletSetupItem(
          name: primaryName,
          type: _primaryWalletType,
          openingBalance: primaryBalance ?? 0.0,
        ),
      );
    }

    if (_includeBankAccount && bankName.isNotEmpty) {
      wallets.add(
        WalletSetupItem(
          name: bankName,
          type: WalletType.bank,
          openingBalance: bankBalance ?? 0.0,
        ),
      );
    }

    final setup = OnboardingSetupData(
      wallets: wallets,
      monthlyIncomeTarget: monthlyIncome,
      monthlyBudgetLimit: monthlyBudget,
      savingsGoalTitle: goalTitle.isEmpty ? null : goalTitle,
      savingsGoalTarget: goalTarget,
      currency: _currency,
    );

    final ok = await _auth.completeOnboarding(setup);
    if (ok && mounted) {
      Get.offAll(() => const HomeScreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;

    return AuthBackgroundScaffold(
      child: Obx(() {
        final name = auth.profile.value?.fullName.trim() ?? '';
        final greeting = name.isNotEmpty
            ? 'Welcome, $name!'
            : 'Welcome to Due and Dough!';

        return Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.08),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 24,
                    backgroundColor: MyLedgerTheme.softLavender,
                    child: Icon(
                      Icons.waving_hand_outlined,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          greeting,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: MyLedgerTheme.darkPurple,
                          ),
                        ),
                        const Text(
                          'Optional quick setup — you can skip or adjust anytime.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: MyLedgerTheme.subtitleInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (auth.errorMessage.value != null) ...[
                const SizedBox(height: 14),
                AuthStatusBanner(
                  message: auth.errorMessage.value!,
                  isError: true,
                ),
              ],
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                initialValue: _currency,
                decoration: const InputDecoration(
                  labelText: 'Preferred Currency',
                  prefixIcon: Icon(Icons.currency_exchange),
                  border: OutlineInputBorder(),
                ),
                items: kSupportedCurrencies
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setState(() => _currency = v ?? 'INR'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Primary Wallet / Account (Optional)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<WalletType>(
                initialValue: _primaryWalletType,
                decoration: const InputDecoration(
                  labelText: 'Account Type',
                  border: OutlineInputBorder(),
                ),
                items: WalletType.values
                    .map(
                      (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                    )
                    .toList(),
                onChanged: (v) => setState(() {
                  final nextType = v ?? WalletType.cash;
                  final currentName = _walletNameCtrl.text.trim();
                  if (currentName.isEmpty ||
                      currentName == _primaryWalletType.label) {
                    _walletNameCtrl.text = nextType.label;
                  }
                  _primaryWalletType = nextType;
                }),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _walletNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Wallet Name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _openingBalanceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Balance ($_currency)',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Add a Bank Account too',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                value: _includeBankAccount,
                onChanged: (v) => setState(() => _includeBankAccount = v),
              ),
              if (_includeBankAccount) ...[
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _bankNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Bank Name',
                          hintText: 'e.g. HDFC Savings',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _bankBalanceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Balance ($_currency)',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 8),
              const Text(
                'Monthly Income & Budget (Optional)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _monthlyIncomeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Income ($_currency)',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _monthlyBudgetCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Budget ($_currency)',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Savings Goal (Optional)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _goalTitleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Goal Name',
                        hintText: 'e.g. Emergency Fund',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _goalTargetCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Target ($_currency)',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: auth.isLoading.value ? null : _skip,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Skip'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: auth.isLoading.value ? null : _continue,
                      style: FilledButton.styleFrom(
                        backgroundColor: MyLedgerTheme.primaryPurple,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: auth.isLoading.value
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Continue',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      }),
    );
  }
}
