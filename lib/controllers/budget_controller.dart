import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/services/auth_backend.dart';

class BudgetController extends GetxController {
  static String storageKeyFor(String? userId) =>
      (userId != null && userId.isNotEmpty)
      ? 'budgets_$userId'
      : 'budgets_guest';

  final AuthBackend _backend;
  final GetStorage _storage;

  final budgets = <MonthlyBudget>[].obs;
  final isLoading = false.obs;
  final errorMessage = RxnString();

  String? _activeUserId;
  int _idSequence = 0;

  BudgetController({AuthBackend? backend, GetStorage? storage})
    : _backend = backend ?? SupabaseAuthBackend(),
      _storage = storage ?? GetStorage();

  String _nextLocalId() =>
      'b_${DateTime.now().microsecondsSinceEpoch}_${_idSequence++}';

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
      _activeUserId != null &&
      _activeUserId!.isNotEmpty &&
      _backend.isAvailable &&
      _currentAuthUserId == _activeUserId;

  @override
  void onInit() {
    super.onInit();
    _activeUserId = _currentAuthUserId;
    _loadFromStorage(_activeUserId);
    if (_canSyncCloud) {
      syncForUser(_activeUserId!);
    }
  }

  void _loadFromStorage(String? userId) {
    final raw = _storage.read<List>(storageKeyFor(userId)) ?? const [];
    final loaded = raw
        .whereType<Map>()
        .map((e) => MonthlyBudget.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    loaded.sort((a, b) => b.monthKey.compareTo(a.monthKey));
    budgets.assignAll(loaded);
  }

  void _persistToStorage() {
    _storage.write(
      storageKeyFor(_activeUserId),
      budgets.map((b) => b.toJson()).toList(),
    );
  }

  MonthlyBudget? budgetForMonth(
    DateTime month, {
    String category = 'Overall',
  }) {
    final key = monthKeyFor(month);
    for (final b in budgets) {
      if (b.monthKey == key && b.category == category) return b;
    }
    return null;
  }

  MonthlyBudget? get latestBudget {
    final sorted = budgets.where((b) => b.category == 'Overall').toList()
      ..sort((a, b) => b.monthKey.compareTo(a.monthKey));
    return sorted.isEmpty ? null : sorted.first;
  }

  double actualSpentFor(DateTime month, FinanceController financeController) =>
      financeController.expensesFor(month);

  double actualIncomeFor(
    DateTime month,
    FinanceController financeController, [
    MoneyToReceiveController? receiveController,
  ]) => financeController.receivedIncomeFor(month, receiveController);

  double remainingBudgetFor(
    DateTime month,
    FinanceController financeController,
  ) {
    final limit = budgetForMonth(month)?.monthlyBudgetLimit ?? 0.0;
    return roundCurrency(limit - actualSpentFor(month, financeController));
  }

  double budgetUsageRatioFor(
    DateTime month,
    FinanceController financeController,
  ) {
    final limit = budgetForMonth(month)?.monthlyBudgetLimit ?? 0.0;
    if (limit <= 0) return 0.0;
    return (actualSpentFor(month, financeController) / limit).clamp(0.0, 1.0);
  }

  double incomeProgressRatioFor(
    DateTime month,
    FinanceController financeController, [
    MoneyToReceiveController? receiveController,
  ]) {
    final target = budgetForMonth(month)?.monthlyIncomeTarget ?? 0.0;
    if (target <= 0) return 0.0;
    return (actualIncomeFor(month, financeController, receiveController) /
            target)
        .clamp(0.0, 1.0);
  }

  Future<void> syncForUser(String userId) async {
    if (userId.trim().isEmpty) return;
    _activeUserId = userId;
    errorMessage.value = null;
    _loadFromStorage(userId);

    if (!_backend.isAvailable || _currentAuthUserId != userId) {
      return;
    }

    isLoading.value = true;
    try {
      final localBeforeSync = List<MonthlyBudget>.from(budgets);
      final remote = await _backend.fetchBudgets(userId);

      final merged = <String, MonthlyBudget>{
        for (final r in remote) r.uniqueKey: r,
      };

      for (final local in localBeforeSync) {
        if (!local.pendingSync) continue;
        try {
          final saved = await _backend.upsertBudget(
            userId: userId,
            budget: local,
          );
          merged[saved.uniqueKey] = saved.copyWith(pendingSync: false);
        } catch (_) {
          merged[local.uniqueKey] = local;
        }
      }

      final result = merged.values.toList()
        ..sort((a, b) => b.monthKey.compareTo(a.monthKey));
      budgets.assignAll(result);
      _persistToStorage();
    } catch (e) {
      errorMessage.value = 'Could not sync budgets: $e';
    } finally {
      isLoading.value = false;
    }
  }

  void handleSignOut() {
    _activeUserId = null;
    errorMessage.value = null;
    _loadFromStorage(null);
  }

  Future<String?> saveBudget({
    required DateTime month,
    required double monthlyIncomeTarget,
    required double monthlyBudgetLimit,
    String category = 'Overall',
    String? currency,
  }) async {
    final cleanIncome = roundCurrency(monthlyIncomeTarget);
    final cleanLimit = roundCurrency(monthlyBudgetLimit);
    if (cleanIncome < 0 || cleanLimit < 0) {
      return 'Income target and budget limit cannot be negative.';
    }
    if (cleanIncome == 0 && cleanLimit == 0) {
      return 'Enter a monthly income target or a monthly budget limit greater than zero.';
    }

    final key = monthKeyFor(month);
    final existingIdx = budgets.indexWhere(
      (b) => b.monthKey == key && b.category == category,
    );

    final nextBudget = existingIdx != -1
        ? budgets[existingIdx].copyWith(
            monthlyIncomeTarget: cleanIncome,
            monthlyBudgetLimit: cleanLimit,
            currency: currency ?? budgets[existingIdx].currency,
            pendingSync: _activeUserId != null,
          )
        : MonthlyBudget(
            id: _nextLocalId(),
            userId: _activeUserId,
            monthKey: key,
            category: category,
            monthlyIncomeTarget: cleanIncome,
            monthlyBudgetLimit: cleanLimit,
            currency: currency ?? _defaultCurrency,
            pendingSync: _activeUserId != null,
          );

    if (existingIdx != -1) {
      budgets[existingIdx] = nextBudget;
    } else {
      budgets.insert(0, nextBudget);
    }
    budgets.sort((a, b) => b.monthKey.compareTo(a.monthKey));
    _persistToStorage();

    if (_canSyncCloud) {
      try {
        final saved = await _backend.upsertBudget(
          userId: _activeUserId!,
          budget: nextBudget,
        );
        final idx = budgets.indexWhere((b) => b.uniqueKey == saved.uniqueKey);
        if (idx != -1) {
          budgets[idx] = saved.copyWith(pendingSync: false);
          _persistToStorage();
        }
      } catch (e) {
        errorMessage.value = 'Saved locally; cloud sync pending: $e';
      }
    }
    return null;
  }
}
