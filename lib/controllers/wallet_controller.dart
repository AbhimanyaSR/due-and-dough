import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/services/local_auth_backend.dart';
import 'package:todo_app/services/local_database.dart';

class WalletController extends GetxController {
  static String storageKeyFor(String? userId) =>
      (userId != null && userId.isNotEmpty)
      ? 'wallets_$userId'
      : 'wallets_guest';

  final AuthBackend _backend;
  final GetStorage _storage;
  final LocalDatabase _db;

  final wallets = <WalletAccount>[].obs;
  final isLoading = false.obs;
  final errorMessage = RxnString();

  final Completer<void> _readyCompleter = Completer<void>();
  bool _mutatedBeforeLoad = false;

  String? _activeUserId;
  int _idSequence = 0;

  // TEMPORARILY DISABLED – LOCAL ONLY MODE
  // Defaults to LocalAuthBackend + SQLite. Inject SupabaseAuthBackend() to re-enable cloud sync.
  WalletController({
    AuthBackend? backend,
    GetStorage? storage,
    LocalDatabase? db,
  }) : _db = db ?? LocalDatabase.instance,
       _backend = backend ?? LocalAuthBackend(db: db ?? LocalDatabase.instance),
       _storage = storage ?? GetStorage();

  Future<void> get ready => _readyCompleter.future;

  bool get _isLocalOnly => _backend is LocalAuthBackend;

  String _nextLocalId() =>
      'w_${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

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

  WalletAccount? get primaryWallet {
    for (final w in wallets) {
      if (w.isPrimary) return w;
    }
    return wallets.isEmpty ? null : wallets.first;
  }

  double get totalBalance => roundCurrency(
    wallets.fold<double>(0.0, (sum, w) => sum + w.currentBalance),
  );

  double get totalOpeningBalance => roundCurrency(
    wallets.fold<double>(0.0, (sum, w) => sum + w.openingBalance),
  );

