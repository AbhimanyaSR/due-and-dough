import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/local_database.dart';

class SavingsGoalController extends GetxController {
  static String goalsStorageKeyFor(String? userId) =>
      (userId != null && userId.isNotEmpty)
      ? 'savings_goals_$userId'
      : 'savings_goals_guest';

  static String contributionsStorageKeyFor(String? userId) =>
      (userId != null && userId.isNotEmpty)
      ? 'savings_contributions_$userId'
      : 'savings_contributions_guest';

  final AuthBackend _backend;
  final GetStorage _storage;
  final LocalDatabase _db;

  final goals = <SavingsGoal>[].obs;
  final contributions = <SavingsContribution>[].obs;
  final isLoading = false.obs;
  final errorMessage = RxnString();

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;

  String? _activeUserId;
  int _idSequence = 0;

  // TEMPORARILY DISABLED – LOCAL ONLY MODE
  // Defaults to LocalAuthBackend + SQLite. Inject SupabaseAuthBackend() to re-enable cloud sync.
  SavingsGoalController({
    AuthBackend? backend,
    GetStorage? storage,
    LocalDatabase? db,
  }) : _db = db ?? LocalDatabase.instance,
       _backend = backend ?? LocalAuthBackend(db: db ?? LocalDatabase.instance),
       _storage = storage ?? GetStorage();

  Future<void> get ready => _readyCompleter.future;

  bool get _isLocalOnly => _backend is LocalAuthBackend;

  String _nextLocalId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

  String? get _currentAuthUserId {
    if (!Get.isRegistered<AuthController>()) return null;
    return Get.find<AuthController>().session.value?.userId;
  }

  String get _defaultCurrency {
    if (Get.isRegistered<AuthController>()) {
      return Get.find<AuthController>().currentCurrency;
    }
    return 'INR';
  }

  bool get _canSyncCloud =>
      !_isLocalOnly &&
      _activeUserId != null &&
      _activeUserId!.isNotEmpty &&
      _backend.isAvailable &&
      _currentAuthUserId == _activeUserId;

  double get totalSaved =>
      roundCurrency(goals.fold<double>(0.0, (sum, g) => sum + g.currentAmount));

  double get totalTarget =>
      roundCurrency(goals.fold<double>(0.0, (sum, g) => sum + g.targetAmount));

  int get completedCount => goals.where((g) => g.isCompleted).length;

  SavingsGoal? findById(String id) {
    for (final g in goals) {
      if (g.id == id) return g;
    }
    return null;
  }

