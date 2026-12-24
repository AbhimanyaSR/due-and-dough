import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/migration_models.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/services/local_database.dart';

/// Local-only implementation of [AuthBackend] backed by SQLite ([LocalDatabase]).
///
/// TEMPORARILY DISABLED – LOCAL ONLY MODE
/// Replaces [SupabaseAuthBackend] while Supabase authentication, Google Sign-In,
/// cloud sync, and cloud migration are temporarily disabled for offline use.
class LocalAuthBackend implements AuthBackend {
  final LocalDatabase _db;
  final _authStream = StreamController<AuthStateEvent>.broadcast();

  LocalAuthBackend({LocalDatabase? db}) : _db = db ?? LocalDatabase.instance;

  static const AuthSessionInfo defaultLocalSession = AuthSessionInfo(
    userId: LocalDatabase.localUserId,
    email: 'Offline Personal Mode',
    fullName: 'Personal Ledger',
    emailConfirmed: true,
  );

  @override
  bool get isAvailable => true;

  @override
  AuthSessionInfo? get currentSession => defaultLocalSession;

  @override
  Stream<AuthStateEvent> get authStateChanges => _authStream.stream;

  @override
  Future<AuthActionResult> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    return AuthActionResult.ok(session: defaultLocalSession);
  }

  @override
  Future<AuthActionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    return AuthActionResult.ok(session: defaultLocalSession);
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<AuthActionResult> signInWithGoogle() async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    return AuthActionResult.ok(session: defaultLocalSession);
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<void> updatePassword({required String newPassword}) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<UserProfile?> fetchProfile(String userId) async {
    return _db.fetchProfile(userId);
  }

  @override
  Future<UserProfile> ensureProfile({
    required String userId,
    required String email,
    String? fullName,
    String? avatarUrl,
  }) async {
    return _db.ensureLocalProfile(
      userId: userId,
      email: email,
      fullName: fullName,
      avatarUrl: avatarUrl,
    );
  }

  @override
  Future<UserProfile> updateProfile(UserProfile profile) async {
    return _db.upsertProfile(profile);
  }

  @override
  Future<UserProfile> uploadProfilePhoto({
    required UserProfile currentProfile,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final savedPath = await _db.saveLocalAvatarBytes(
      userId: currentProfile.userId,
      bytes: bytes,
      fileExtension: fileExtension,
      previousPath: currentProfile.avatarPath,
    );
    final updated = currentProfile.copyWith(
      avatarPath: savedPath,
      avatarUrl: null,
    );
    return _db.upsertProfile(updated);
  }

  @override
  Future<void> saveOnboardingSetup({
    required String userId,
    required OnboardingSetupData setup,
  }) async {
    // Onboarding is bypassed in local-only mode, but keep local persistence
    // working if triggered directly.
    if (setup.wallets.isNotEmpty) {
      final existing = await _db.fetchWallets();
      final existingKeys = existing.map((w) => w.dedupeKey).toSet();
      final hasPrimary = existing.any((w) => w.isPrimary);
      int seq = 0;
      for (final item in setup.wallets) {
        final key = '${item.name.trim().toLowerCase()}::${item.type.dbValue}';
        if (existingKeys.contains(key)) continue;
        existingKeys.add(key);
        await _db.upsertWallet(
          WalletAccount(
            id: 'w_${DateTime.now().microsecondsSinceEpoch}_${seq++}',
            userId: userId,
            name: item.name.trim(),
            type: item.type,
            openingBalance: item.openingBalance,
            currentBalance: item.openingBalance,
            currency: setup.currency,
            isPrimary: !hasPrimary && seq == 1,
          ),
        );
      }
    }
  }

  @override
  Future<List<WalletAccount>> fetchWallets(String userId) async {
    return _db.fetchWallets();
  }

  @override
  Future<WalletAccount> upsertWallet({
    required String userId,
    required WalletAccount wallet,
  }) async {
    final saved = wallet.copyWith(userId: userId, pendingSync: false);
    await _db.upsertWallet(saved);
    return saved;
  }

  @override
  Future<void> deleteWallet({
    required String userId,
    required String walletId,
  }) async {
    await _db.deleteWallet(walletId);
  }

  @override
  Future<List<MonthlyBudget>> fetchBudgets(String userId) async {
    return _db.fetchBudgets();
  }

  @override
  Future<MonthlyBudget> upsertBudget({
    required String userId,
    required MonthlyBudget budget,
  }) async {
    final saved = budget.copyWith(userId: userId, pendingSync: false);
    await _db.upsertBudget(saved);
    return saved;
  }

  @override
  Future<List<SavingsGoal>> fetchSavingsGoals(String userId) async {
    return _db.fetchSavingsGoals();
  }

  @override
  Future<SavingsGoal> upsertSavingsGoal({
    required String userId,
    required SavingsGoal goal,
  }) async {
    final saved = goal.copyWith(userId: userId, pendingSync: false);
    await _db.upsertSavingsGoal(saved);
    return saved;
  }

  @override
  Future<void> deleteSavingsGoal({
    required String userId,
    required String goalId,
  }) async {
    await _db.deleteSavingsGoal(goalId);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTransactions(String userId) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    return const <Map<String, dynamic>>[];
  }

  @override
  Future<void> upsertTransaction({
    required String userId,
    required Map<String, dynamic> row,
  }) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<void> deleteTransactionByClientId({
    required String userId,
    required String clientId,
  }) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<void> signOut() async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<void> deleteOwnAccount() async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
  }

  @override
  Future<bool> hasVerifiedMigration({
    required String userId,
    required String deviceMigrationKey,
  }) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    return true;
  }

  @override
  Future<LocalDataSummary> uploadAndVerifyLocalData({
    required String userId,
    required String deviceMigrationKey,
    required List<Todo> todos,
    required List<IncomeEntry> incomes,
    required List<ExpenseEntry> expenses,
    required List<BorrowedMoneyEntry> borrowed,
    required List<MoneyToReceiveEntry> moneyToReceive,
    void Function(String stepLabel)? onProgress,
  }) async {
    return LocalDataSummary(
      taskCount: todos.length,
      incomeCount: incomes.length,
      expenseCount: expenses.length,
      borrowedCount: borrowed.length,
      borrowedRepaymentCount: borrowed.fold<int>(
        0,
        (s, e) => s + e.repayments.length,
      ),
      moneyToReceiveCount: moneyToReceive.length,
      moneyToReceiveRepaymentCount: moneyToReceive.fold<int>(
        0,
        (s, e) => s + e.repayments.length,
      ),
    );
  }
}
