import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:todo_app/config/supabase_config.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/migration_models.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/services/supabase_service.dart';

enum AuthEventKind { signedIn, signedOut, passwordRecovery, userUpdated }

class AuthSessionInfo {
  final String userId;
  final String email;
  final String? fullName;
  final String? avatarUrl;
  final bool emailConfirmed;

  const AuthSessionInfo({
    required this.userId,
    required this.email,
    this.fullName,
    this.avatarUrl,
    this.emailConfirmed = true,
  });
}

class AuthStateEvent {
  final AuthEventKind kind;
  final AuthSessionInfo? session;

  const AuthStateEvent({required this.kind, this.session});
}

class AuthActionResult {
  final bool success;
  final bool cancelled;
  final bool needsEmailVerification;
  final AuthSessionInfo? session;
  final String? errorMessage;

  const AuthActionResult({
    required this.success,
    this.cancelled = false,
    this.needsEmailVerification = false,
    this.session,
    this.errorMessage,
  });

  factory AuthActionResult.ok({
    AuthSessionInfo? session,
    bool needsEmailVerification = false,
  }) => AuthActionResult(
    success: true,
    session: session,
    needsEmailVerification: needsEmailVerification,
  );

  factory AuthActionResult.cancelled() =>
      const AuthActionResult(success: false, cancelled: true);

  factory AuthActionResult.failure(String message) =>
      AuthActionResult(success: false, errorMessage: message);
}

/// Abstract backend for authentication, profile management, and data migration.
/// Allows seamless Supabase integration in production and isolated fakes in tests.
abstract class AuthBackend {
  bool get isAvailable;
  AuthSessionInfo? get currentSession;
  Stream<AuthStateEvent> get authStateChanges;

  Future<AuthActionResult> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  });

  Future<AuthActionResult> signInWithEmail({
    required String email,
    required String password,
  });

  Future<void> resendVerificationEmail({required String email});

  Future<AuthActionResult> signInWithGoogle();

  Future<void> sendPasswordResetEmail({required String email});

  Future<void> updatePassword({required String newPassword});

  Future<UserProfile?> fetchProfile(String userId);

  Future<UserProfile> ensureProfile({
    required String userId,
    required String email,
    String? fullName,
    String? avatarUrl,
  });

  Future<UserProfile> updateProfile(UserProfile profile);

  Future<UserProfile> uploadProfilePhoto({
    required UserProfile currentProfile,
    required Uint8List bytes,
    required String fileExtension,
  });

  Future<void> saveOnboardingSetup({
    required String userId,
    required OnboardingSetupData setup,
  });

  Future<List<WalletAccount>> fetchWallets(String userId);

  Future<WalletAccount> upsertWallet({
    required String userId,
    required WalletAccount wallet,
  });

  Future<void> deleteWallet({required String userId, required String walletId});

  Future<List<MonthlyBudget>> fetchBudgets(String userId);

  Future<MonthlyBudget> upsertBudget({
    required String userId,
    required MonthlyBudget budget,
  });

  Future<List<SavingsGoal>> fetchSavingsGoals(String userId);

  Future<SavingsGoal> upsertSavingsGoal({
    required String userId,
    required SavingsGoal goal,
  });

  Future<void> deleteSavingsGoal({
    required String userId,
    required String goalId,
  });

  Future<List<Map<String, dynamic>>> fetchTransactions(String userId);

  Future<void> upsertTransaction({
    required String userId,
    required Map<String, dynamic> row,
  });

  Future<void> deleteTransactionByClientId({
    required String userId,
    required String clientId,
  });

  Future<void> signOut();

  Future<void> deleteOwnAccount();

  Future<bool> hasVerifiedMigration({
    required String userId,
    required String deviceMigrationKey,
  });

  Future<LocalDataSummary> uploadAndVerifyLocalData({
    required String userId,
    required String deviceMigrationKey,
    required List<Todo> todos,
    required List<IncomeEntry> incomes,
    required List<ExpenseEntry> expenses,
    required List<BorrowedMoneyEntry> borrowed,
    required List<MoneyToReceiveEntry> moneyToReceive,
    void Function(String stepLabel)? onProgress,
  });
}