  List<SavingsContribution> contributionsForGoal(String goalId) {
    return contributions.where((c) => c.goalId == goalId).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  void onInit() {
    super.onInit();
    _activeUserId = _currentAuthUserId;
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (!_isLocalOnly) {
      _loadFromStorage(_activeUserId);
      if (_canSyncCloud) {
        unawaited(syncForUser(_activeUserId!));
      }
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    } else {
      _loadFromStorage(_activeUserId);
      if (_db.isOpen) {
        unawaited(loadFromDatabase());
      } else if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  Future<void> loadFromDatabase() async {
    try {
      await _db.migrateFromGetStorageIfNeeded(_storage);
      final loadedGoals = await _db.fetchSavingsGoals();
      final loadedContribs = await _db.fetchSavingsContributions();
      if (!_mutatedBeforeLoad) {
        goals.assignAll(loadedGoals);
        contributions.assignAll(loadedContribs);
      } else {
        for (final g in goals) {
          await _db.upsertSavingsGoal(g);
        }
        for (final c in contributions) {
          await _db.insertSavingsContribution(c);
        }
      }
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  void _loadFromStorage(String? userId) {
    final rawGoals =
        _storage.read<List>(goalsStorageKeyFor(userId)) ?? const [];
    final loadedGoals = rawGoals
        .whereType<Map>()
        .map((e) => SavingsGoal.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    loadedGoals.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    goals.assignAll(loadedGoals);

    final rawContribs =
        _storage.read<List>(contributionsStorageKeyFor(userId)) ?? const [];
    final loadedContribs = rawContribs
        .whereType<Map>()
        .map((e) => SavingsContribution.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    loadedContribs.sort((a, b) => b.date.compareTo(a.date));
    contributions.assignAll(loadedContribs);
  }

  void _persistToStorage() {
    if (_isLocalOnly && _db.isOpen) return;
    _storage.write(
      goalsStorageKeyFor(_activeUserId),
      goals.map((g) => g.toJson()).toList(),
    );
    _storage.write(
      contributionsStorageKeyFor(_activeUserId),
      contributions.map((c) => c.toJson()).toList(),
    );
  }

  Future<void> syncForUser(String userId) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      _activeUserId = userId;
      if (_db.isOpen) {
        await loadFromDatabase();
      }
      return;
    }
    if (userId.trim().isEmpty) return;
    _activeUserId = userId;
    errorMessage.value = null;
    _loadFromStorage(userId);

    if (!_backend.isAvailable || _currentAuthUserId != userId) {
      return;
    }

    isLoading.value = true;
    try {
      final localBeforeSync = List<SavingsGoal>.from(goals);
      final remoteGoals = await _backend.fetchSavingsGoals(userId);

      final mergedById = <String, SavingsGoal>{
        for (final r in remoteGoals) r.id: r,
      };
      final remoteTitles = remoteGoals.map((g) => g.dedupeKey).toSet();

      for (final local in localBeforeSync) {
        if (!local.pendingSync) continue;
        final existsInRemote = mergedById.containsKey(local.id);
        final duplicateTitle =
            !existsInRemote && remoteTitles.contains(local.dedupeKey);
        if (duplicateTitle) continue;
        try {
          final saved = await _backend.upsertSavingsGoal(
            userId: userId,
            goal: local,
          );
          mergedById[saved.id] = saved.copyWith(pendingSync: false);
          remoteTitles.add(saved.dedupeKey);
        } catch (_) {
          mergedById[local.id] = local;
        }
      }

      final result = mergedById.values.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      goals.assignAll(result);
      _persistToStorage();
    } catch (e) {
      errorMessage.value = 'Could not sync savings goals: $e';
    } finally {
      isLoading.value = false;
    }
  }

  void handleSignOut() {
    _activeUserId = null;
    errorMessage.value = null;
    _loadFromStorage(null);
  }

  Future<String?> addGoal({
    required String title,
    required double targetAmount,
    double initialAmount = 0.0,
    DateTime? targetDate,
    String? currency,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Goal name is required.';
    final cleanTarget = roundCurrency(targetAmount);
    if (cleanTarget <= 0) return 'Target amount must be greater than zero.';
    final cleanInitial = roundCurrency(initialAmount);
    if (cleanInitial < 0) return 'Initial saved amount cannot be negative.';

    if (goals.any((g) => g.dedupeKey == cleanTitle.toLowerCase())) {
      return 'A savings goal named "$cleanTitle" already exists.';
    }

    final newGoal = SavingsGoal(
      id: _nextLocalId('sg'),
      userId: _activeUserId,
      title: cleanTitle,
      targetAmount: cleanTarget,
      currentAmount: cleanInitial,
      targetDate: targetDate,
      currency: currency ?? _defaultCurrency,
      pendingSync: _activeUserId != null,
    );

    goals.add(newGoal);
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        await _db.upsertSavingsGoal(newGoal);
      }
      return null;
    }

    if (_canSyncCloud) {
      try {
        final saved = await _backend.upsertSavingsGoal(
          userId: _activeUserId!,
          goal: newGoal,
        );
        final idx = goals.indexWhere((g) => g.id == newGoal.id);
        if (idx != -1) {
          goals[idx] = saved.copyWith(pendingSync: false);
          _persistToStorage();
        }
      } catch (e) {
        errorMessage.value = 'Saved locally; cloud sync pending: $e';
      }
    }
    return null;
  }

  Future<String?> updateGoal({
    required String id,
    required String title,
    required double targetAmount,
    double? currentAmount,
    DateTime? targetDate,
    bool clearTargetDate = false,
  }) async {
    final index = goals.indexWhere((g) => g.id == id);
    if (index == -1) return 'Savings goal not found.';

    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Goal name is required.';
    final cleanTarget = roundCurrency(targetAmount);
    if (cleanTarget <= 0) return 'Target amount must be greater than zero.';

    if (goals.any(
      (g) => g.id != id && g.dedupeKey == cleanTitle.toLowerCase(),
    )) {
      return 'Another savings goal named "$cleanTitle" already exists.';
    }

    final existing = goals[index];
    final cleanCurrent = currentAmount != null
        ? roundCurrency(currentAmount)
        : existing.currentAmount;
    if (cleanCurrent < 0) return 'Saved amount cannot be negative.';

    final updated = existing.copyWith(
      title: cleanTitle,
      targetAmount: cleanTarget,
      currentAmount: cleanCurrent,
      targetDate: targetDate,
      clearTargetDate: clearTargetDate,
      pendingSync: _activeUserId != null,
    );
    goals[index] = updated;
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        await _db.upsertSavingsGoal(updated);
      }
      return null;
    }

    if (_canSyncCloud) {
      try {
        final saved = await _backend.upsertSavingsGoal(
          userId: _activeUserId!,
          goal: updated,
        );
        final latestIdx = goals.indexWhere(
          (g) => g.id == saved.id || g.id == updated.id,
        );
        if (latestIdx != -1) {
          goals[latestIdx] = saved.copyWith(pendingSync: false);
          _persistToStorage();
        }
      } catch (e) {
        errorMessage.value = 'Updated locally; cloud sync pending: $e';
      }
    }
    return null;
  }

  /// Adds a savings allocation/transfer to a goal without creating ordinary
  /// income or expense transactions. Optionally deducts from [sourceWallet].
  Future<String?> contributeToGoal({
    required String goalId,
    required double amount,
    DateTime? date,
    WalletAccount? sourceWallet,
    WalletController? walletController,
    String note = '',
  }) async {
    final index = goals.indexWhere((g) => g.id == goalId);
    if (index == -1) return 'Savings goal not found.';
    final cleanAmount = roundCurrency(amount);
    if (cleanAmount <= 0) {
      return 'Contribution amount must be greater than zero.';
    }

    final existing = goals[index];
    final updated = existing.copyWith(
      currentAmount: roundCurrency(existing.currentAmount + cleanAmount),
      pendingSync: _activeUserId != null,
    );
    goals[index] = updated;

    final contribution = SavingsContribution(
      id: _nextLocalId('sc'),
      goalId: existing.id,
      amount: cleanAmount,
      date: date ?? DateTime.now(),
      walletId: sourceWallet?.id,
      walletName: sourceWallet?.name,
      note: note.trim().isEmpty ? 'Savings allocation' : note.trim(),
    );
    contributions.insert(0, contribution);
    _mutatedBeforeLoad = true;
    _persistToStorage();

    if (sourceWallet != null) {
      final wc =
          walletController ??
          (Get.isRegistered<WalletController>()
              ? Get.find<WalletController>()
              : null);
      if (wc != null) {
        await wc.adjustBalance(sourceWallet.id, -cleanAmount);
      }
    }

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        await _db.upsertSavingsGoal(updated);
        await _db.insertSavingsContribution(contribution);
      }
      return null;
    }

    if (_canSyncCloud) {
      try {
        final saved = await _backend.upsertSavingsGoal(
          userId: _activeUserId!,
          goal: updated,
        );
        final latestIdx = goals.indexWhere(
          (g) => g.id == saved.id || g.id == updated.id,
        );
        if (latestIdx != -1) {
          goals[latestIdx] = saved.copyWith(pendingSync: false);
          if (saved.id != existing.id) {
            for (int i = 0; i < contributions.length; i++) {
              if (contributions[i].goalId == existing.id) {
                contributions[i] = SavingsContribution(
                  id: contributions[i].id,
                  goalId: saved.id,
                  amount: contributions[i].amount,
                  date: contributions[i].date,
                  walletId: contributions[i].walletId,
                  walletName: contributions[i].walletName,
                  note: contributions[i].note,
                );
              }
            }
          }
          _persistToStorage();
        }
      } catch (e) {
        errorMessage.value =
            'Contribution saved locally; cloud sync pending: $e';
      }
    }
    return null;
  }

  Future<String?> completeGoal({
    required String goalId,
    WalletAccount? sourceWallet,
    WalletController? walletController,
  }) async {
    final goal = findById(goalId);
    if (goal == null) return 'Savings goal not found.';
    if (goal.isCompleted) return null;

    final remaining = goal.remainingAmount;
    if (remaining <= 0) return null;

    return contributeToGoal(
      goalId: goalId,
      amount: remaining,
      sourceWallet: sourceWallet,
      walletController: walletController,
      note: 'Completed goal allocation',
    );
  }

  Future<void> deleteGoal(String goalId) async {
    final index = goals.indexWhere((g) => g.id == goalId);
    if (index == -1) return;
    goals.removeAt(index);
    contributions.removeWhere((c) => c.goalId == goalId);
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        await _db.deleteSavingsGoal(goalId);
      }
      return;
    }

    if (_canSyncCloud) {
      try {
        await _backend.deleteSavingsGoal(
          userId: _activeUserId!,
          goalId: goalId,
        );
      } catch (e) {
        errorMessage.value = 'Removed locally; cloud delete failed: $e';
      }
    }
  }
}
