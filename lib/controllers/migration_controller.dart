import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/migration_models.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/services/auth_backend.dart';
import 'package:todo_app/services/local_auth_backend.dart';

/// Safely migrates existing local GetStorage records to Supabase for the
/// authenticated user after explicit confirmation, without deleting or
/// overwriting local data.
class MigrationController extends GetxController {
  static const String deviceIdStorageKey = 'myledger_device_migration_id';
  static String checkpointKeyForUser(String userId) =>
      'cloud_migration_checkpoint_$userId';

  final AuthBackend _backend;
  final GetStorage _storage;

  final isMigrating = false.obs;
  final progressLabel = ''.obs;
  final checkpoint = Rxn<MigrationCheckpoint>();
  final localSummary = const LocalDataSummary().obs;
  final Set<String> _dismissedUsersThisSession = <String>{};

  // TEMPORARILY DISABLED – LOCAL ONLY MODE
  // Default to LocalAuthBackend so cloud migration is disabled in offline mode.
  // Inject SupabaseAuthBackend() to re-enable cloud migration.
  MigrationController({AuthBackend? backend, GetStorage? storage})
    : _backend = backend ?? LocalAuthBackend(),
      _storage = storage ?? GetStorage();

  bool get _isLocalOnly => _backend is LocalAuthBackend;

  String get deviceMigrationKey {
    final existing = _storage.read<String>(deviceIdStorageKey);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing;
    }
    final generated =
        'dev_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    _storage.write(deviceIdStorageKey, generated);
    return generated;
  }

  List<Todo> _readLocalTodos() {
    final raw = _storage.read<List>('todos') ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  List<IncomeEntry> _readLocalIncomes() {
    final raw = _storage.read<List>('finance_incomes') ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => IncomeEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  List<ExpenseEntry> _readLocalExpenses() {
    final raw = _storage.read<List>('finance_expenses') ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => ExpenseEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  List<BorrowedMoneyEntry> _readLocalBorrowed() {
    final raw = _storage.read(BorrowedMoneyController.storageKey);
    final loaded = <BorrowedMoneyEntry>[];
    if (raw is Map) {
      for (final value in raw.values) {
        if (value is List) {
          for (final item in value) {
            if (item is Map) {
              loaded.add(
                BorrowedMoneyEntry.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      }
    }
    return loaded;
  }

  List<MoneyToReceiveEntry> _readLocalMoneyToReceive() {
    final raw = _storage.read(MoneyToReceiveController.storageKey);
    final loaded = <MoneyToReceiveEntry>[];
    if (raw is Map) {
      for (final value in raw.values) {
        if (value is List) {
          for (final item in value) {
            if (item is Map) {
              loaded.add(
                MoneyToReceiveEntry.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      }
    }
    return loaded;
  }

  LocalDataSummary detectLocalDataSummary() {
    final todos = _readLocalTodos();
    final incomes = _readLocalIncomes();
    final expenses = _readLocalExpenses();
    final borrowed = _readLocalBorrowed();
    final mtr = _readLocalMoneyToReceive();

    final summary = LocalDataSummary(
      taskCount: todos.length,
      incomeCount: incomes.length,
      expenseCount: expenses.length,
      borrowedCount: borrowed.length,
      borrowedRepaymentCount: borrowed.fold<int>(
        0,
        (s, e) => s + e.repayments.length,
      ),
      moneyToReceiveCount: mtr.length,
      moneyToReceiveRepaymentCount: mtr.fold<int>(
        0,
        (s, e) => s + e.repayments.length,
      ),
    );
    localSummary.value = summary;
    return summary;
  }

  MigrationCheckpoint loadCheckpointForUser(String userId) {
    final raw = _storage.read(checkpointKeyForUser(userId));
    if (raw is Map) {
      final parsed = MigrationCheckpoint.fromJson(
        Map<String, dynamic>.from(raw),
      );
      checkpoint.value = parsed;
      return parsed;
    }
    final fresh = MigrationCheckpoint(
      userId: userId,
      deviceMigrationKey: deviceMigrationKey,
      summary: detectLocalDataSummary(),
    );
    checkpoint.value = fresh;
    return fresh;
  }

  void _saveCheckpoint(MigrationCheckpoint value) {
    checkpoint.value = value;
    _storage.write(checkpointKeyForUser(value.userId), value.toJson());
  }

  void dismissPromptForSession(String userId) {
    _dismissedUsersThisSession.add(userId);
  }

  Future<bool> shouldPromptMigration(String userId) async {
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly || !_backend.isAvailable) return false;
    if (_dismissedUsersThisSession.contains(userId)) return false;

    final summary = detectLocalDataSummary();
    if (!summary.hasAnyData) return false;

    final localCp = loadCheckpointForUser(userId);
    if (localCp.status == MigrationStatus.verifiedCompleted) {
      return false;
    }

    try {
      final remoteVerified = await _backend.hasVerifiedMigration(
        userId: userId,
        deviceMigrationKey: deviceMigrationKey,
      );
      if (remoteVerified) {
        _saveCheckpoint(
          localCp.copyWith(
            status: MigrationStatus.verifiedCompleted,
            summary: summary,
            verifiedAt: DateTime.now(),
            clearError: true,
          ),
        );
        return false;
      }
    } catch (_) {
      // If network check fails, still allow user to inspect/retry migration.
    }

    _saveCheckpoint(
      localCp.copyWith(
        status: localCp.status == MigrationStatus.failed
            ? MigrationStatus.failed
            : MigrationStatus.promptAvailable,
        summary: summary,
      ),
    );
    return true;
  }

  /// Uploads existing GetStorage records with `userId` ownership and verifies
  /// completion before marking migration complete. Local GetStorage records
  /// remain untouched for safety.
  Future<bool> runMigration(String userId) async {
    if (isMigrating.value) return false;
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (_isLocalOnly || !_backend.isAvailable) return false;

    final todos = _readLocalTodos();
    final incomes = _readLocalIncomes();
    final expenses = _readLocalExpenses();
    final borrowed = _readLocalBorrowed();
    final mtr = _readLocalMoneyToReceive();

    final currentCp = loadCheckpointForUser(userId);
    if (currentCp.status == MigrationStatus.verifiedCompleted) {
      return true;
    }

    isMigrating.value = true;
    progressLabel.value = 'Preparing local records...';
    _saveCheckpoint(
      currentCp.copyWith(status: MigrationStatus.inProgress, clearError: true),
    );

    try {
      final uploadedSummary = await _backend.uploadAndVerifyLocalData(
        userId: userId,
        deviceMigrationKey: deviceMigrationKey,
        todos: todos,
        incomes: incomes,
        expenses: expenses,
        borrowed: borrowed,
        moneyToReceive: mtr,
        onProgress: (step) => progressLabel.value = step,
      );

      _saveCheckpoint(
        currentCp.copyWith(
          status: MigrationStatus.verifiedCompleted,
          summary: uploadedSummary,
          verifiedAt: DateTime.now(),
          clearError: true,
        ),
      );
      progressLabel.value = 'Migration verified!';
      return true;
    } catch (e) {
      _saveCheckpoint(
        currentCp.copyWith(
          status: MigrationStatus.failed,
          lastError: e.toString(),
        ),
      );
      progressLabel.value = 'Migration interrupted. You can safely retry.';
      return false;
    } finally {
      isMigrating.value = false;
    }
  }
}