  WalletAccount? findById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final w in wallets) {
      if (w.id == id) return w;
    }
    return null;
  }

  String resolveWalletName(String? walletId, [String? fallback]) {
    final found = findById(walletId);
    if (found != null) return found.name;
    if (fallback != null && fallback.trim().isNotEmpty) return fallback.trim();
    return '';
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
      final loaded = await _db.fetchWallets();
      _sortWallets(loaded);
      if (!_mutatedBeforeLoad) {
        wallets.assignAll(loaded);
      } else {
        for (final w in wallets) {
          await _db.upsertWallet(w);
        }
      }
    } finally {
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
    }
  }

  void _loadFromStorage(String? userId) {
    final raw = _storage.read<List>(storageKeyFor(userId)) ?? const [];
    final loaded = raw
        .whereType<Map>()
        .map((e) => WalletAccount.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    _sortWallets(loaded);
    wallets.assignAll(loaded);
  }

  void _persistToStorage() {
    if (_isLocalOnly && _db.isOpen) return;
    _storage.write(
      storageKeyFor(_activeUserId),
      wallets.map((w) => w.toJson()).toList(),
    );
  }

  void _sortWallets(List<WalletAccount> list) {
    list.sort((a, b) {
      if (a.isPrimary != b.isPrimary) return a.isPrimary ? -1 : 1;
      return a.createdAt.compareTo(b.createdAt);
    });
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
      final localBeforeSync = List<WalletAccount>.from(wallets);
      final remoteWallets = await _backend.fetchWallets(userId);

      final mergedById = <String, WalletAccount>{
        for (final r in remoteWallets) r.id: r,
      };
      final remoteKeys = remoteWallets.map((w) => w.dedupeKey).toSet();

      // Push any offline-created or locally modified wallets without creating duplicates.
      for (final local in localBeforeSync) {
        if (!local.pendingSync) continue;
        final existsInRemote = mergedById.containsKey(local.id);
        final duplicateByNameType =
            !existsInRemote && remoteKeys.contains(local.dedupeKey);
        if (duplicateByNameType) {
          continue;
        }
        try {
          final saved = await _backend.upsertWallet(
            userId: userId,
            wallet: local,
          );
          mergedById[saved.id] = saved.copyWith(pendingSync: false);
          remoteKeys.add(saved.dedupeKey);
        } catch (_) {
          // Keep pending local wallet if a single upsert fails.
          mergedById[local.id] = local;
        }
      }

      final result = mergedById.values.toList();
      _sortWallets(result);
      wallets.assignAll(result);
      _persistToStorage();
    } catch (e) {
      errorMessage.value = 'Could not sync wallets: $e';
    } finally {
      isLoading.value = false;
    }
  }

  void handleSignOut() {
    _activeUserId = null;
    errorMessage.value = null;
    _loadFromStorage(null);
  }

  Future<String?> addWallet({
    required String name,
    required WalletType type,
    required double openingBalance,
    bool isPrimary = false,
    String? currency,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      return 'Wallet or account name is required.';
    }
    final cleanBalance = roundCurrency(openingBalance);
    final dedupe = '${cleanName.toLowerCase()}::${type.dbValue}';
    if (wallets.any((w) => w.dedupeKey == dedupe)) {
      return 'A ${type.label} named "$cleanName" already exists.';
    }

    final makePrimary = isPrimary || wallets.isEmpty;
    final updatedList = [...wallets];
    if (makePrimary) {
      for (int i = 0; i < updatedList.length; i++) {
        if (updatedList[i].isPrimary) {
          updatedList[i] = updatedList[i].copyWith(
            isPrimary: false,
            pendingSync: true,
          );
        }
      }
    }

    var newWallet = WalletAccount(
      id: _nextLocalId(),
      userId: _activeUserId,
      name: cleanName,
      type: type,
      openingBalance: cleanBalance,
      currentBalance: cleanBalance,
      currency: currency ?? _defaultCurrency,
      isPrimary: makePrimary,
      pendingSync: _activeUserId != null,
    );

    updatedList.add(newWallet);
    _sortWallets(updatedList);
    wallets.assignAll(updatedList);
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        for (final w in wallets) {
          await _db.upsertWallet(w);
        }
      }
      return null;
    }

    if (_canSyncCloud) {
      try {
        for (int i = 0; i < wallets.length; i++) {
          final w = wallets[i];
          if (w.id != newWallet.id && w.pendingSync) {
            final syncedOther = await _backend.upsertWallet(
              userId: _activeUserId!,
              wallet: w,
            );
            wallets[i] = syncedOther.copyWith(pendingSync: false);
          }
        }
        final saved = await _backend.upsertWallet(
          userId: _activeUserId!,
          wallet: newWallet,
        );
        final idx = wallets.indexWhere((w) => w.id == newWallet.id);
        if (idx != -1) {
          wallets[idx] = saved.copyWith(pendingSync: false);
          _sortWallets(wallets);
          _persistToStorage();
        }
      } catch (e) {
        errorMessage.value = 'Saved locally; cloud sync pending: $e';
      }
    }
    return null;
  }

  Future<String?> updateWallet({
    required String id,
    required String name,
    required WalletType type,
    required double currentBalance,
    double? openingBalance,
    bool? isPrimary,
  }) async {
    final index = wallets.indexWhere((w) => w.id == id);
    if (index == -1) return 'Wallet not found.';

    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      return 'Wallet or account name is required.';
    }
    final dedupe = '${cleanName.toLowerCase()}::${type.dbValue}';
    if (wallets.any((w) => w.id != id && w.dedupeKey == dedupe)) {
      return 'Another ${type.label} named "$cleanName" already exists.';
    }

    final existing = wallets[index];
    final nextPrimary = isPrimary ?? existing.isPrimary;
    final updatedList = [...wallets];

    if (nextPrimary) {
      for (int i = 0; i < updatedList.length; i++) {
        if (updatedList[i].id != id && updatedList[i].isPrimary) {
          updatedList[i] = updatedList[i].copyWith(
            isPrimary: false,
            pendingSync: true,
          );
        }
      }
    }

    final updated = existing.copyWith(
      name: cleanName,
      type: type,
      openingBalance: openingBalance ?? existing.openingBalance,
      currentBalance: roundCurrency(currentBalance),
      isPrimary: nextPrimary,
      pendingSync: _activeUserId != null,
    );
    updatedList[index] = updated;
    _sortWallets(updatedList);
    wallets.assignAll(updatedList);
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        for (final w in wallets) {
          await _db.upsertWallet(w);
        }
      }
      return null;
    }

    if (_canSyncCloud) {
      try {
        for (int i = 0; i < wallets.length; i++) {
          final w = wallets[i];
          if (w.pendingSync) {
            final saved = await _backend.upsertWallet(
              userId: _activeUserId!,
              wallet: w,
            );
            wallets[i] = saved.copyWith(pendingSync: false);
          }
        }
        _sortWallets(wallets);
        _persistToStorage();
      } catch (e) {
        errorMessage.value = 'Updated locally; cloud sync pending: $e';
      }
    }
    return null;
  }

  Future<void> setPrimaryWallet(String walletId) async {
    final target = findById(walletId);
    if (target == null || target.isPrimary) return;
    await updateWallet(
      id: target.id,
      name: target.name,
      type: target.type,
      currentBalance: target.currentBalance,
      isPrimary: true,
    );
  }

  /// Applies an already-persisted wallet snapshot into reactive memory.
  void applyWalletAccountInMemory(WalletAccount updated) {
    final index = wallets.indexWhere((w) => w.id == updated.id);
    if (index == -1) return;
    wallets[index] = updated;
    _mutatedBeforeLoad = true;
    _persistToStorage();
  }

  /// Applies a balance delta in reactive memory (used by atomic cross-controller
  /// operations that handle SQLite persistence themselves).
  WalletAccount? applyWalletDeltaInMemory(
    String walletId,
    double delta, {
    bool persist = true,
  }) {
    final index = wallets.indexWhere((w) => w.id == walletId);
    if (index == -1) return null;
    if (delta == 0) return wallets[index];

    final existing = wallets[index];
    final updated = existing.copyWith(
      currentBalance: roundCurrency(existing.currentBalance + delta),
      pendingSync: _activeUserId != null,
    );
    wallets[index] = updated;
    _mutatedBeforeLoad = true;
    if (persist) {
      _persistToStorage();
    }
    return updated;
  }

  /// Restores wallet list from a snapshot after an aborted/failed operation.
  void restoreWalletsSnapshot(List<WalletAccount> snapshot) {
    wallets.assignAll(snapshot);
    _persistToStorage();
  }

  Future<void> adjustBalance(String walletId, double delta) async {
    final index = wallets.indexWhere((w) => w.id == walletId);
    if (index == -1 || delta == 0) return;

    final existing = wallets[index];
    final updated = existing.copyWith(
      currentBalance: roundCurrency(existing.currentBalance + delta),
      pendingSync: _activeUserId != null,
    );
    wallets[index] = updated;
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        await _db.upsertWallet(updated);
      }
      return;
    }

    if (_canSyncCloud) {
      try {
        final saved = await _backend.upsertWallet(
          userId: _activeUserId!,
          wallet: updated,
        );
        final latestIdx = wallets.indexWhere(
          (w) => w.id == saved.id || w.id == updated.id,
        );
        if (latestIdx != -1) {
          wallets[latestIdx] = saved.copyWith(pendingSync: false);
          _persistToStorage();
        }
      } catch (_) {
        // Keep local balance update with pendingSync = true.
      }
    }
  }

  Future<void> deleteWallet(String walletId) async {
    final index = wallets.indexWhere((w) => w.id == walletId);
    if (index == -1) return;
    final removed = wallets[index];
    wallets.removeAt(index);

    if (removed.isPrimary && wallets.isNotEmpty) {
      wallets[0] = wallets[0].copyWith(isPrimary: true, pendingSync: true);
    }
    _mutatedBeforeLoad = true;
    _persistToStorage();

    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly) {
      if (_db.isOpen) {
        await _db.deleteWallet(walletId);
        if (wallets.isNotEmpty) {
          await _db.upsertWallet(wallets[0]);
        }
      }
      return;
    }

    if (_canSyncCloud) {
      try {
        await _backend.deleteWallet(userId: _activeUserId!, walletId: walletId);
        if (wallets.isNotEmpty && wallets[0].pendingSync) {
          final saved = await _backend.upsertWallet(
            userId: _activeUserId!,
            wallet: wallets[0],
          );
          wallets[0] = saved.copyWith(pendingSync: false);
          _persistToStorage();
        }
      } catch (e) {
        errorMessage.value = 'Removed locally; cloud delete failed: $e';
      }
    }
  }
}
