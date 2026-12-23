import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/migration_models.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/screens/auth/forgot_password_screen.dart';
import 'package:todo_app/screens/auth/login_screen.dart';
import 'package:todo_app/screens/auth/welcome_screen.dart';
import 'package:todo_app/screens/profile/profile_screen.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/widgets/migration_prompt_dialog.dart';

class FakeUserAccount {
  final String userId;
  final String email;
  final String fullName;
  String password;
  bool emailConfirmed;

  FakeUserAccount({
    required this.userId,
    required this.email,
    required this.fullName,
    required this.password,
    this.emailConfirmed = true,
  });
}

class FakeAuthBackend implements AuthBackend {
  final _authStream = StreamController<AuthStateEvent>.broadcast();
  final Map<String, FakeUserAccount> usersByEmail = {};
  final Map<String, UserProfile> profilesByUserId = {};
  final Map<String, List<WalletSetupItem>> walletsByUserId = {};
  final Map<String, List<WalletAccount>> walletAccountsByUserId = {};
  final Map<String, List<MonthlyBudget>> budgetsByUserId = {};
  final Map<String, List<SavingsGoal>> goalsByUserId = {};
  final Map<String, List<Map<String, dynamic>>> tasksByUserId = {};
  final Map<String, List<Map<String, dynamic>>> txByUserId = {};
  final Map<String, List<Map<String, dynamic>>> borrowedByUserId = {};
  final Map<String, List<Map<String, dynamic>>> mtrByUserId = {};
  final Map<String, Set<String>> verifiedMigrationKeysByUser = {};
  final Map<String, Uint8List> storedPhotos = {};

  AuthSessionInfo? _currentSession;
  bool requireEmailVerificationOnSignUp = true;
  bool cancelNextGoogleSignIn = false;
  bool failNextMigration = false;
  bool failNextStorageDelete = false;
  Duration? deleteAccountDelay;
  int googleEnsureCalls = 0;
  int uploadPhotoCount = 0;
  int deleteOwnAccountCalls = 0;
  String? lastResetEmailRequested;

  @override
  bool get isAvailable => true;

  @override
  AuthSessionInfo? get currentSession => _currentSession;

  @override
  Stream<AuthStateEvent> get authStateChanges => _authStream.stream;

  void seedActiveSession(AuthSessionInfo session) {
    _currentSession = session;
  }

  void emitRecovery(AuthSessionInfo session) {
    _currentSession = session;
    _authStream.add(
      AuthStateEvent(kind: AuthEventKind.passwordRecovery, session: session),
    );
  }

  @override
  Future<AuthActionResult> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (usersByEmail.containsKey(cleanEmail)) {
      return AuthActionResult.failure(
        'An account with this email already exists.',
      );
    }

    final userId = 'user_${usersByEmail.length + 1}';
    usersByEmail[cleanEmail] = FakeUserAccount(
      userId: userId,
      email: cleanEmail,
      fullName: fullName,
      password: password,
      emailConfirmed: !requireEmailVerificationOnSignUp,
    );

    if (requireEmailVerificationOnSignUp) {
      return AuthActionResult.ok(needsEmailVerification: true);
    }