/// Supabase implementation of [AuthBackend].
///
/// TEMPORARILY DISABLED – LOCAL ONLY MODE
/// This backend is temporarily bypassed at runtime in favor of
/// `LocalAuthBackend` (`lib/services/local_auth_backend.dart`) so the app works
/// offline without Supabase Auth or Google Sign-In. Keep this class intact for
/// future cloud sync re-enabling.
class SupabaseAuthBackend implements AuthBackend {
  final SupabaseService _supabaseService;
  bool _googleInitialized = false;

  SupabaseAuthBackend({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService.instance;

  @override
  bool get isAvailable => _supabaseService.isInitialized;

  SupabaseClient get _client => _supabaseService.client;

  AuthSessionInfo _mapUser(User user) {
    final meta = user.userMetadata ?? const <String, dynamic>{};
    return AuthSessionInfo(
      userId: user.id,
      email: user.email ?? '',
      fullName: (meta['full_name'] ?? meta['name'])?.toString(),
      avatarUrl: meta['avatar_url']?.toString(),
      emailConfirmed: user.emailConfirmedAt != null,
    );
  }

  @override
  AuthSessionInfo? get currentSession {
    if (!isAvailable) return null;
    final session = _client.auth.currentSession;
    final user = session?.user ?? _client.auth.currentUser;
    if (session == null || user == null) return null;
    return _mapUser(user);
  }

  @override
  Stream<AuthStateEvent> get authStateChanges {
    if (!isAvailable) return const Stream<AuthStateEvent>.empty();
    return _client.auth.onAuthStateChange.map((data) {
      final user = data.session?.user ?? _client.auth.currentUser;
      final sessionInfo = user != null ? _mapUser(user) : null;
      switch (data.event) {
        case AuthChangeEvent.passwordRecovery:
          return AuthStateEvent(
            kind: AuthEventKind.passwordRecovery,
            session: sessionInfo,
          );
        case AuthChangeEvent.signedOut:
          return const AuthStateEvent(kind: AuthEventKind.signedOut);
        case AuthChangeEvent.userUpdated:
          return AuthStateEvent(
            kind: AuthEventKind.userUpdated,
            session: sessionInfo,
          );
        case AuthChangeEvent.initialSession:
        case AuthChangeEvent.signedIn:
        case AuthChangeEvent.tokenRefreshed:
        case AuthChangeEvent.mfaChallengeVerified:
        default:
          if (sessionInfo == null) {
            return const AuthStateEvent(kind: AuthEventKind.signedOut);
          }
          return AuthStateEvent(
            kind: AuthEventKind.signedIn,
            session: sessionInfo,
          );
      }
    });
  }

  @override
  Future<AuthActionResult> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final res = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: SupabaseConfig.authRedirectUrl,
        data: {'full_name': fullName.trim()},
      );
      final user = res.user;
      if (user == null) {
        return AuthActionResult.failure(
          'Unable to create account. Please try again.',
        );
      }
      final needsVerification = res.session == null;
      if (!needsVerification) {
        await ensureProfile(
          userId: user.id,
          email: user.email ?? email.trim(),
          fullName: fullName.trim(),
        );
      }
      return AuthActionResult.ok(
        session: res.session != null ? _mapUser(user) : null,
        needsEmailVerification: needsVerification,
      );
    } catch (e) {
      return AuthActionResult.failure(_friendlyError(e));
    }
  }

  @override
  Future<AuthActionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final res = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = res.user;
      if (user == null || res.session == null) {
        return AuthActionResult.failure('Invalid login response from server.');
      }
      await ensureProfile(
        userId: user.id,
        email: user.email ?? email.trim(),
        fullName: user.userMetadata?['full_name']?.toString(),
      );
      return AuthActionResult.ok(session: _mapUser(user));
    } catch (e) {
      return AuthActionResult.failure(_friendlyError(e));
    }
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {
    await _client.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: SupabaseConfig.authRedirectUrl,
    );
  }

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    final webClientId = SupabaseConfig.googleWebClientId.trim();
    if (webClientId.isEmpty) {
      throw StateError(
        'Google Sign-In is not configured. Provide GOOGLE_WEB_CLIENT_ID via --dart-define.',
      );
    }
    final platformClientId = defaultTargetPlatform == TargetPlatform.iOS
        ? SupabaseConfig.googleIosClientId.trim()
        : SupabaseConfig.googleAndroidClientId.trim();

    await GoogleSignIn.instance.initialize(
      clientId: platformClientId.isNotEmpty ? platformClientId : null,
      serverClientId: webClientId,
    );
    _googleInitialized = true;
  }

  @override
  Future<AuthActionResult> signInWithGoogle() async {
    try {
      await _ensureGoogleInitialized();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        return AuthActionResult.failure(
          'Native Google Sign-In is not supported on this platform.',
        );
      }

      final googleUser = await GoogleSignIn.instance.authenticate(
        scopeHint: const ['email', 'profile'],
      );
      final idToken = googleUser.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        return AuthActionResult.failure(
          'Google Sign-In did not return an ID token. Verify GOOGLE_WEB_CLIENT_ID.',
        );
      }

      final clientAuthz = await googleUser.authorizationClient
          .authorizationForScopes(const ['email', 'profile']);

      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: clientAuthz?.accessToken,
      );

      final user = response.user;
      if (user == null || response.session == null) {
        return AuthActionResult.failure(
          'Could not establish a Supabase session with Google.',
        );
      }

      await ensureProfile(
        userId: user.id,
        email: user.email ?? googleUser.email,
        fullName:
            googleUser.displayName ??
            user.userMetadata?['full_name']?.toString(),
        avatarUrl:
            googleUser.photoUrl ?? user.userMetadata?['avatar_url']?.toString(),
      );

      return AuthActionResult.ok(session: _mapUser(user));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return AuthActionResult.cancelled();
      }
      if (e.code == GoogleSignInExceptionCode.clientConfigurationError ||
          e.code == GoogleSignInExceptionCode.providerConfigurationError) {
        return AuthActionResult.failure(
          'Google OAuth is not configured for this build (${e.description ?? e.code.name}).',
        );
      }
      return AuthActionResult.failure(
        e.description ?? 'Google Sign-In failed (${e.code.name}).',
      );
    } catch (e) {
      return AuthActionResult.failure(_friendlyError(e));
    }
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: SupabaseConfig.authRedirectUrl,
    );
  }

  @override
  Future<void> updatePassword({required String newPassword}) async {
    await _client.auth.updateUser(UserAttributes(password: newPassword));
  }

  @override
  Future<UserProfile?> fetchProfile(String userId) async {
    final data = await _client
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();
    if (data == null) return null;

    var profile = UserProfile.fromJson(Map<String, dynamic>.from(data));
    if (profile.avatarPath != null && profile.avatarPath!.isNotEmpty) {
      try {
        final signedUrl = await _client.storage
            .from(SupabaseConfig.profilePhotosBucket)
            .createSignedUrl(profile.avatarPath!, 60 * 60 * 24 * 7);
        profile = profile.copyWith(avatarUrl: signedUrl);
      } catch (_) {
        // Keep stored avatarUrl if signed URL generation fails temporarily.
      }
    }
    return profile;
  }

  @override
  Future<UserProfile> ensureProfile({
    required String userId,
    required String email,
    String? fullName,
    String? avatarUrl,
  }) async {
    final existing = await fetchProfile(userId);
    if (existing != null) {
      // Never overwrite an existing user's customized profile or onboarding state.
      return existing;
    }

    final resolvedName = (fullName?.trim().isNotEmpty ?? false)
        ? fullName!.trim()
        : (email.contains('@') ? email.split('@').first : 'Due and Dough User');

    final payload = {
      'id': userId,
      'user_id': userId,
      'full_name': resolvedName,
      'email': email.trim(),
      'avatar_url': avatarUrl,
      'currency': 'INR',
      'language': 'English',
      'country': 'India',
      'onboarding_completed': false,
    };

    final inserted = await _client
        .from('profiles')
        .upsert(payload, onConflict: 'id', ignoreDuplicates: true)
        .select()
        .maybeSingle();

    if (inserted != null) {
      return UserProfile.fromJson(Map<String, dynamic>.from(inserted));
    }
    return (await fetchProfile(userId)) ??
        UserProfile(
          id: userId,
          userId: userId,
          fullName: resolvedName,
          email: email.trim(),
          avatarUrl: avatarUrl,
        );
  }

  @override
  Future<UserProfile> updateProfile(UserProfile profile) async {
    final updated = await _client
        .from('profiles')
        .update(profile.toUpdateJson())
        .eq('id', profile.id)
        .eq('user_id', profile.userId)
        .select()
        .single();
    return UserProfile.fromJson(Map<String, dynamic>.from(updated));
  }

  @override
  Future<UserProfile> uploadProfilePhoto({
    required UserProfile currentProfile,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final cleanExt = fileExtension.toLowerCase().replaceAll('.', '');
    final ext = (cleanExt == 'png' || cleanExt == 'webp') ? cleanExt : 'jpg';
    final contentType = ext == 'png'
        ? 'image/png'
        : (ext == 'webp' ? 'image/webp' : 'image/jpeg');

    final objectPath =
        '${currentProfile.userId}/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final bucket = _client.storage.from(SupabaseConfig.profilePhotosBucket);

    await bucket.uploadBinary(
      objectPath,
      bytes,
      fileOptions: FileOptions(contentType: contentType, upsert: true),
    );

    if (currentProfile.avatarPath != null &&
        currentProfile.avatarPath!.isNotEmpty &&
        currentProfile.avatarPath != objectPath) {
      try {
        await bucket.remove([currentProfile.avatarPath!]);
      } catch (_) {}
    }

    final signedUrl = await bucket.createSignedUrl(
      objectPath,
      60 * 60 * 24 * 7,
    );

    return updateProfile(
      currentProfile.copyWith(avatarPath: objectPath, avatarUrl: signedUrl),
    );
  }

  static bool _isUuid(String? value) =>
      value != null &&
      RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value);

  @override
  Future<void> saveOnboardingSetup({
    required String userId,
    required OnboardingSetupData setup,
  }) async {
    if (setup.wallets.isNotEmpty) {
      final existingWallets = await fetchWallets(userId);
      final existingKeys = existingWallets.map((w) => w.dedupeKey).toSet();
      final hasPrimary = existingWallets.any((w) => w.isPrimary);

      final walletRows = <Map<String, dynamic>>[];
      for (final w in setup.wallets) {
        final normalizedKey =
            '${w.name.trim().toLowerCase()}::${w.type.dbValue}';
        if (existingKeys.contains(normalizedKey)) {
          continue;
        }
        existingKeys.add(normalizedKey);
        final shouldBePrimary = !hasPrimary && walletRows.isEmpty;
        walletRows.add({
          'user_id': userId,
          'name': w.name.trim(),
          'wallet_type': w.type.dbValue,
          'opening_balance': w.openingBalance,
          'current_balance': w.openingBalance,
          'currency': setup.currency,
          'is_primary': shouldBePrimary,
        });
      }
      if (walletRows.isNotEmpty) {
        await _client.from('wallets').insert(walletRows);
      }
    }

    if ((setup.monthlyIncomeTarget ?? 0) > 0 ||
        (setup.monthlyBudgetLimit ?? 0) > 0) {
      final now = DateTime.now();
      final monthKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
      await _client.from('budgets').upsert({
        'user_id': userId,
        'month_key': monthKey,
        'category': 'Overall',
        'monthly_income_target': setup.monthlyIncomeTarget ?? 0.0,
        'monthly_budget_limit': setup.monthlyBudgetLimit ?? 0.0,
        'currency': setup.currency,
      }, onConflict: 'user_id,month_key,category');
    }

    if ((setup.savingsGoalTarget ?? 0) > 0 &&
        (setup.savingsGoalTitle?.trim().isNotEmpty ?? false)) {
      final cleanTitle = setup.savingsGoalTitle!.trim();
      final existingGoals = await fetchSavingsGoals(userId);
      final alreadyExists = existingGoals.any(
        (g) => g.dedupeKey == cleanTitle.toLowerCase(),
      );
      if (!alreadyExists) {
        await _client.from('savings_goals').insert({
          'user_id': userId,
          'title': cleanTitle,
          'target_amount': setup.savingsGoalTarget!,
          'current_amount': 0.0,
          'currency': setup.currency,
        });
      }
    }
  }

  @override
  Future<List<WalletAccount>> fetchWallets(String userId) async {
    final rows = await _client
        .from('wallets')
        .select()
        .eq('user_id', userId)
        .order('is_primary', ascending: false)
        .order('created_at', ascending: true);
    return (rows as List)
        .map((r) => WalletAccount.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<WalletAccount> upsertWallet({
    required String userId,
    required WalletAccount wallet,
  }) async {
    final payload = wallet.toSupabaseUpsertJson(userId);
    final saved = _isUuid(wallet.id)
        ? await _client
              .from('wallets')
              .update(payload)
              .eq('id', wallet.id)
              .eq('user_id', userId)
              .select()
              .single()
        : await _client.from('wallets').insert(payload).select().single();
    return WalletAccount.fromJson(Map<String, dynamic>.from(saved));
  }

  @override
  Future<void> deleteWallet({
    required String userId,
    required String walletId,
  }) async {
    if (!_isUuid(walletId)) return;
    await _client
        .from('wallets')
        .delete()
        .eq('id', walletId)
        .eq('user_id', userId);
  }

  @override
  Future<List<MonthlyBudget>> fetchBudgets(String userId) async {
    final rows = await _client
        .from('budgets')
        .select()
        .eq('user_id', userId)
        .order('month_key', ascending: false);
    return (rows as List)
        .map((r) => MonthlyBudget.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<MonthlyBudget> upsertBudget({
    required String userId,
    required MonthlyBudget budget,
  }) async {
    final saved = await _client
        .from('budgets')
        .upsert(
          budget.toSupabaseUpsertJson(userId),
          onConflict: 'user_id,month_key,category',
        )
        .select()
        .single();
    return MonthlyBudget.fromJson(Map<String, dynamic>.from(saved));
  }

  @override
  Future<List<SavingsGoal>> fetchSavingsGoals(String userId) async {
    final rows = await _client
        .from('savings_goals')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: true);
    return (rows as List)
        .map((r) => SavingsGoal.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<SavingsGoal> upsertSavingsGoal({
    required String userId,
    required SavingsGoal goal,
  }) async {
    final payload = goal.toSupabaseUpsertJson(userId);
    final saved = _isUuid(goal.id)
        ? await _client
              .from('savings_goals')
              .update(payload)
              .eq('id', goal.id)
              .eq('user_id', userId)
              .select()
              .single()
        : await _client.from('savings_goals').insert(payload).select().single();
    return SavingsGoal.fromJson(Map<String, dynamic>.from(saved));
  }

  @override
  Future<void> deleteSavingsGoal({
    required String userId,
    required String goalId,
  }) async {
    if (!_isUuid(goalId)) return;
    await _client
        .from('savings_goals')
        .delete()
        .eq('id', goalId)
        .eq('user_id', userId);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTransactions(String userId) async {
    final rows = await _client
        .from('transactions')
        .select()
        .eq('user_id', userId)
        .order('occurred_on', ascending: false);
    return (rows as List).map((r) => Map<String, dynamic>.from(r)).toList();
  }

  @override
  Future<void> upsertTransaction({
    required String userId,
    required Map<String, dynamic> row,
  }) async {
    final payload = <String, dynamic>{...row, 'user_id': userId};
    if (!_isUuid(payload['wallet_id']?.toString())) {
      payload['wallet_id'] = null;
    }
    await _client
        .from('transactions')
        .upsert(payload, onConflict: 'user_id,client_id');
  }

  @override
  Future<void> deleteTransactionByClientId({
    required String userId,
    required String clientId,
  }) async {
    await _client
        .from('transactions')
        .delete()
        .eq('user_id', userId)
        .eq('client_id', clientId);
  }

  @override
  Future<void> signOut() async {
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    if (isAvailable) {
      await _client.auth.signOut();
    }
  }

  @override
  Future<void> deleteOwnAccount() async {
    if (!isAvailable) {
      throw StateError('Supabase is not configured.');
    }
    final activeSession = _client.auth.currentSession;
    final currentUser = activeSession?.user ?? _client.auth.currentUser;
    if (activeSession == null || currentUser == null) {
      throw StateError('You must be signed in to delete your account.');
    }

    try {
      final response = await _client.functions.invoke(
        'delete-account',
        method: HttpMethod.post,
      );

      if (response.status < 200 || response.status >= 300) {
        final msg = _extractFunctionErrorMessage(
          response.data,
          fallback: 'Account deletion failed (HTTP ${response.status}).',
        );
        throw StateError(msg);
      }

      if (response.data is Map) {
        final data = Map<String, dynamic>.from(response.data as Map);
        if (data['error'] != null) {
          throw StateError(data['error'].toString());
        }
        if (data['success'] != true) {
          throw StateError(
            'Account deletion did not confirm completion. Please try again.',
          );
        }
      }
    } on FunctionException catch (e) {
      final msg = _extractFunctionErrorMessage(
        e.details,
        fallback: e.reasonPhrase ?? 'Account deletion failed (${e.status}).',
      );
      throw StateError(msg);
    }

    // Clear local session & Google Sign-In state only after server deletion succeeds.
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
  }

  String _extractFunctionErrorMessage(
    dynamic payload, {
    required String fallback,
  }) {
    if (payload is Map && payload['error'] != null) {
      final msg = payload['error'].toString().trim();
      if (msg.isNotEmpty) return msg;
    }
    if (payload is String && payload.trim().isNotEmpty) {
      return payload.trim();
    }
    return fallback;
  }

  @override
  Future<bool> hasVerifiedMigration({
    required String userId,
    required String deviceMigrationKey,
  }) async {
    final row = await _client
        .from('migration_logs')
        .select('status')
        .eq('user_id', userId)
        .eq('device_migration_key', deviceMigrationKey)
        .maybeSingle();
    return row != null && row['status'] == 'verified';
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
    final summary = LocalDataSummary(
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

    await _client.from('migration_logs').upsert({
      'user_id': userId,
      'device_migration_key': deviceMigrationKey,
      'migrated_counts': summary.toJson(),
      'status': 'in_progress',
    }, onConflict: 'user_id,device_migration_key');

    // 1. Tasks
    onProgress?.call('Uploading tasks (${todos.length})...');
    if (todos.isNotEmpty) {
      final taskRows = todos.asMap().entries.map((entry) {
        final t = entry.value;
        final cid = t.id.isNotEmpty ? t.id : 'legacy_task_${entry.key}';
        return {
          'user_id': userId,
          'client_id': cid,
          'title': t.text.trim().isEmpty ? 'Untitled Task' : t.text.trim(),
          'notes': t.notes,
          'done': t.done,
          'due_date': t.dueDate?.toIso8601String(),
          'priority': t.priority.name,
          'category': t.category,
        };
      }).toList();
      await _client
          .from('tasks')
          .upsert(taskRows, onConflict: 'user_id,client_id');
    }

    // 2. Income & Expenses
    onProgress?.call(
      'Uploading transactions (${incomes.length + expenses.length})...',
    );
    final txRows = <Map<String, dynamic>>[
      ...incomes.map(
        (i) => {
          'user_id': userId,
          'wallet_id': _isUuid(i.walletId) ? i.walletId : null,
          'client_id': 'inc_${i.id}',
          'tx_type': 'income',
          'title': i.title.trim().isEmpty ? 'Income' : i.title.trim(),
          'category': 'Income',
          'amount': i.amount <= 0 ? 0.01 : i.amount,
          'occurred_on': i.date.toIso8601String(),
          'month_key': monthKeyFor(i.date),
        },
      ),
      ...expenses.map(
        (e) => {
          'user_id': userId,
          'wallet_id': _isUuid(e.walletId) ? e.walletId : null,
          'client_id': 'exp_${e.id}',
          'tx_type': 'expense',
          'title': e.title.trim().isEmpty ? 'Expense' : e.title.trim(),
          'category': e.category,
          'amount': e.amount <= 0 ? 0.01 : e.amount,
          'occurred_on': e.date.toIso8601String(),
          'month_key': monthKeyFor(e.date),
        },
      ),
    ];
    if (txRows.isNotEmpty) {
      await _client
          .from('transactions')
          .upsert(txRows, onConflict: 'user_id,client_id');
    }

    // 3. Borrowed Money & Repayments
    onProgress?.call('Uploading borrowed money (${borrowed.length})...');
    if (borrowed.isNotEmpty) {
      final borrowedRows = borrowed
          .map(
            (b) => {
              'user_id': userId,
              'client_id': b.id,
              'person_name': b.personName,
              'amount': b.amount,
              'borrowed_date': b.borrowedDate.toIso8601String(),
              'due_date': b.dueDate?.toIso8601String(),
              'description': b.description,
              'month_key': b.monthKey,
            },
          )
          .toList();
      final insertedBorrowed = await _client
          .from('borrowed_money')
          .upsert(borrowedRows, onConflict: 'user_id,client_id')
          .select('id, client_id');

      final borrowedIdByClient = <String, String>{};
      for (final row in insertedBorrowed) {
        borrowedIdByClient[row['client_id'].toString()] = row['id'].toString();
      }

      final repaymentRows = <Map<String, dynamic>>[];
      for (final b in borrowed) {
        final parentId = borrowedIdByClient[b.id];
        if (parentId == null) continue;
        for (final r in b.repayments) {
          repaymentRows.add({
            'user_id': userId,
            'borrowed_id': parentId,
            'client_id': r.id,
            'amount': r.amount,
            'repaid_on': r.date.toIso8601String(),
            'note': r.note,
          });
        }
      }
      if (repaymentRows.isNotEmpty) {
        await _client
            .from('borrowed_repayments')
            .upsert(repaymentRows, onConflict: 'user_id,client_id');
      }
    }

    // 4. Money to Receive & Repayments
    onProgress?.call(
      'Uploading money to receive (${moneyToReceive.length})...',
    );
    if (moneyToReceive.isNotEmpty) {
      final mtrRows = moneyToReceive
          .map(
            (m) => {
              'user_id': userId,
              'client_id': m.id,
              'person_name': m.personName,
              'amount': m.amount,
              'given_date': m.givenDate.toIso8601String(),
              'expected_return_date': m.expectedReturnDate?.toIso8601String(),
              'notes': m.notes,
              'month_key': m.monthKey,
            },
          )
          .toList();
      final insertedMtr = await _client
          .from('money_to_receive')
          .upsert(mtrRows, onConflict: 'user_id,client_id')
          .select('id, client_id');

      final mtrIdByClient = <String, String>{};
      for (final row in insertedMtr) {
        mtrIdByClient[row['client_id'].toString()] = row['id'].toString();
      }

      final mtrRepaymentRows = <Map<String, dynamic>>[];
      for (final m in moneyToReceive) {
        final parentId = mtrIdByClient[m.id];
        if (parentId == null) continue;
        for (final r in m.repayments) {
          mtrRepaymentRows.add({
            'user_id': userId,
            'receivable_id': parentId,
            'client_id': r.id,
            'amount': r.amount,
            'received_on': r.date.toIso8601String(),
            'note': r.note,
          });
        }
      }
      if (mtrRepaymentRows.isNotEmpty) {
        await _client
            .from('money_to_receive_repayments')
            .upsert(mtrRepaymentRows, onConflict: 'user_id,client_id');
      }
    }

    // 5. Verify uploaded records exist before marking complete
    onProgress?.call('Verifying uploaded records...');
    if (todos.isNotEmpty) {
      final taskClientIds = todos
          .asMap()
          .entries
          .map(
            (e) => e.value.id.isNotEmpty ? e.value.id : 'legacy_task_${e.key}',
          )
          .toList();
      final verifiedTasks = await _client
          .from('tasks')
          .select('client_id')
          .eq('user_id', userId)
          .inFilter('client_id', taskClientIds);
      if (verifiedTasks.length < taskClientIds.length) {
        throw StateError('Task upload verification count mismatch.');
      }
    }

    await _client.from('migration_logs').upsert({
      'user_id': userId,
      'device_migration_key': deviceMigrationKey,
      'migrated_counts': summary.toJson(),
      'status': 'verified',
      'verified_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id,device_migration_key');

    return summary;
  }

  String _friendlyError(Object error) {
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('invalid login credentials')) {
        return 'Incorrect email or password.';
      }
      if (msg.contains('email not confirmed')) {
        return 'Please verify your email address before signing in.';
      }
      if (msg.contains('user already registered')) {
        return 'An account with this email already exists.';
      }
      return error.message;
    }
    if (error is SocketException) {
      return 'Network error. Please check your internet connection and try again.';
    }
    if (error is PostgrestException) {
      return error.message;
    }
    return error.toString();
  }
}
