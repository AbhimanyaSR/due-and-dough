import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/config/supabase_config.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/screens/auth/forgot_password_screen.dart';
import 'package:todo_app/screens/auth/welcome_screen.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/screens/onboarding/onboarding_screen.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/supabase_service.dart';

enum AuthGateState { unauthenticated, needsOnboarding, authenticated }

class AuthController extends GetxController {
  static const String activeCurrencyKey = 'myledger_active_currency';

  final AuthBackend _backend;
  final GetStorage _storage;

  final authState = AuthGateState.unauthenticated.obs;
  final session = Rxn<AuthSessionInfo>();
  final profile = Rxn<UserProfile>();
  final isLoading = false.obs;
  final isDeletingAccount = false.obs;
  final errorMessage = RxnString();
  final infoMessage = RxnString();
  final pendingVerificationEmail = RxnString();
  final isPasswordRecovery = false.obs;

  StreamSubscription<AuthStateEvent>? _authSub;

  // TEMPORARILY DISABLED – LOCAL ONLY MODE
  // Default to LocalAuthBackend for offline personal-use mode.
  // Inject SupabaseAuthBackend() to re-enable Supabase auth & Google Sign-In.
  AuthController({AuthBackend? backend, GetStorage? storage})
    : _backend = backend ?? LocalAuthBackend(),
      _storage = storage ?? GetStorage();

  bool get isLocalOnlyMode => _backend is LocalAuthBackend;
  bool get isSupabaseConfigured => !isLocalOnlyMode && _backend.isAvailable;
  String get configurationErrorMessage =>
      SupabaseService.instance.initializationError ??
      SupabaseConfig.validateConfiguration() ??
      'Supabase is not configured. Provide SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in config/supabase.local.json or via --dart-define-from-file.';
  bool get isAuthenticated => session.value != null;
  String get currentCurrency =>
      profile.value?.currency ??
      _storage.read<String>(activeCurrencyKey) ??
      'INR';

  @override
  void onInit() {
    super.onInit();
    _authSub = _backend.authStateChanges.listen(_handleAuthEvent);
  }

  @override
  void onClose() {
    _authSub?.cancel();
    super.onClose();
  }

  void clearMessages() {
    errorMessage.value = null;
    infoMessage.value = null;
  }

  Future<void> _handleAuthEvent(AuthStateEvent event) async {
    switch (event.kind) {
      case AuthEventKind.passwordRecovery:
        session.value = event.session;
        isPasswordRecovery.value = true;
        if (Get.key.currentState != null) {
          Get.offAll(() => const ForgotPasswordScreen(recoveryMode: true));
        }
      case AuthEventKind.signedOut:
        session.value = null;
        profile.value = null;
        isPasswordRecovery.value = false;
        authState.value = AuthGateState.unauthenticated;
      case AuthEventKind.signedIn:
      case AuthEventKind.userUpdated:
        if (event.session != null) {
          session.value = event.session;
          await _loadProfileForSession(event.session!);
        }
    }
  }

  /// Restores any existing Supabase session on app startup.
  Future<AuthGateState> restoreSession() async {
    clearMessages();
    final existing = _backend.currentSession;
    if (existing == null) {
      session.value = null;
      profile.value = null;
      authState.value = AuthGateState.unauthenticated;
      return authState.value;
    }

    session.value = existing;
    await _loadProfileForSession(existing);
    return authState.value;
  }

  Future<void> _loadProfileForSession(AuthSessionInfo current) async {
    try {
      final loaded = await _backend.ensureProfile(
        userId: current.userId,
        email: current.email,
        fullName: current.fullName,
        avatarUrl: current.avatarUrl,
      );
      profile.value = loaded;
      _storage.write(activeCurrencyKey, loaded.currency);
      authState.value = (isLocalOnlyMode || loaded.onboardingCompleted)
          ? AuthGateState.authenticated
          : AuthGateState.needsOnboarding;
      await _syncLedgerControllers(current.userId);
    } catch (e) {
      // Fallback safely if network is temporarily unreachable while session exists.
      profile.value ??= UserProfile(
        id: current.userId,
        userId: current.userId,
        fullName: current.fullName ?? 'Due and Dough User',
        email: current.email,
        avatarUrl: current.avatarUrl,
        onboardingCompleted: false,
      );
      authState.value = (profile.value?.onboardingCompleted ?? false)
          ? AuthGateState.authenticated
          : AuthGateState.needsOnboarding;
      errorMessage.value = 'Could not refresh profile: $e';
    }
  }