    final session = AuthSessionInfo(
      userId: userId,
      email: cleanEmail,
      fullName: fullName,
      emailConfirmed: true,
    );
    _currentSession = session;
    await ensureProfile(userId: userId, email: cleanEmail, fullName: fullName);
    return AuthActionResult.ok(session: session);
  }

  void confirmEmail(String email) {
    final acc = usersByEmail[email.trim().toLowerCase()];
    if (acc != null) acc.emailConfirmed = true;
  }

  @override
  Future<AuthActionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final acc = usersByEmail[email.trim().toLowerCase()];
    if (acc == null || acc.password != password) {
      return AuthActionResult.failure('Incorrect email or password.');
    }
    if (!acc.emailConfirmed) {
      return AuthActionResult.failure(
        'Please verify your email address before signing in.',
      );
    }
    final session = AuthSessionInfo(
      userId: acc.userId,
      email: acc.email,
      fullName: acc.fullName,
      emailConfirmed: true,
    );
    _currentSession = session;
    return AuthActionResult.ok(session: session);
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {}

  @override
  Future<AuthActionResult> signInWithGoogle() async {
    if (cancelNextGoogleSignIn) {
      cancelNextGoogleSignIn = false;
      return AuthActionResult.cancelled();
    }
    const email = 'google.user@gmail.com';
    final existing = usersByEmail[email];
    final userId = existing?.userId ?? 'google_user_1';
    usersByEmail.putIfAbsent(
      email,
      () => FakeUserAccount(
        userId: userId,
        email: email,
        fullName: 'Google User',
        password: '',
        emailConfirmed: true,
      ),
    );
    final session = AuthSessionInfo(
      userId: userId,
      email: email,
      fullName: 'Google User',
      emailConfirmed: true,
    );
    _currentSession = session;
    await ensureProfile(userId: userId, email: email, fullName: 'Google User');
    return AuthActionResult.ok(session: session);
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    lastResetEmailRequested = email.trim();
  }

  @override
  Future<void> updatePassword({required String newPassword}) async {
    final s = _currentSession;
    if (s == null) throw StateError('Not signed in');
    final acc = usersByEmail[s.email.toLowerCase()];
    if (acc != null) acc.password = newPassword;
  }

  @override
  Future<UserProfile?> fetchProfile(String userId) async {
    if (_currentSession?.userId != userId) {
      // Simulate RLS blocking cross-user profile reads
      return null;
    }
    return profilesByUserId[userId];
  }

  @override
  Future<UserProfile> ensureProfile({
    required String userId,
    required String email,
    String? fullName,
    String? avatarUrl,
  }) async {
    googleEnsureCalls++;
    final existing = profilesByUserId[userId];
    if (existing != null) return existing;

    final created = UserProfile(
      id: userId,
      userId: userId,
      fullName: fullName ?? 'Due and Dough User',
      email: email,
      avatarUrl: avatarUrl,
      currency: 'INR',
      language: 'English',
      country: 'India',
      onboardingCompleted: false,
    );
    profilesByUserId[userId] = created;
    return created;
  }

  @override
  Future<UserProfile> updateProfile(UserProfile profile) async {
    if (_currentSession?.userId != profile.userId) {
      throw StateError('RLS violation: cannot update another user profile');
    }
    profilesByUserId[profile.userId] = profile;
    return profile;
  }

  @override
  Future<UserProfile> uploadProfilePhoto({
    required UserProfile currentProfile,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    if (_currentSession?.userId != currentProfile.userId) {
      throw StateError('RLS violation');
    }
    uploadPhotoCount++;
    final path =
        '${currentProfile.userId}/avatar_$uploadPhotoCount.$fileExtension';
    storedPhotos[path] = bytes;
    final updated = currentProfile.copyWith(
      avatarPath: path,
      avatarUrl: 'https://example.supabase.co/storage/$path',
    );
    profilesByUserId[currentProfile.userId] = updated;
    return updated;
  }

  int _fakeUuidCounter = 0;

  String _nextFakeUuid() {
    _fakeUuidCounter++;
    final hex = _fakeUuidCounter.toRadixString(16).padLeft(12, '0');
    return '00000000-0000-4000-8000-$hex';
  }

  @override
  Future<void> saveOnboardingSetup({
    required String userId,
    required OnboardingSetupData setup,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    walletsByUserId[userId] = setup.wallets;

    final existingWallets = walletAccountsByUserId.putIfAbsent(
      userId,
      () => [],
    );
    final existingWalletKeys = existingWallets.map((w) => w.dedupeKey).toSet();
    final hasPrimary = existingWallets.any((w) => w.isPrimary);

    for (final w in setup.wallets) {
      final key = '${w.name.trim().toLowerCase()}::${w.type.dbValue}';
      if (existingWalletKeys.contains(key)) continue;
      existingWalletKeys.add(key);
      existingWallets.add(
        WalletAccount(
          id: _nextFakeUuid(),
          userId: userId,
          name: w.name.trim(),
          type: w.type,
          openingBalance: w.openingBalance,
          currentBalance: w.openingBalance,
          currency: setup.currency,
          isPrimary: !hasPrimary && existingWallets.isEmpty,
        ),
      );
    }

    if ((setup.monthlyIncomeTarget ?? 0) > 0 ||
        (setup.monthlyBudgetLimit ?? 0) > 0) {
      final now = DateTime.now();
      final mKey = monthKeyFor(now);
      final userBudgets = budgetsByUserId.putIfAbsent(userId, () => []);
      userBudgets.removeWhere(
        (b) => b.monthKey == mKey && b.category == 'Overall',
      );
      userBudgets.add(
        MonthlyBudget(
          id: _nextFakeUuid(),
          userId: userId,
          monthKey: mKey,
          category: 'Overall',
          monthlyIncomeTarget: setup.monthlyIncomeTarget ?? 0.0,
          monthlyBudgetLimit: setup.monthlyBudgetLimit ?? 0.0,
          currency: setup.currency,
        ),
      );
    }

    if ((setup.savingsGoalTarget ?? 0) > 0 &&
        (setup.savingsGoalTitle?.trim().isNotEmpty ?? false)) {
      final cleanTitle = setup.savingsGoalTitle!.trim();
      final userGoals = goalsByUserId.putIfAbsent(userId, () => []);
      if (!userGoals.any((g) => g.dedupeKey == cleanTitle.toLowerCase())) {
        userGoals.add(
          SavingsGoal(
            id: _nextFakeUuid(),
            userId: userId,
            title: cleanTitle,
            targetAmount: setup.savingsGoalTarget!,
            currentAmount: 0.0,
            currency: setup.currency,
          ),
        );
      }
    }
  }

  @override
  Future<List<WalletAccount>> fetchWallets(String userId) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    return List<WalletAccount>.from(walletAccountsByUserId[userId] ?? const []);
  }

  @override
  Future<WalletAccount> upsertWallet({
    required String userId,
    required WalletAccount wallet,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    final list = walletAccountsByUserId.putIfAbsent(userId, () => []);
    final idx = list.indexWhere((w) => w.id == wallet.id);
    final saved = idx != -1
        ? wallet.copyWith(userId: userId, pendingSync: false)
        : wallet.copyWith(
            id: wallet.id.startsWith('00000000-') ? wallet.id : _nextFakeUuid(),
            userId: userId,
            pendingSync: false,
          );
    if (idx != -1) {
      list[idx] = saved;
    } else {
      list.add(saved);
    }
    return saved;
  }

  @override
  Future<void> deleteWallet({
    required String userId,
    required String walletId,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    walletAccountsByUserId[userId]?.removeWhere((w) => w.id == walletId);
  }

  @override
  Future<List<MonthlyBudget>> fetchBudgets(String userId) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    return List<MonthlyBudget>.from(budgetsByUserId[userId] ?? const []);
  }

  @override
  Future<MonthlyBudget> upsertBudget({
    required String userId,
    required MonthlyBudget budget,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    final list = budgetsByUserId.putIfAbsent(userId, () => []);
    final idx = list.indexWhere((b) => b.uniqueKey == budget.uniqueKey);
    final saved = budget.copyWith(
      id: idx != -1 ? list[idx].id : _nextFakeUuid(),
      userId: userId,
      pendingSync: false,
    );
    if (idx != -1) {
      list[idx] = saved;
    } else {
      list.add(saved);
    }
    return saved;
  }

  @override
  Future<List<SavingsGoal>> fetchSavingsGoals(String userId) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    return List<SavingsGoal>.from(goalsByUserId[userId] ?? const []);
  }

  @override
  Future<SavingsGoal> upsertSavingsGoal({
    required String userId,
    required SavingsGoal goal,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    final list = goalsByUserId.putIfAbsent(userId, () => []);
    final idx = list.indexWhere((g) => g.id == goal.id);
    final saved = idx != -1
        ? goal.copyWith(userId: userId, pendingSync: false)
        : goal.copyWith(
            id: goal.id.startsWith('00000000-') ? goal.id : _nextFakeUuid(),
            userId: userId,
            pendingSync: false,
          );
    if (idx != -1) {
      list[idx] = saved;
    } else {
      list.add(saved);
    }
    return saved;
  }

  @override
  Future<void> deleteSavingsGoal({
    required String userId,
    required String goalId,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    goalsByUserId[userId]?.removeWhere((g) => g.id == goalId);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTransactions(String userId) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    return List<Map<String, dynamic>>.from(txByUserId[userId] ?? const []);
  }

  @override
  Future<void> upsertTransaction({
    required String userId,
    required Map<String, dynamic> row,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    final list = txByUserId.putIfAbsent(userId, () => []);
    final cid = row['client_id']?.toString() ?? '';
    list.removeWhere((r) => r['client_id']?.toString() == cid);
    list.add({...row, 'user_id': userId});
  }

  @override
  Future<void> deleteTransactionByClientId({
    required String userId,
    required String clientId,
  }) async {
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation');
    }
    txByUserId[userId]?.removeWhere(
      (r) => r['client_id']?.toString() == clientId,
    );
  }

  @override
  Future<void> signOut() async {
    _currentSession = null;
  }

  @override
  Future<void> deleteOwnAccount() async {
    deleteOwnAccountCalls++;
    final uid = _currentSession?.userId;
    if (uid == null) throw StateError('Not signed in');
    if (deleteAccountDelay != null) {
      await Future<void>.delayed(deleteAccountDelay!);
    }
    if (failNextStorageDelete) {
      failNextStorageDelete = false;
      throw StateError(
        'Failed to delete user storage files: simulated storage error',
      );
    }

    // Remove only user-scoped storage objects (including nested folders).
    storedPhotos.removeWhere((k, _) => k.startsWith('$uid/'));

    // Remove user DB records and auth user only after storage succeeds.
    final email = _currentSession!.email.toLowerCase();
    usersByEmail.remove(email);
    profilesByUserId.remove(uid);
    walletsByUserId.remove(uid);
    walletAccountsByUserId.remove(uid);
    budgetsByUserId.remove(uid);
    goalsByUserId.remove(uid);
    tasksByUserId.remove(uid);
    txByUserId.remove(uid);
    borrowedByUserId.remove(uid);
    mtrByUserId.remove(uid);
    verifiedMigrationKeysByUser.remove(uid);
    _currentSession = null;
  }

  @override
  Future<bool> hasVerifiedMigration({
    required String userId,
    required String deviceMigrationKey,
  }) async {
    return verifiedMigrationKeysByUser[userId]?.contains(deviceMigrationKey) ??
        false;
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
    if (_currentSession?.userId != userId) {
      throw StateError('RLS violation: mismatched userId');
    }

    onProgress?.call('Uploading tasks...');
    final existingTasks = <String, Map<String, dynamic>>{
      for (final row in tasksByUserId[userId] ?? const [])
        row['client_id'].toString(): row,
    };
    for (int i = 0; i < todos.length; i++) {
      final t = todos[i];
      final cid = t.id.isNotEmpty ? t.id : 'legacy_task_$i';
      existingTasks[cid] = {
        'user_id': userId,
        'client_id': cid,
        'title': t.text,
      };
    }
    tasksByUserId[userId] = existingTasks.values.toList();

    if (failNextMigration) {
      failNextMigration = false;
      throw const SocketException('Simulated network drop mid-migration');
    }

    onProgress?.call('Uploading transactions...');
    final existingTx = <String, Map<String, dynamic>>{
      for (final row in txByUserId[userId] ?? const [])
        row['client_id'].toString(): row,
    };
    for (final inc in incomes) {
      existingTx['inc_${inc.id}'] = {
        'user_id': userId,
        'client_id': 'inc_${inc.id}',
        'amount': inc.amount,
      };
    }
    for (final exp in expenses) {
      existingTx['exp_${exp.id}'] = {
        'user_id': userId,
        'client_id': 'exp_${exp.id}',
        'amount': exp.amount,
      };
    }
    txByUserId[userId] = existingTx.values.toList();

    borrowedByUserId[userId] = borrowed
        .map((b) => {'user_id': userId, 'client_id': b.id, 'amount': b.amount})
        .toList();
    mtrByUserId[userId] = moneyToReceive
        .map((m) => {'user_id': userId, 'client_id': m.id, 'amount': m.amount})
        .toList();

    verifiedMigrationKeysByUser
        .putIfAbsent(userId, () => <String>{})
        .add(deviceMigrationKey);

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'auth_test_container_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  late GetStorage storage;
  late FakeAuthBackend backend;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_auth_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return tempDir.path;
        });
    await GetStorage.init();
  });

  tearDownAll(() async {
    try {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    storage = await createTestStorage();
    backend = FakeAuthBackend();
  });

  group('Authentication, Profile & Data Isolation Unit Tests', () {
    test(
      'email registration requires verification, login succeeds after verify, and session restores on restart',
      () async {
        var auth = Get.put(AuthController(backend: backend, storage: storage));

        // Register with email verification required
        final regRes = await auth.signUpWithEmail(
          fullName: 'Aarav Sharma',
          email: 'aarav@example.com',
          password: 'Password123',
        );
        expect(regRes.success, isTrue);
        expect(regRes.needsEmailVerification, isTrue);
        expect(auth.authState.value, AuthGateState.unauthenticated);

        // Login before verification fails cleanly
        final preVerifyLogin = await auth.signInWithEmail(
          email: 'aarav@example.com',
          password: 'Password123',
        );
        expect(preVerifyLogin.success, isFalse);
        expect(auth.errorMessage.value, contains('verify'));

        // Verify email and sign in -> routes to Onboarding
        backend.confirmEmail('aarav@example.com');
        final loginRes = await auth.signInWithEmail(
          email: 'aarav@example.com',
          password: 'Password123',
        );
        expect(loginRes.success, isTrue);
        expect(auth.authState.value, AuthGateState.needsOnboarding);
        expect(auth.profile.value?.currency, 'INR');

        // Complete onboarding -> routes to Authenticated
        final onboardOk = await auth.completeOnboarding(
          const OnboardingSetupData(
            wallets: [
              WalletSetupItem(
                name: 'Cash Wallet',
                type: WalletType.cash,
                openingBalance: 2500,
              ),
            ],
            monthlyIncomeTarget: 50000,
            monthlyBudgetLimit: 25000,
            savingsGoalTitle: 'Emergency Fund',
            savingsGoalTarget: 100000,
            currency: 'INR',
          ),
        );
        expect(onboardOk, isTrue);
        expect(auth.authState.value, AuthGateState.authenticated);

        // Simulate app restart & session restoration
        Get.reset();
        Get.testMode = true;
        auth = Get.put(AuthController(backend: backend, storage: storage));
        final restoredState = await auth.restoreSession();
        expect(restoredState, AuthGateState.authenticated);
        expect(auth.profile.value?.fullName, 'Aarav Sharma');
      },
    );

    test(
      'Google Sign-In handles cancellation, creates profile once, and avoids duplicate profiles on re-login',
      () async {
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );

        backend.cancelNextGoogleSignIn = true;
        final cancelled = await auth.signInWithGoogle();
        expect(cancelled.cancelled, isTrue);
        expect(auth.isAuthenticated, isFalse);

        final firstSignIn = await auth.signInWithGoogle();
        expect(firstSignIn.success, isTrue);
        expect(backend.profilesByUserId.length, 1);

        await auth.completeOnboarding(const OnboardingSetupData());
        await auth.signOut();
        expect(auth.authState.value, AuthGateState.unauthenticated);

        // Returning Google user keeps existing profile without duplicate creation or losing onboarding state
        final secondSignIn = await auth.signInWithGoogle();
        expect(secondSignIn.success, isTrue);
        expect(backend.profilesByUserId.length, 1);
        expect(auth.authState.value, AuthGateState.authenticated);
      },
    );

    test(
      'password reset request, recovery deep link password update, profile edit, photo upload, and account deletion',
      () async {
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        backend.requireEmailVerificationOnSignUp = false;
        await auth.signUpWithEmail(
          fullName: 'Meera Nair',
          email: 'meera@example.com',
          password: 'OldPassword1',
        );

        final resetSent = await auth.sendPasswordReset('meera@example.com');
        expect(resetSent, isTrue);
        expect(backend.lastResetEmailRequested, 'meera@example.com');

        // Deep-link password recovery event allows setting new password
        backend.emitRecovery(auth.session.value!);
        await Future<void>.delayed(Duration.zero);
        expect(auth.isPasswordRecovery.value, isTrue);
        final pwUpdated = await auth.changePassword('NewPassword99');
        expect(pwUpdated, isTrue);
        expect(auth.isPasswordRecovery.value, isFalse);

        // Edit profile & upload photo
        final edited = await auth.updateProfile(
          auth.profile.value!.copyWith(
            mobileNumber: '+91 9876543210',
            country: 'India',
            currency: 'INR',
            language: 'Hindi',
          ),
        );
        expect(edited, isTrue);
        expect(auth.profile.value?.mobileNumber, '+91 9876543210');

        final photoOk = await auth.uploadProfilePhoto(
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          fileExtension: 'jpg',
        );
        expect(photoOk, isTrue);
        expect(auth.profile.value?.avatarUrl, contains('avatar_1.jpg'));

        // Delete account cleans up profile, storage photo, and signs out
        final userId = auth.session.value!.userId;
        final deleted = await auth.deleteAccount();
        expect(deleted, isTrue);
        expect(auth.authState.value, AuthGateState.unauthenticated);
        expect(backend.profilesByUserId.containsKey(userId), isFalse);
        expect(backend.storedPhotos.isEmpty, isTrue);
      },
    );

    test(
      'two different accounts cannot access or modify each other profile or data',
      () async {
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        backend.requireEmailVerificationOnSignUp = false;

        await auth.signUpWithEmail(
          fullName: 'User One',
          email: 'one@example.com',
          password: 'Password123',
        );
        final user1Id = auth.session.value!.userId;
        await auth.signOut();

        await auth.signUpWithEmail(
          fullName: 'User Two',
          email: 'two@example.com',
          password: 'Password123',
        );
        final user2Id = auth.session.value!.userId;
        expect(user1Id, isNot(user2Id));

        // User Two cannot fetch User One's profile
        expect(await backend.fetchProfile(user1Id), isNull);

        // User Two cannot update User One's profile via AuthController or backend
        final hackedUpdate = await auth.updateProfile(
          UserProfile(
            id: user1Id,
            userId: user1Id,
            fullName: 'Hacked',
            email: 'one@example.com',
          ),
        );
        expect(hackedUpdate, isFalse);
        expect(auth.errorMessage.value, contains('Unauthorized'));
        expect(backend.profilesByUserId[user1Id]?.fullName, 'User One');
      },
    );

    test(
      'local GetStorage data migration preserves local records, retries safely after interruption, and prevents duplicate migration',
      () async {
        final todoCtrl = Get.put(TodoController(storage: storage));
        final financeCtrl = Get.put(FinanceController(storage: storage));
        final borrowedCtrl = Get.put(BorrowedMoneyController(storage: storage));
        final mtrCtrl = Get.put(MoneyToReceiveController(storage: storage));

        todoCtrl.addTodo(text: 'Pay rent');
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 25000,
          date: DateTime(2026, 12, 1),
        );
        financeCtrl.addExpense(
          title: 'Groceries',
          category: 'Food',
          amount: 1800,
          date: DateTime(2026, 12, 2),
        );
        borrowedCtrl.addBorrowed(
          personName: 'Rahul',
          amount: 500,
          borrowedDate: DateTime(2026, 12, 3),
        );
        mtrCtrl.addLent(
          personName: 'Sonia',
          amount: 1200,
          givenDate: DateTime(2026, 12, 4),
        );

        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        backend.requireEmailVerificationOnSignUp = false;
        await auth.signUpWithEmail(
          fullName: 'Migrator',
          email: 'migrator@example.com',
          password: 'Password123',
        );
        final userId = auth.session.value!.userId;

        final migration = Get.put(
          MigrationController(backend: backend, storage: storage),
        );
        expect(await migration.shouldPromptMigration(userId), isTrue);

        // Simulate interruption mid-migration
        backend.failNextMigration = true;
        final firstAttempt = await migration.runMigration(userId);
        expect(firstAttempt, isFalse);
        expect(migration.checkpoint.value?.status, MigrationStatus.failed);
        // Local GetStorage records are untouched!
        expect(todoCtrl.todos.length, 1);
        expect(financeCtrl.incomes.length, 1);

        // Safe retry finishes and verifies without creating duplicates
        final retryAttempt = await migration.runMigration(userId);
        expect(retryAttempt, isTrue);
        expect(
          migration.checkpoint.value?.status,
          MigrationStatus.verifiedCompleted,
        );
        expect(backend.tasksByUserId[userId]?.length, 1);
        expect(backend.txByUserId[userId]?.length, 2);
        expect(backend.borrowedByUserId[userId]?.length, 1);
        expect(backend.mtrByUserId[userId]?.length, 1);

        // Duplicate prompt is prevented
        expect(await migration.shouldPromptMigration(userId), isFalse);

        // Local records remain preserved
        expect(storage.read<List>('todos')?.length, 1);
        expect(storage.read<List>('finance_incomes')?.length, 1);
      },
    );
  });

  group('Auth, Onboarding & Profile Widget Tests', () {
    testWidgets(
      'WelcomeScreen -> RegisterScreen validates form and shows email verification screen',
      (tester) async {
        Get.put(AuthController(backend: backend, storage: storage));

        await tester.pumpWidget(const GetMaterialApp(home: WelcomeScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Due and Dough', findRichText: true), findsOneWidget);
        expect(
          find.text('Your Money. Your Records. Your Control.'),
          findsOneWidget,
        );
        expect(find.text('Create Account'), findsOneWidget);
        expect(find.text('Login'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);

        await tester.tap(find.text('Create Account'));
        await tester.pumpAndSettle();

        // Trigger validation when empty
        final createBtn = find.widgetWithText(FilledButton, 'Create Account');
        await tester.ensureVisible(createBtn);
        await tester.tap(createBtn);
        await tester.pumpAndSettle();
        expect(find.text('Enter your full name'), findsOneWidget);
        expect(
          find.text('Please accept the Terms and Privacy Policy to continue.'),
          findsOneWidget,
        );

        // Fill valid registration form
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Full Name *'),
          'Riya Sen',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Email Address *'),
          'riya@example.com',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Password *'),
          'StrongPass1',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Confirm Password *'),
          'StrongPass1',
        );
        final termsBox = find.byType(CheckboxListTile);
        await tester.ensureVisible(termsBox);
        await tester.tap(termsBox);
        await tester.pumpAndSettle();

        await tester.ensureVisible(createBtn);
        await tester.tap(createBtn);
        await tester.pumpAndSettle();

        expect(find.text('Verify Your Email'), findsOneWidget);
        expect(find.text('Resend Verification Email'), findsOneWidget);
      },
    );

    testWidgets(
      'LoginScreen, ForgotPasswordScreen, OnboardingScreen, and ProfileScreen render and interact cleanly',
      (tester) async {
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        backend.requireEmailVerificationOnSignUp = false;
        await auth.signUpWithEmail(
          fullName: 'Vikram Rao',
          email: 'vikram@example.com',
          password: 'Password123',
        );
        await auth.signOut();

        await tester.pumpWidget(const GetMaterialApp(home: LoginScreen()));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Email Address *'),
          'vikram@example.com',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Password *'),
          'Password123',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Login'));
        await tester.pumpAndSettle();

        // Should land on OnboardingScreen with user's name
        expect(find.text('Welcome, Vikram Rao!'), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget);
        expect(find.text('Continue'), findsOneWidget);

        await tester.ensureVisible(find.text('Skip'));
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();
        expect(find.text('My Tasks'), findsOneWidget);

        // Open ProfileScreen
        Get.offAll(() => const ProfileScreen());
        await tester.pumpAndSettle();

        expect(find.text('Vikram Rao'), findsWidgets);
        expect(find.text('vikram@example.com'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Change Password'), findsOneWidget);
        expect(find.text('Log Out'), findsOneWidget);
        expect(find.text('Delete Account'), findsOneWidget);

        // Open ForgotPasswordScreen directly
        Get.offAll(() => const ForgotPasswordScreen());
        await tester.pumpAndSettle();
        expect(find.text('Reset Your Password'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Migration prompt dialog runs verified migration and preserves local records',
      (tester) async {
        final todoCtrl = Get.put(TodoController(storage: storage));
        todoCtrl.addTodo(text: 'Offline task');

        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        backend.requireEmailVerificationOnSignUp = false;
        await auth.signUpWithEmail(
          fullName: 'Sync User',
          email: 'sync@example.com',
          password: 'Password123',
        );
        await auth.skipOnboarding();
        final userId = auth.session.value!.userId;

        final migration = Get.put(
          MigrationController(backend: backend, storage: storage),
        );

        await tester.pumpWidget(
          GetMaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showLocalDataMigrationDialog(
                    ctx,
                    userId: userId,
                    migrationController: migration,
                  ),
                  child: const Text('Open Migration'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Migration'));
        await tester.pumpAndSettle();

        expect(find.text('Sync Existing Device Records?'), findsOneWidget);
        await tester.tap(find.text('Migrate Now'));
        await tester.pumpAndSettle();

        expect(find.text('Migration Complete'), findsOneWidget);
        expect(backend.tasksByUserId[userId]?.length, 1);
        expect(todoCtrl.todos.length, 1);
      },
    );

    test(
      'account deletion handles no photos, nested storage folders, storage failures without partial deletion, duplicate prevention, and cross-user isolation',
      () async {
        backend.requireEmailVerificationOnSignUp = false;
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        final todoCtrl = Get.put(TodoController(storage: storage));
        final financeCtrl = Get.put(
          FinanceController(storage: storage, backend: backend),
        );

        // User 1 signs up and has profile photo + nested storage files
        await auth.signUpWithEmail(
          fullName: 'User One',
          email: 'user1_del@example.com',
          password: 'Password123',
        );
        final user1Id = auth.session.value!.userId;
        await auth.uploadProfilePhoto(
          bytes: Uint8List.fromList([1, 2, 3]),
          fileExtension: 'jpg',
        );
        backend.storedPhotos['$user1Id/nested/receipts/2026/bill.png'] =
            Uint8List.fromList([4, 5]);
        backend.storedPhotos['shared/public_banner.png'] = Uint8List.fromList([
          9,
        ]);
        await auth.signOut();

        // User 2 signs up and creates own data + storage file
        await auth.signUpWithEmail(
          fullName: 'User Two',
          email: 'user2_del@example.com',
          password: 'Password123',
        );
        final user2Id = auth.session.value!.userId;
        await auth.completeOnboarding(
          const OnboardingSetupData(
            wallets: [
              WalletSetupItem(
                name: 'User 2 Cash',
                type: WalletType.cash,
                openingBalance: 500,
              ),
            ],
            monthlyBudgetLimit: 4000,
            savingsGoalTitle: 'User 2 Goal',
            savingsGoalTarget: 10000,
          ),
        );
        await auth.uploadProfilePhoto(
          bytes: Uint8List.fromList([7, 8]),
          fileExtension: 'png',
        );
        backend.storedPhotos['$user2Id/nested/folder/doc.pdf'] =
            Uint8List.fromList([6]);
        todoCtrl.addTodo(text: 'User 2 task');
        financeCtrl.addIncome(
          title: 'Salary',
          amount: 1000,
          date: DateTime(2026, 12, 1),
        );

        // Simulate Storage deletion failure -> must abort cleanly and preserve DB + GetStorage + Auth
        backend.failNextStorageDelete = true;
        final failedDelete = await auth.deleteAccount();
        expect(failedDelete, isFalse);
        expect(auth.errorMessage.value, contains('storage'));
        expect(auth.isAuthenticated, isTrue);
        expect(backend.profilesByUserId.containsKey(user2Id), isTrue);
        expect(backend.walletAccountsByUserId[user2Id]?.length, 1);
        expect(backend.budgetsByUserId[user2Id]?.length, 1);
        expect(backend.goalsByUserId[user2Id]?.length, 1);
        expect(todoCtrl.todos.length, 1);
        expect(storage.read<List>('todos')?.length, 1);

        // Retry with slight delay and trigger duplicate concurrent call -> only 1 backend call runs
        backend.deleteAccountDelay = const Duration(milliseconds: 20);
        final prevCalls = backend.deleteOwnAccountCalls;
        final results = await Future.wait([
          auth.deleteAccount(),
          auth.deleteAccount(),
        ]);
        expect(results.where((r) => r).length, 1);
        expect(backend.deleteOwnAccountCalls, prevCalls + 1);

        // User 2 auth, DB records, nested storage files, and GetStorage data are gone
        expect(auth.authState.value, AuthGateState.unauthenticated);
        expect(
          backend.usersByEmail.containsKey('user2_del@example.com'),
          isFalse,
        );
        expect(backend.profilesByUserId.containsKey(user2Id), isFalse);
        expect(backend.walletAccountsByUserId[user2Id], isNull);
        expect(backend.budgetsByUserId[user2Id], isNull);
        expect(backend.goalsByUserId[user2Id], isNull);
        expect(
          backend.storedPhotos.keys.any((k) => k.startsWith('$user2Id/')),
          isFalse,
        );
        expect(todoCtrl.todos, isEmpty);
        expect(financeCtrl.incomes, isEmpty);
        expect(storage.read('todos'), isNull);
        expect(storage.read('finance_incomes'), isNull);
        expect(storage.read(AuthController.activeCurrencyKey), isNull);

        // User 1 and shared files remain completely untouched!
        expect(
          backend.usersByEmail.containsKey('user1_del@example.com'),
          isTrue,
        );
        expect(backend.profilesByUserId.containsKey(user1Id), isTrue);
        expect(
          backend.storedPhotos.containsKey(
            '$user1Id/nested/receipts/2026/bill.png',
          ),
          isTrue,
        );
        expect(
          backend.storedPhotos.containsKey('shared/public_banner.png'),
          isTrue,
        );

        // Also test account deletion with NO profile photos / uploaded files
        backend.deleteAccountDelay = null;
        await auth.signUpWithEmail(
          fullName: 'No Photo User',
          email: 'nophoto@example.com',
          password: 'Password123',
        );
        final noPhotoId = auth.session.value!.userId;
        expect(
          backend.storedPhotos.keys.any((k) => k.startsWith('$noPhotoId/')),
          isFalse,
        );
        expect(await auth.deleteAccount(), isTrue);
        expect(
          backend.usersByEmail.containsKey('nophoto@example.com'),
          isFalse,
        );
        expect(backend.profilesByUserId.containsKey(noPhotoId), isFalse);
      },
    );

    testWidgets(
      'ProfileScreen delete confirmation handles storage error retry and navigates to WelcomeScreen on success',
      (tester) async {
        backend.requireEmailVerificationOnSignUp = false;
        final auth = Get.put(
          AuthController(backend: backend, storage: storage),
        );
        final todoCtrl = Get.put(TodoController(storage: storage));
        todoCtrl.addTodo(text: 'Local task before delete');

        await auth.signUpWithEmail(
          fullName: 'Tara Mehta',
          email: 'tara@example.com',
          password: 'Password123',
        );
        await auth.skipOnboarding();

        await tester.pumpWidget(const GetMaterialApp(home: ProfileScreen()));
        await tester.pumpAndSettle();

        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();

        // Trigger failure first
        backend.failNextStorageDelete = true;
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();

        expect(find.text('Delete Account Permanently?'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Type DELETE to confirm'),
          'DELETE',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Delete Account'));
        await tester.pumpAndSettle();

        // Still on ProfileScreen with error banner and local data intact
        expect(find.text('Profile & Account'), findsOneWidget);
        expect(auth.errorMessage.value, contains('Account deletion failed'));
        await tester.drag(find.byType(ListView), const Offset(0, 600));
        await tester.pumpAndSettle();
        expect(find.textContaining('Account deletion failed'), findsOneWidget);
        expect(todoCtrl.todos.length, 1);

        // Retry and succeed -> navigates to WelcomeScreen and clears local data
        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Type DELETE to confirm'),
          'DELETE',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Delete Account'));
        await tester.pumpAndSettle();

        expect(find.text('Create Account'), findsOneWidget);
        expect(auth.isAuthenticated, isFalse);
        expect(todoCtrl.todos, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