  Widget destinationScreen() {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    // Bypass Login, Register, Google Sign-In, and Onboarding in local-only mode.
    if (isLocalOnlyMode) {
      return const HomeScreen();
    }
    if (isPasswordRecovery.value) {
      return const ForgotPasswordScreen(recoveryMode: true);
    }
    switch (authState.value) {
      case AuthGateState.unauthenticated:
        return const WelcomeScreen();
      case AuthGateState.needsOnboarding:
        return const OnboardingScreen();
      case AuthGateState.authenticated:
        return const HomeScreen();
    }
  }

  void navigateForCurrentAuthState() {
    Get.offAll(
      destinationScreen,
      transition: Transition.fadeIn,
      duration: const Duration(milliseconds: 300),
    );
  }

  Future<AuthActionResult> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) {
      const msg =
          'Cloud registration is temporarily disabled in local-only mode.';
      errorMessage.value = msg;
      return AuthActionResult.failure(msg);
    }
    if (!_backend.isAvailable) {
      final msg = configurationErrorMessage;
      errorMessage.value = msg;
      return AuthActionResult.failure(msg);
    }

    isLoading.value = true;
    try {
      final result = await _backend.signUpWithEmail(
        fullName: fullName,
        email: email,
        password: password,
      );
      if (!result.success) {
        errorMessage.value = result.errorMessage ?? 'Registration failed.';
        return result;
      }

      if (result.needsEmailVerification) {
        pendingVerificationEmail.value = email.trim();
        infoMessage.value =
            'Verification email sent to ${email.trim()}. Please verify your email before logging in.';
        return result;
      }

      if (result.session != null) {
        session.value = result.session;
        await _loadProfileForSession(result.session!);
      }
      return result;
    } finally {
      isLoading.value = false;
    }
  }

  Future<AuthActionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) {
      const msg = 'Cloud sign-in is temporarily disabled in local-only mode.';
      errorMessage.value = msg;
      return AuthActionResult.failure(msg);
    }
    if (!_backend.isAvailable) {
      final msg = configurationErrorMessage;
      errorMessage.value = msg;
      return AuthActionResult.failure(msg);
    }

    isLoading.value = true;
    try {
      final result = await _backend.signInWithEmail(
        email: email,
        password: password,
      );
      if (!result.success) {
        errorMessage.value = result.errorMessage ?? 'Sign in failed.';
        return result;
      }
      if (result.session != null) {
        pendingVerificationEmail.value = null;
        session.value = result.session;
        await _loadProfileForSession(result.session!);
      }
      return result;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> resendVerificationEmail(String email) async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) return false;
    if (!_backend.isAvailable) {
      errorMessage.value = configurationErrorMessage;
      return false;
    }
    isLoading.value = true;
    try {
      await _backend.resendVerificationEmail(email: email);
      infoMessage.value = 'Verification email resent to ${email.trim()}.';
      return true;
    } catch (e) {
      errorMessage.value = 'Failed to resend verification email: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<AuthActionResult> signInWithGoogle() async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) {
      const msg = 'Google Sign-In is temporarily disabled in local-only mode.';
      errorMessage.value = msg;
      return AuthActionResult.failure(msg);
    }
    if (!_backend.isAvailable) {
      final msg = configurationErrorMessage;
      errorMessage.value = msg;
      return AuthActionResult.failure(msg);
    }

    isLoading.value = true;
    try {
      final result = await _backend.signInWithGoogle();
      if (result.cancelled) {
        return result;
      }
      if (!result.success) {
        errorMessage.value = result.errorMessage ?? 'Google Sign-In failed.';
        return result;
      }
      if (result.session != null) {
        session.value = result.session;
        await _loadProfileForSession(result.session!);
      }
      return result;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> sendPasswordReset(String email) async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) return false;
    if (!_backend.isAvailable) {
      errorMessage.value = configurationErrorMessage;
      return false;
    }
    isLoading.value = true;
    try {
      await _backend.sendPasswordResetEmail(email: email);
      infoMessage.value =
          'Password reset link sent to ${email.trim()}. Check your inbox.';
      return true;
    } catch (e) {
      errorMessage.value = 'Could not send password reset email: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> changePassword(String newPassword) async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) return false;
    if (!_backend.isAvailable) {
      errorMessage.value = configurationErrorMessage;
      return false;
    }
    isLoading.value = true;
    try {
      await _backend.updatePassword(newPassword: newPassword);
      isPasswordRecovery.value = false;
      infoMessage.value = 'Password updated successfully.';
      if (session.value != null &&
          authState.value == AuthGateState.unauthenticated) {
        await _loadProfileForSession(session.value!);
      }
      return true;
    } catch (e) {
      errorMessage.value = 'Failed to update password: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> refreshProfile() async {
    final current = session.value;
    if (current == null || !_backend.isAvailable) return false;
    isLoading.value = true;
    try {
      await _loadProfileForSession(current);
      return true;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> updateProfile(UserProfile updated) async {
    clearMessages();
    final current = session.value;
    if (current == null) {
      errorMessage.value = 'You must be signed in to update your profile.';
      return false;
    }
    // Enforce user ownership client-side in addition to PostgreSQL RLS.
    if (updated.id != current.userId || updated.userId != current.userId) {
      errorMessage.value = 'Unauthorized profile update attempt.';
      return false;
    }

    isLoading.value = true;
    try {
      final saved = await _backend.updateProfile(updated);
      profile.value = saved;
      _storage.write(activeCurrencyKey, saved.currency);
      infoMessage.value = 'Profile updated.';
      return true;
    } catch (e) {
      errorMessage.value = 'Failed to save profile: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> uploadProfilePhoto({
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    clearMessages();
    final currentProfile = profile.value;
    if (currentProfile == null || session.value == null) {
      errorMessage.value = 'You must be signed in to upload a photo.';
      return false;
    }

    isLoading.value = true;
    try {
      final updated = await _backend.uploadProfilePhoto(
        currentProfile: currentProfile,
        bytes: bytes,
        fileExtension: fileExtension,
      );
      profile.value = updated;
      infoMessage.value = 'Profile photo updated.';
      return true;
    } catch (e) {
      errorMessage.value = 'Photo upload failed: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> completeOnboarding(OnboardingSetupData setup) async {
    clearMessages();
    final current = session.value;
    final currentProfile = profile.value;
    if (current == null || currentProfile == null) {
      errorMessage.value = 'Session expired. Please sign in again.';
      return false;
    }

    isLoading.value = true;
    try {
      await _backend.saveOnboardingSetup(userId: current.userId, setup: setup);
      final updatedProfile = await _backend.updateProfile(
        currentProfile.copyWith(
          currency: setup.currency,
          onboardingCompleted: true,
        ),
      );
      profile.value = updatedProfile;
      _storage.write(activeCurrencyKey, updatedProfile.currency);
      authState.value = AuthGateState.authenticated;
      await _syncLedgerControllers(updatedProfile.userId);
      return true;
    } catch (e) {
      errorMessage.value = 'Could not save onboarding setup: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> skipOnboarding({String currency = 'INR'}) async {
    clearMessages();
    final currentProfile = profile.value;
    if (currentProfile == null) return false;

    isLoading.value = true;
    try {
      final updatedProfile = await _backend.updateProfile(
        currentProfile.copyWith(currency: currency, onboardingCompleted: true),
      );
      profile.value = updatedProfile;
      _storage.write(activeCurrencyKey, updatedProfile.currency);
      authState.value = AuthGateState.authenticated;
      await _syncLedgerControllers(updatedProfile.userId);
      return true;
    } catch (e) {
      errorMessage.value = 'Could not complete onboarding: $e';
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> signOut() async {
    clearMessages();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) return;
    isLoading.value = true;
    try {
      await _backend.signOut();
    } finally {
      session.value = null;
      profile.value = null;
      isPasswordRecovery.value = false;
      authState.value = AuthGateState.unauthenticated;
      _clearLedgerControllersOnSignOut();
      isLoading.value = false;
    }
  }

  Future<bool> deleteAccount() async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (isLocalOnlyMode) return false;
    if (isLoading.value || isDeletingAccount.value) return false;
    clearMessages();
    final current = session.value;
    if (current == null) return false;

    isDeletingAccount.value = true;
    isLoading.value = true;
    try {
      await _backend.deleteOwnAccount();
      await _clearLocalUserDataAfterDeletion(current.userId);
      session.value = null;
      profile.value = null;
      pendingVerificationEmail.value = null;
      isPasswordRecovery.value = false;
      authState.value = AuthGateState.unauthenticated;
      infoMessage.value = 'Your account has been permanently deleted.';
      return true;
    } catch (e) {
      errorMessage.value = 'Account deletion failed: $e';
      return false;
    } finally {
      isDeletingAccount.value = false;
      isLoading.value = false;
    }
  }

  Future<void> _clearLocalUserDataAfterDeletion(String userId) async {
    _clearLedgerControllersOnSignOut();

    if (Get.isRegistered<TodoController>()) {
      Get.find<TodoController>().todos.clear();
    }
    if (Get.isRegistered<FinanceController>()) {
      final fc = Get.find<FinanceController>();
      fc.incomes.clear();
      fc.expenses.clear();
    }
    if (Get.isRegistered<BorrowedMoneyController>()) {
      Get.find<BorrowedMoneyController>().entries.clear();
    }
    if (Get.isRegistered<MoneyToReceiveController>()) {
      Get.find<MoneyToReceiveController>().entries.clear();
    }
    if (Get.isRegistered<MigrationController>()) {
      Get.find<MigrationController>().checkpoint.value = null;
    }

    await _storage.remove(activeCurrencyKey);
    await _storage.remove(WalletController.storageKeyFor(userId));
    await _storage.remove(BudgetController.storageKeyFor(userId));
    await _storage.remove(SavingsGoalController.goalsStorageKeyFor(userId));
    await _storage.remove(
      SavingsGoalController.contributionsStorageKeyFor(userId),
    );
    await _storage.remove(MigrationController.checkpointKeyForUser(userId));
    await _storage.remove('todos');
    await _storage.remove('finance_incomes');
    await _storage.remove('finance_expenses');
    await _storage.remove(BorrowedMoneyController.storageKey);
    await _storage.remove(MoneyToReceiveController.storageKey);
  }

  Future<void> _syncLedgerControllers(String userId) async {
    if (Get.isRegistered<WalletController>()) {
      await Get.find<WalletController>().syncForUser(userId);
    }
    if (Get.isRegistered<BudgetController>()) {
      await Get.find<BudgetController>().syncForUser(userId);
    }
    if (Get.isRegistered<SavingsGoalController>()) {
      await Get.find<SavingsGoalController>().syncForUser(userId);
    }
    if (Get.isRegistered<FinanceController>()) {
      await Get.find<FinanceController>().syncTransactionsForUser(userId);
    }
  }

  void _clearLedgerControllersOnSignOut() {
    if (Get.isRegistered<WalletController>()) {
      Get.find<WalletController>().handleSignOut();
    }
    if (Get.isRegistered<BudgetController>()) {
      Get.find<BudgetController>().handleSignOut();
    }
    if (Get.isRegistered<SavingsGoalController>()) {
      Get.find<SavingsGoalController>().handleSignOut();
    }
  }
}
