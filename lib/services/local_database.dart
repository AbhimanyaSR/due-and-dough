import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/budget_model.dart';
import 'package:todo_app/models/finance_model.dart';
import 'package:todo_app/models/money_to_receive_model.dart';
import 'package:todo_app/models/savings_goal_model.dart';
import 'package:todo_app/models/todo_model.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/models/wallet_model.dart';

/// Centralized local SQLite database for Due and Dough (local-only mode).
///
/// Replaces cloud storage when Supabase is temporarily disabled while keeping
/// all relational data (profile, wallets, tasks, income/expenses, borrowed/lent
/// records, budgets, savings goals, recurring transactions, and reminders)
/// persisted locally on device across app restarts.
class LocalDatabase {
  static const int _schemaVersion = 5;
  static const String _defaultDbName = 'due_and_dough_local.db';
  static const String _migrationMetaKey = 'getstorage_migrated_v1';
  static const String localUserId = 'local_owner';

  static LocalDatabase instance = LocalDatabase._();

  final String? _databasePathOverride;
  final bool _inMemory;

  Database? _db;
  Future<Database>? _openingFuture;
  final List<Future<void>> _pendingWrites = <Future<void>>[];
  Future<void> _writeTail = Future<void>.value();

  LocalDatabase._({String? databasePathOverride, bool inMemory = false})
    : _databasePathOverride = databasePathOverride,
      _inMemory = inMemory;

  /// Creates an isolated database instance for tests or custom file paths.
  factory LocalDatabase.custom({String? databasePath, bool inMemory = false}) {
    return LocalDatabase._(
      databasePathOverride: databasePath,
      inMemory: inMemory,
    );
  }

  /// Replaces the shared singleton instance (primarily for unit/widget tests).
  static Future<void> setInstanceForTesting(LocalDatabase db) async {
    await instance.close();
    instance = db;
  }

  bool get isOpen => _db != null && _db!.isOpen;

  static bool _ffiInitialized = false;

  static void _ensureDatabaseFactory() {
    if (kIsWeb) return;
    if (Platform.isWindows || Platform.isLinux) {
      if (!_ffiInitialized) {
        sqfliteFfiInit();
        _ffiInitialized = true;
      }
      databaseFactory = databaseFactoryFfi;
    }
  }

  /// Opens the SQLite database (idempotent) and ensures tables exist.
  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    if (_openingFuture != null) return _openingFuture!;

    _openingFuture = _openInternal();
    try {
      _db = await _openingFuture!;
      return _db!;
    } finally {
      _openingFuture = null;
    }
  }

  Future<Database> _openInternal() async {
    _ensureDatabaseFactory();

    final String dbPath;
    if (_inMemory) {
      dbPath = inMemoryDatabasePath;
    } else if (_databasePathOverride != null &&
        _databasePathOverride.isNotEmpty) {
      dbPath = _databasePathOverride;
    } else {
      final dir = await getDatabasesPath();
      dbPath = p.join(dir, _defaultDbName);
    }

    return openDatabase(
      dbPath,
      version: _schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _ensureColumn(
            db,
            'borrowed_repayments',
            'wallet_id',
            'TEXT NULL',
          );
          await _ensureColumn(
            db,
            'borrowed_repayments',
            'wallet_name',
            'TEXT NULL',
          );
          await _ensureColumn(
            db,
            'borrowed_repayments',
            'expense_id',
            'TEXT NULL',
          );
          await _ensureColumn(
            db,
            'borrowed_repayments',
            'idempotency_key',
            'TEXT NULL',
          );
          await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_borrowed_repay_idempotency '
            'ON borrowed_repayments(borrow_id, idempotency_key) '
            'WHERE idempotency_key IS NOT NULL',
          );
        }
        if (oldVersion < 3) {
          final legacyRows = await db.rawQuery('''
            SELECT br.id, br.borrow_id, br.amount, br.date, br.wallet_id, br.wallet_name, bm.person_name
            FROM borrowed_repayments br
            INNER JOIN borrowed_money bm ON bm.id = br.borrow_id
            WHERE br.expense_id IS NULL OR br.expense_id = ''
          ''');
          for (final row in legacyRows) {
            final repId = row['id']?.toString() ?? '';
            if (repId.isEmpty) continue;
            final expId = 'brep_exp_$repId';
            final personName = row['person_name']?.toString() ?? 'Unknown';
            final amount = roundCurrency(
              (row['amount'] as num?)?.toDouble() ?? 0.0,
            );
            final dateStr =
                row['date']?.toString() ?? DateTime.now().toIso8601String();
            final parsedDate = DateTime.tryParse(dateStr) ?? DateTime.now();
            await db.insert('transactions', {
              'id': expId,
              'tx_type': 'expense',
              'title': 'Repayment to $personName',
              'category': 'Loan Repayment',
              'amount': amount,
              'occurred_on': dateStr,
              'month_key': monthKeyFor(parsedDate),
              'wallet_id': row['wallet_id'],
              'wallet_name': row['wallet_name'],
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
            await db.update(
              'borrowed_repayments',
              {'expense_id': expId},
              where: 'id = ?',
              whereArgs: [repId],
            );
          }
        }
        if (oldVersion < 4) {
          await _ensureColumn(
            db,
            'money_to_receive_repayments',
            'idempotency_key',
            'TEXT NULL',
          );
          await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_mtr_repay_idempotency '
            'ON money_to_receive_repayments(receive_id, idempotency_key) '
            'WHERE idempotency_key IS NOT NULL',
          );
        }
        if (oldVersion < 5) {
          await _ensureColumn(db, 'tasks', 'reminder_at', 'TEXT NULL');
        }
      },
    );
  }

  Future<void> _ensureColumn(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final exists = columns.any((c) => c['name']?.toString() == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> initialize() async {
    await database;
  }

  /// Tracks fire-and-forget writes from synchronous controller methods so tests
  /// and shutdown hooks can await completion deterministically.
  void trackWrite(Future<void> future) {
    late final Future<void> wrapped;
    wrapped = future
        .catchError((Object e, StackTrace st) {
          if (kDebugMode) {
            debugPrint('[LocalDatabase] Async write error: $e');
          }
        })
        .whenComplete(() {
          _pendingWrites.remove(wrapped);
        });
    _pendingWrites.add(wrapped);
  }

  /// Runs [action] strictly after previously enqueued writes so dependent
  /// synchronous controller calls execute in deterministic order.
  void enqueueWrite(Future<void> Function() action) {
    final next = _writeTail.then((_) => action());
    _writeTail = next.catchError((Object e, StackTrace st) {
      if (kDebugMode) {
        debugPrint('[LocalDatabase] Queued write error: $e');
      }
    });
    trackWrite(next);
  }

  Future<void> flush() async {
    while (_pendingWrites.isNotEmpty) {
      final batch = List<Future<void>>.from(_pendingWrites);
      await Future.wait(batch);
    }
  }

  Future<void> close() async {
    await flush();
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS profiles (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        full_name TEXT NOT NULL DEFAULT 'Personal Ledger',
        email TEXT NOT NULL DEFAULT 'local@device',
        mobile_number TEXT NOT NULL DEFAULT '',
        date_of_birth TEXT NULL,
        country TEXT NOT NULL DEFAULT 'India',
        currency TEXT NOT NULL DEFAULT 'INR',
        language TEXT NOT NULL DEFAULT 'English',
        avatar_url TEXT NULL,
        avatar_path TEXT NULL,
        onboarding_completed INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS wallets (
        id TEXT PRIMARY KEY,
        user_id TEXT NULL,
        name TEXT NOT NULL,
        wallet_type TEXT NOT NULL,
        opening_balance REAL NOT NULL DEFAULT 0.0,
        current_balance REAL NOT NULL DEFAULT 0.0,
        currency TEXT NOT NULL DEFAULT 'INR',
        is_primary INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        pending_sync INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS tasks (
        id TEXT PRIMARY KEY,
        text TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0,
        due_date TEXT NULL,
        reminder_at TEXT NULL,
        priority TEXT NOT NULL DEFAULT 'medium',
        category TEXT NOT NULL DEFAULT 'Personal',
        notes TEXT NOT NULL DEFAULT '',
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('income', 'expense')),
        title TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'Other',
        amount REAL NOT NULL,
        occurred_on TEXT NOT NULL,
        month_key TEXT NOT NULL,
        wallet_id TEXT NULL,
        wallet_name TEXT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_month ON transactions(month_key, occurred_on DESC)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS borrowed_money (
        id TEXT PRIMARY KEY,
        person_name TEXT NOT NULL,
        amount REAL NOT NULL,
        borrowed_date TEXT NOT NULL,
        due_date TEXT NULL,
        description TEXT NOT NULL DEFAULT '',
        month_key TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_borrowed_date ON borrowed_money(borrowed_date DESC)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS borrowed_repayments (
        id TEXT PRIMARY KEY,
        borrow_id TEXT NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        wallet_id TEXT NULL,
        wallet_name TEXT NULL,
        expense_id TEXT NULL,
        idempotency_key TEXT NULL,
        FOREIGN KEY (borrow_id) REFERENCES borrowed_money(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_borrowed_repay_parent ON borrowed_repayments(borrow_id)',
    );
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_borrowed_repay_idempotency '
      'ON borrowed_repayments(borrow_id, idempotency_key) '
      'WHERE idempotency_key IS NOT NULL',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS money_to_receive (
        id TEXT PRIMARY KEY,
        person_name TEXT NOT NULL,
        amount REAL NOT NULL,
        given_date TEXT NOT NULL,
        expected_return_date TEXT NULL,
        notes TEXT NOT NULL DEFAULT '',
        month_key TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_mtr_date ON money_to_receive(given_date DESC)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS money_to_receive_repayments (
        id TEXT PRIMARY KEY,
        receive_id TEXT NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        idempotency_key TEXT NULL,
        FOREIGN KEY (receive_id) REFERENCES money_to_receive(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_mtr_repay_parent ON money_to_receive_repayments(receive_id)',
    );
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_mtr_repay_idempotency '
      'ON money_to_receive_repayments(receive_id, idempotency_key) '
      'WHERE idempotency_key IS NOT NULL',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS budgets (
        id TEXT PRIMARY KEY,
        user_id TEXT NULL,
        month_key TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'Overall',
        monthly_income_target REAL NOT NULL DEFAULT 0.0,
        monthly_budget_limit REAL NOT NULL DEFAULT 0.0,
        currency TEXT NOT NULL DEFAULT 'INR',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        pending_sync INTEGER NOT NULL DEFAULT 0,
        UNIQUE(month_key, category)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS savings_goals (
        id TEXT PRIMARY KEY,
        user_id TEXT NULL,
        title TEXT NOT NULL,
        target_amount REAL NOT NULL,
        current_amount REAL NOT NULL DEFAULT 0.0,
        target_date TEXT NULL,
        currency TEXT NOT NULL DEFAULT 'INR',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        pending_sync INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS savings_contributions (
        id TEXT PRIMARY KEY,
        goal_id TEXT NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        wallet_id TEXT NULL,
        wallet_name TEXT NULL,
        note TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (goal_id) REFERENCES savings_goals(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS recurring_transactions (
        id TEXT PRIMARY KEY,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('income', 'expense')),
        title TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'Bills',
        amount REAL NOT NULL,
        frequency TEXT NOT NULL CHECK (frequency IN ('daily', 'weekly', 'monthly', 'yearly')),
        next_run_on TEXT NOT NULL,
        last_generated_on TEXT NULL,
        wallet_id TEXT NULL,
        wallet_name TEXT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        notes TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS reminders (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        remind_at TEXT NOT NULL,
        related_type TEXT NOT NULL DEFAULT 'general',
        related_id TEXT NULL,
        is_done INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  /// Safely imports any pre-existing GetStorage data into SQLite strictly once.
  ///
  /// Uses a single SQLite transaction + `app_meta` checkpoint + `ConflictAlgorithm.ignore`
  /// so repeated app launches never duplicate records, and never deletes existing
  /// GetStorage keys.
  Future<bool> migrateFromGetStorageIfNeeded([GetStorage? storage]) async {
    final db = await database;
    final box = storage ?? GetStorage();

    final existingFlag = await db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_migrationMetaKey],
      limit: 1,
    );
    if (existingFlag.isNotEmpty && existingFlag.first['value'] == '1') {
      return false;
    }

    await db.transaction((txn) async {
      // Re-check inside transaction to avoid races.
      final check = await txn.query(
        'app_meta',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [_migrationMetaKey],
        limit: 1,
      );
      if (check.isNotEmpty && check.first['value'] == '1') {
        return;
      }

      int seq = 0;
      String fallbackId(String prefix) =>
          '${prefix}_mig_${DateTime.now().microsecondsSinceEpoch}_${seq++}';

      // 1. Todos
      final rawTodos = box.read<List>('todos') ?? const [];
      for (int i = 0; i < rawTodos.length; i++) {
        final raw = rawTodos[i];
        if (raw is! Map) continue;
        final todo = Todo.fromJson(Map<String, dynamic>.from(raw));
        final id = todo.id.trim().isNotEmpty
            ? todo.id.trim()
            : 'legacy_task_$i';
        await txn.insert('tasks', {
          'id': id,
          'text': todo.text,
          'done': todo.done ? 1 : 0,
          'due_date': todo.dueDate?.toIso8601String(),
          'reminder_at': todo.reminderAt?.toIso8601String(),
          'priority': todo.priority.name,
          'category': todo.category,
          'notes': todo.notes,
          'sort_order': i,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      // 2. Incomes
      final rawIncomes = box.read<List>('finance_incomes') ?? const [];
      for (final raw in rawIncomes) {
        if (raw is! Map) continue;
        final inc = IncomeEntry.fromJson(Map<String, dynamic>.from(raw));
        final id = inc.id.trim().isNotEmpty ? inc.id.trim() : fallbackId('inc');
        await txn.insert('transactions', {
          'id': id,
          'tx_type': 'income',
          'title': inc.title,
          'category': 'Income',
          'amount': inc.amount,
          'occurred_on': inc.date.toIso8601String(),
          'month_key': monthKeyFor(inc.date),
          'wallet_id': inc.walletId,
          'wallet_name': inc.walletName,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      // 3. Expenses
      final rawExpenses = box.read<List>('finance_expenses') ?? const [];
      for (final raw in rawExpenses) {
        if (raw is! Map) continue;
        final exp = ExpenseEntry.fromJson(Map<String, dynamic>.from(raw));
        final id = exp.id.trim().isNotEmpty ? exp.id.trim() : fallbackId('exp');
        await txn.insert('transactions', {
          'id': id,
          'tx_type': 'expense',
          'title': exp.title,
          'category': exp.category,
          'amount': exp.amount,
          'occurred_on': exp.date.toIso8601String(),
          'month_key': monthKeyFor(exp.date),
          'wallet_id': exp.walletId,
          'wallet_name': exp.walletName,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      // 4. Borrowed Money & Repayments
      final rawBorrowed = box.read('borrowed_money_by_month');
      if (rawBorrowed is Map) {
        for (final value in rawBorrowed.values) {
          if (value is! List) continue;
          for (final item in value) {
            if (item is! Map) continue;
            final entry = BorrowedMoneyEntry.fromJson(
              Map<String, dynamic>.from(item),
            );
            final id = entry.id.trim().isNotEmpty
                ? entry.id.trim()
                : fallbackId('bor');
            await txn.insert('borrowed_money', {
              'id': id,
              'person_name': entry.personName,
              'amount': entry.amount,
              'borrowed_date': entry.borrowedDate.toIso8601String(),
              'due_date': entry.dueDate?.toIso8601String(),
              'description': entry.description,
              'month_key': entry.monthKey,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
            for (final rep in entry.repayments) {
              final repId = rep.id.trim().isNotEmpty
                  ? rep.id.trim()
                  : fallbackId('brep');
              await txn.insert('borrowed_repayments', {
                'id': repId,
                'borrow_id': id,
                'amount': rep.amount,
                'date': rep.date.toIso8601String(),
                'note': rep.note,
                'wallet_id': rep.walletId,
                'wallet_name': rep.walletName,
                'expense_id': rep.expenseId,
                'idempotency_key': rep.idempotencyKey,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
          }
        }
      }

      // 5. Money to Receive & Repayments
      final rawReceive = box.read('money_to_receive_by_month');
      if (rawReceive is Map) {
        for (final value in rawReceive.values) {
          if (value is! List) continue;
          for (final item in value) {
            if (item is! Map) continue;
            final entry = MoneyToReceiveEntry.fromJson(
              Map<String, dynamic>.from(item),
            );
            final id = entry.id.trim().isNotEmpty
                ? entry.id.trim()
                : fallbackId('mtr');
            await txn.insert('money_to_receive', {
              'id': id,
              'person_name': entry.personName,
              'amount': entry.amount,
              'given_date': entry.givenDate.toIso8601String(),
              'expected_return_date': entry.expectedReturnDate
                  ?.toIso8601String(),
              'notes': entry.notes,
              'month_key': entry.monthKey,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
            for (final rep in entry.repayments) {
              final repId = rep.id.trim().isNotEmpty
                  ? rep.id.trim()
                  : fallbackId('mrep');
              await txn.insert(
                'money_to_receive_repayments',
                {
                  'id': repId,
                  'receive_id': id,
                  'amount': rep.amount,
                  'date': rep.date.toIso8601String(),
                  'note': rep.note,
                  'idempotency_key': rep.idempotencyKey,
                },
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
            }
          }
        }
      }

      // 6. Wallets, Budgets, Savings Goals & Contributions (both guest and cached user keys)
      List<String> allKeys;
      try {
        final rawKeys = box.getKeys<Iterable<dynamic>>();
        allKeys = rawKeys.map((e) => e.toString()).toList();
      } catch (_) {
        allKeys = const <String>[];
      }

      final seenWalletDedupe = <String>{};
      final existingWalletRows = await txn.query('wallets');
      for (final row in existingWalletRows) {
        final name = (row['name']?.toString() ?? '').trim().toLowerCase();
        final type = (row['wallet_type']?.toString() ?? '')
            .trim()
            .toLowerCase();
        seenWalletDedupe.add('$name::$type');
      }

      final walletKeys = <String>{
        'wallets_guest',
        ...allKeys.where((k) => k.startsWith('wallets_')),
      };
      for (final key in walletKeys) {
        final rawList = box.read<List>(key) ?? const [];
        for (final item in rawList) {
          if (item is! Map) continue;
          final wallet = WalletAccount.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (seenWalletDedupe.contains(wallet.dedupeKey)) continue;
          seenWalletDedupe.add(wallet.dedupeKey);
          final id = wallet.id.trim().isNotEmpty
              ? wallet.id.trim()
              : fallbackId('w');
          await txn.insert('wallets', {
            'id': id,
            'user_id': localUserId,
            'name': wallet.name.trim(),
            'wallet_type': wallet.type.dbValue,
            'opening_balance': wallet.openingBalance,
            'current_balance': wallet.currentBalance,
            'currency': wallet.currency,
            'is_primary': wallet.isPrimary ? 1 : 0,
            'created_at': wallet.createdAt.toIso8601String(),
            'updated_at': wallet.updatedAt.toIso8601String(),
            'pending_sync': 0,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }

      final budgetKeys = <String>{
        'budgets_guest',
        ...allKeys.where((k) => k.startsWith('budgets_')),
      };
      for (final key in budgetKeys) {
        final rawList = box.read<List>(key) ?? const [];
        for (final item in rawList) {
          if (item is! Map) continue;
          final budget = MonthlyBudget.fromJson(
            Map<String, dynamic>.from(item),
          );
          final id = budget.id.trim().isNotEmpty
              ? budget.id.trim()
              : fallbackId('b');
          await txn.insert('budgets', {
            'id': id,
            'user_id': localUserId,
            'month_key': budget.monthKey,
            'category': budget.category,
            'monthly_income_target': budget.monthlyIncomeTarget,
            'monthly_budget_limit': budget.monthlyBudgetLimit,
            'currency': budget.currency,
            'created_at': budget.createdAt.toIso8601String(),
            'updated_at': budget.updatedAt.toIso8601String(),
            'pending_sync': 0,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }

      final seenGoalTitles = <String>{};
      final existingGoalRows = await txn.query('savings_goals');
      for (final row in existingGoalRows) {
        seenGoalTitles.add(
          (row['title']?.toString() ?? '').trim().toLowerCase(),
        );
      }
      final remappedGoalIds = <String, String>{};

      final goalKeys = <String>{
        'savings_goals_guest',
        ...allKeys.where((k) => k.startsWith('savings_goals_')),
      };
      for (final key in goalKeys) {
        final rawList = box.read<List>(key) ?? const [];
        for (final item in rawList) {
          if (item is! Map) continue;
          final goal = SavingsGoal.fromJson(Map<String, dynamic>.from(item));
          if (seenGoalTitles.contains(goal.dedupeKey)) continue;
          seenGoalTitles.add(goal.dedupeKey);
          final id = goal.id.trim().isNotEmpty
              ? goal.id.trim()
              : fallbackId('sg');
          remappedGoalIds[goal.id] = id;
          await txn.insert('savings_goals', {
            'id': id,
            'user_id': localUserId,
            'title': goal.title.trim(),
            'target_amount': goal.targetAmount,
            'current_amount': goal.currentAmount,
            'target_date': goal.targetDate != null
                ? '${goal.targetDate!.year.toString().padLeft(4, '0')}-${goal.targetDate!.month.toString().padLeft(2, '0')}-${goal.targetDate!.day.toString().padLeft(2, '0')}'
                : null,
            'currency': goal.currency,
            'created_at': goal.createdAt.toIso8601String(),
            'updated_at': goal.updatedAt.toIso8601String(),
            'pending_sync': 0,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }

      final contribKeys = <String>{
        'savings_contributions_guest',
        ...allKeys.where((k) => k.startsWith('savings_contributions_')),
      };
      for (final key in contribKeys) {
        final rawList = box.read<List>(key) ?? const [];
        for (final item in rawList) {
          if (item is! Map) continue;
          final c = SavingsContribution.fromJson(
            Map<String, dynamic>.from(item),
          );
          final resolvedGoalId = remappedGoalIds[c.goalId] ?? c.goalId;
          final goalExists = await txn.query(
            'savings_goals',
            columns: ['id'],
            where: 'id = ?',
            whereArgs: [resolvedGoalId],
            limit: 1,
          );
          if (goalExists.isEmpty) continue;
          final id = c.id.trim().isNotEmpty ? c.id.trim() : fallbackId('sc');
          await txn.insert('savings_contributions', {
            'id': id,
            'goal_id': resolvedGoalId,
            'amount': c.amount,
            'date': c.date.toIso8601String(),
            'wallet_id': c.walletId,
            'wallet_name': c.walletName,
            'note': c.note,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }

      // 7. Seed default local profile if not already present, preserving stored currency.
      final existingProfile = await txn.query(
        'profiles',
        where: 'id = ?',
        whereArgs: [localUserId],
        limit: 1,
      );
      if (existingProfile.isEmpty) {
        final savedCurrency = box
            .read<String>('myledger_active_currency')
            ?.trim();
        final currency = (savedCurrency != null && savedCurrency.isNotEmpty)
            ? savedCurrency
            : 'INR';
        final nowIso = DateTime.now().toIso8601String();
        await txn.insert('profiles', {
          'id': localUserId,
          'user_id': localUserId,
          'full_name': 'Personal Ledger',
          'email': 'Offline Personal Mode',
          'mobile_number': '',
          'date_of_birth': null,
          'country': 'India',
          'currency': currency,
          'language': 'English',
          'avatar_url': null,
          'avatar_path': null,
          'onboarding_completed': 1,
          'created_at': nowIso,
          'updated_at': nowIso,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      await txn.insert('app_meta', {
        'key': _migrationMetaKey,
        'value': '1',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });

    return true;
  }

  // ---------------------------------------------------------------------------
  // Profile
  // ---------------------------------------------------------------------------

  Future<UserProfile?> fetchProfile(String userId) async {
    final db = await database;
    final rows = await db.query(
      'profiles',
      where: 'id = ? OR user_id = ?',
      whereArgs: [userId, userId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final rawDob = row['date_of_birth']?.toString() ?? '';
    return UserProfile(
      id: row['id']?.toString() ?? userId,
      userId: row['user_id']?.toString() ?? userId,
      fullName: row['full_name']?.toString() ?? 'Personal Ledger',
      email: row['email']?.toString() ?? 'Offline Personal Mode',
      mobileNumber: row['mobile_number']?.toString() ?? '',
      dateOfBirth: rawDob.isNotEmpty ? DateTime.tryParse(rawDob) : null,
      country: row['country']?.toString() ?? 'India',
      currency: row['currency']?.toString() ?? 'INR',
      language: row['language']?.toString() ?? 'English',
      avatarUrl: row['avatar_url']?.toString(),
      avatarPath: row['avatar_path']?.toString(),
      onboardingCompleted: (row['onboarding_completed'] as int? ?? 1) == 1,
    );
  }

  Future<UserProfile> ensureLocalProfile({
    String userId = localUserId,
    String email = 'Offline Personal Mode',
    String? fullName,
    String? avatarUrl,
    String currency = 'INR',
  }) async {
    final existing = await fetchProfile(userId);
    if (existing != null) return existing;

    final nowIso = DateTime.now().toIso8601String();
    final resolvedName = (fullName?.trim().isNotEmpty ?? false)
        ? fullName!.trim()
        : 'Personal Ledger';
    final profile = UserProfile(
      id: userId,
      userId: userId,
      fullName: resolvedName,
      email: email,
      currency: currency,
      avatarUrl: avatarUrl,
      onboardingCompleted: true,
    );

    final db = await database;
    await db.insert('profiles', {
      'id': profile.id,
      'user_id': profile.userId,
      'full_name': profile.fullName,
      'email': profile.email,
      'mobile_number': profile.mobileNumber,
      'date_of_birth': null,
      'country': profile.country,
      'currency': profile.currency,
      'language': profile.language,
      'avatar_url': profile.avatarUrl,
      'avatar_path': profile.avatarPath,
      'onboarding_completed': profile.onboardingCompleted ? 1 : 0,
      'created_at': nowIso,
      'updated_at': nowIso,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return profile;
  }

  Future<UserProfile> upsertProfile(UserProfile profile) async {
    final db = await database;
    final nowIso = DateTime.now().toIso8601String();
    final existing = await fetchProfile(profile.userId);
    final dobStr = profile.dateOfBirth != null
        ? '${profile.dateOfBirth!.year.toString().padLeft(4, '0')}-${profile.dateOfBirth!.month.toString().padLeft(2, '0')}-${profile.dateOfBirth!.day.toString().padLeft(2, '0')}'
        : null;

    await db.insert('profiles', {
      'id': profile.id,
      'user_id': profile.userId,
      'full_name': profile.fullName.trim(),
      'email': profile.email.trim(),
      'mobile_number': profile.mobileNumber.trim(),
      'date_of_birth': dobStr,
      'country': profile.country.trim(),
      'currency': profile.currency.trim(),
      'language': profile.language.trim(),
      'avatar_url': profile.avatarUrl,
      'avatar_path': profile.avatarPath,
      'onboarding_completed': profile.onboardingCompleted ? 1 : 0,
      'created_at': existing != null ? nowIso : nowIso,
      'updated_at': nowIso,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return (await fetchProfile(profile.userId)) ?? profile;
  }

  /// Saves avatar bytes to a local file inside the app directory and returns the file path.
  Future<String> saveLocalAvatarBytes({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
    String? previousPath,
  }) async {
    final cleanExt = fileExtension.toLowerCase().replaceAll('.', '');
    final ext = (cleanExt == 'png' || cleanExt == 'webp') ? cleanExt : 'jpg';

    final String baseDir;
    if (_inMemory) {
      baseDir = Directory.systemTemp.path;
    } else if (_databasePathOverride != null &&
        _databasePathOverride.isNotEmpty) {
      baseDir = p.dirname(_databasePathOverride);
    } else {
      baseDir = await getDatabasesPath();
    }

    final avatarDir = Directory(p.join(baseDir, 'avatars'));
    if (!avatarDir.existsSync()) {
      avatarDir.createSync(recursive: true);
    }

    final filePath = p.join(
      avatarDir.path,
      '${userId}_avatar_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);

    if (previousPath != null &&
        previousPath.isNotEmpty &&
        previousPath != filePath) {
      try {
        final prev = File(previousPath);
        if (prev.existsSync()) {
          await prev.delete();
        }
      } catch (_) {}
    }

    return filePath;
  }

  // ---------------------------------------------------------------------------
  // Tasks
  // ---------------------------------------------------------------------------

  Future<List<Todo>> fetchTasks() async {
    final db = await database;
    final rows = await db.query('tasks', orderBy: 'sort_order ASC, rowid ASC');
    return rows.map((row) {
      final rawDue = row['due_date']?.toString() ?? '';
      final rawReminder = row['reminder_at']?.toString() ?? '';
      return Todo(
        id: row['id']?.toString() ?? '',
        text: row['text']?.toString() ?? '',
        done: (row['done'] as int? ?? 0) == 1,
        dueDate: rawDue.isNotEmpty ? DateTime.tryParse(rawDue) : null,
        reminderAt: rawReminder.isNotEmpty
            ? DateTime.tryParse(rawReminder)
            : null,
        priority: TodoPriorityX.fromString(row['priority']?.toString()),
        category: row['category']?.toString() ?? 'Personal',
        notes: row['notes']?.toString() ?? '',
      );
    }).toList();
  }

  Future<void> replaceAllTasks(List<Todo> todos) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('tasks');
      for (int i = 0; i < todos.length; i++) {
        final t = todos[i];
        await txn.insert('tasks', {
          'id': t.id,
          'text': t.text,
          'done': t.done ? 1 : 0,
          'due_date': t.dueDate?.toIso8601String(),
          'reminder_at': t.reminderAt?.toIso8601String(),
          'priority': t.priority.name,
          'category': t.category,
          'notes': t.notes,
          'sort_order': i,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Transactions (Income & Expenses)
  // ---------------------------------------------------------------------------

  Future<({List<IncomeEntry> incomes, List<ExpenseEntry> expenses})>
  fetchTransactions() async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      orderBy: 'occurred_on DESC, rowid DESC',
    );
    final incomes = <IncomeEntry>[];
    final expenses = <ExpenseEntry>[];

    for (final row in rows) {
      final txType = row['tx_type']?.toString() ?? '';
      final date =
          DateTime.tryParse(row['occurred_on']?.toString() ?? '') ??
          DateTime.now();
      final amount = roundCurrency((row['amount'] as num?)?.toDouble() ?? 0.0);
      if (txType == 'income') {
        incomes.add(
          IncomeEntry(
            id: row['id']?.toString() ?? '',
            title: row['title']?.toString() ?? 'Income',
            amount: amount,
            date: date,
            walletId: row['wallet_id']?.toString(),
            walletName: row['wallet_name']?.toString(),
          ),
        );
      } else if (txType == 'expense') {
        expenses.add(
          ExpenseEntry(
            id: row['id']?.toString() ?? '',
            title: row['title']?.toString() ?? 'Expense',
            category: row['category']?.toString() ?? 'Other',
            amount: amount,
            date: date,
            walletId: row['wallet_id']?.toString(),
            walletName: row['wallet_name']?.toString(),
          ),
        );
      }
    }
    return (incomes: incomes, expenses: expenses);
  }

  Future<void> upsertIncome(IncomeEntry entry) async {
    final db = await database;
    await db.insert('transactions', {
      'id': entry.id,
      'tx_type': 'income',
      'title': entry.title,
      'category': 'Income',
      'amount': roundCurrency(entry.amount),
      'occurred_on': entry.date.toIso8601String(),
      'month_key': monthKeyFor(entry.date),
      'wallet_id': entry.walletId,
      'wallet_name': entry.walletName,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> upsertExpense(ExpenseEntry entry) async {
    final db = await database;
    await db.insert('transactions', {
      'id': entry.id,
      'tx_type': 'expense',
      'title': entry.title,
      'category': entry.category,
      'amount': roundCurrency(entry.amount),
      'occurred_on': entry.date.toIso8601String(),
      'month_key': monthKeyFor(entry.date),
      'wallet_id': entry.walletId,
      'wallet_name': entry.walletName,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteTransaction(String id, {String? txType}) async {
    final db = await database;
    if (txType != null) {
      await db.delete(
        'transactions',
        where: 'id = ? AND tx_type = ?',
        whereArgs: [id, txType],
      );
    } else {
      await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
    }
  }

  // ---------------------------------------------------------------------------
  // Wallets
  // ---------------------------------------------------------------------------

  Future<List<WalletAccount>> fetchWallets() async {
    final db = await database;
    final rows = await db.query(
      'wallets',
      orderBy: 'is_primary DESC, created_at ASC',
    );
    return rows.map((row) {
      return WalletAccount.fromJson({
        ...row,
        'is_primary': (row['is_primary'] as int? ?? 0) == 1,
        'pendingSync': (row['pending_sync'] as int? ?? 0) == 1,
      });
    }).toList();
  }

  Future<void> upsertWallet(WalletAccount wallet) async {
    final db = await database;
    await db.insert('wallets', {
      'id': wallet.id,
      'user_id': wallet.userId ?? localUserId,
      'name': wallet.name.trim(),
      'wallet_type': wallet.type.dbValue,
      'opening_balance': roundCurrency(wallet.openingBalance),
      'current_balance': roundCurrency(wallet.currentBalance),
      'currency': wallet.currency,
      'is_primary': wallet.isPrimary ? 1 : 0,
      'created_at': wallet.createdAt.toIso8601String(),
      'updated_at': wallet.updatedAt.toIso8601String(),
      'pending_sync': wallet.pendingSync ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteWallet(String walletId) async {
    final db = await database;
    await db.delete('wallets', where: 'id = ?', whereArgs: [walletId]);
  }

  // ---------------------------------------------------------------------------
  // Budgets
  // ---------------------------------------------------------------------------

  Future<List<MonthlyBudget>> fetchBudgets() async {
    final db = await database;
    final rows = await db.query('budgets', orderBy: 'month_key DESC');
    return rows.map((row) {
      return MonthlyBudget.fromJson({
        ...row,
        'pendingSync': (row['pending_sync'] as int? ?? 0) == 1,
      });
    }).toList();
  }

  Future<void> upsertBudget(MonthlyBudget budget) async {
    final db = await database;
    await db.insert('budgets', {
      'id': budget.id,
      'user_id': budget.userId ?? localUserId,
      'month_key': budget.monthKey,
      'category': budget.category,
      'monthly_income_target': roundCurrency(budget.monthlyIncomeTarget),
      'monthly_budget_limit': roundCurrency(budget.monthlyBudgetLimit),
      'currency': budget.currency,
      'created_at': budget.createdAt.toIso8601String(),
      'updated_at': budget.updatedAt.toIso8601String(),
      'pending_sync': budget.pendingSync ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---------------------------------------------------------------------------
  // Savings Goals & Contributions
  // ---------------------------------------------------------------------------

  Future<List<SavingsGoal>> fetchSavingsGoals() async {
    final db = await database;
    final rows = await db.query('savings_goals', orderBy: 'created_at ASC');
    return rows.map((row) {
      return SavingsGoal.fromJson({
        ...row,
        'pendingSync': (row['pending_sync'] as int? ?? 0) == 1,
      });
    }).toList();
  }

  Future<void> upsertSavingsGoal(SavingsGoal goal) async {
    final db = await database;
    await db.insert('savings_goals', {
      'id': goal.id,
      'user_id': goal.userId ?? localUserId,
      'title': goal.title.trim(),
      'target_amount': roundCurrency(goal.targetAmount),
      'current_amount': roundCurrency(goal.currentAmount),
      'target_date': goal.targetDate != null
          ? '${goal.targetDate!.year.toString().padLeft(4, '0')}-${goal.targetDate!.month.toString().padLeft(2, '0')}-${goal.targetDate!.day.toString().padLeft(2, '0')}'
          : null,
      'currency': goal.currency,
      'created_at': goal.createdAt.toIso8601String(),
      'updated_at': goal.updatedAt.toIso8601String(),
      'pending_sync': goal.pendingSync ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteSavingsGoal(String goalId) async {
    final db = await database;
    await db.delete('savings_goals', where: 'id = ?', whereArgs: [goalId]);
  }

  Future<List<SavingsContribution>> fetchSavingsContributions() async {
    final db = await database;
    final rows = await db.query('savings_contributions', orderBy: 'date DESC');
    return rows.map((row) {
      return SavingsContribution(
        id: row['id']?.toString() ?? '',
        goalId: row['goal_id']?.toString() ?? '',
        amount: roundCurrency((row['amount'] as num?)?.toDouble() ?? 0.0),
        date:
            DateTime.tryParse(row['date']?.toString() ?? '') ?? DateTime.now(),
        walletId: row['wallet_id']?.toString(),
        walletName: row['wallet_name']?.toString(),
        note: row['note']?.toString() ?? '',
      );
    }).toList();
  }

  Future<void> insertSavingsContribution(SavingsContribution contrib) async {
    final db = await database;
    await db.insert('savings_contributions', {
      'id': contrib.id,
      'goal_id': contrib.goalId,
      'amount': roundCurrency(contrib.amount),
      'date': contrib.date.toIso8601String(),
      'wallet_id': contrib.walletId,
      'wallet_name': contrib.walletName,
      'note': contrib.note,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---------------------------------------------------------------------------
  // Borrowed Money & Repayments
  // ---------------------------------------------------------------------------

  Future<List<BorrowedMoneyEntry>> fetchBorrowedEntries() async {
    final db = await database;
    final entryRows = await db.query(
      'borrowed_money',
      orderBy: 'borrowed_date DESC',
    );
    final repaymentRows = await db.query(
      'borrowed_repayments',
      orderBy: 'date DESC',
    );

    final repaymentsByBorrow = <String, List<RepaymentEntry>>{};
    for (final r in repaymentRows) {
      final parentId = r['borrow_id']?.toString() ?? '';
      final rawWalletId = r['wallet_id']?.toString();
      final rawWalletName = r['wallet_name']?.toString();
      final rawExpenseId = r['expense_id']?.toString();
      final rawIdemKey = r['idempotency_key']?.toString();
      repaymentsByBorrow
          .putIfAbsent(parentId, () => [])
          .add(
            RepaymentEntry(
              id: r['id']?.toString() ?? '',
              amount: roundCurrency((r['amount'] as num?)?.toDouble() ?? 0.0),
              date:
                  DateTime.tryParse(r['date']?.toString() ?? '') ??
                  DateTime.now(),
              note: r['note']?.toString() ?? '',
              walletId: rawWalletId != null && rawWalletId.isNotEmpty
                  ? rawWalletId
                  : null,
              walletName: rawWalletName != null && rawWalletName.isNotEmpty
                  ? rawWalletName
                  : null,
              expenseId: rawExpenseId != null && rawExpenseId.isNotEmpty
                  ? rawExpenseId
                  : null,
              idempotencyKey: rawIdemKey != null && rawIdemKey.isNotEmpty
                  ? rawIdemKey
                  : null,
            ),
          );
    }

    return entryRows.map((row) {
      final id = row['id']?.toString() ?? '';
      final rawDue = row['due_date']?.toString() ?? '';
      return BorrowedMoneyEntry(
        id: id,
        personName: row['person_name']?.toString() ?? 'Unknown',
        amount: roundCurrency((row['amount'] as num?)?.toDouble() ?? 0.0),
        borrowedDate:
            DateTime.tryParse(row['borrowed_date']?.toString() ?? '') ??
            DateTime.now(),
        dueDate: rawDue.isNotEmpty ? DateTime.tryParse(rawDue) : null,
        description: row['description']?.toString() ?? '',
        repayments: repaymentsByBorrow[id] ?? const [],
      );
    }).toList();
  }

  Future<void> upsertBorrowedEntry(BorrowedMoneyEntry entry) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('borrowed_money', {
        'id': entry.id,
        'person_name': entry.personName,
        'amount': roundCurrency(entry.amount),
        'borrowed_date': entry.borrowedDate.toIso8601String(),
        'due_date': entry.dueDate?.toIso8601String(),
        'description': entry.description,
        'month_key': entry.monthKey,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.delete(
        'borrowed_repayments',
        where: 'borrow_id = ?',
        whereArgs: [entry.id],
      );
      for (final rep in entry.repayments) {
        await txn.insert('borrowed_repayments', {
          'id': rep.id,
          'borrow_id': entry.id,
          'amount': roundCurrency(rep.amount),
          'date': rep.date.toIso8601String(),
          'note': rep.note,
          'wallet_id': rep.walletId,
          'wallet_name': rep.walletName,
          'expense_id': rep.expenseId,
          'idempotency_key': rep.idempotencyKey,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<
    ({
      BorrowedMoneyEntry updatedEntry,
      ExpenseEntry expense,
      WalletAccount? updatedWallet,
    })
  >
  _applyBorrowedRepaymentInTxn(
    Transaction txn, {
    required String borrowId,
    required RepaymentEntry repayment,
    required ExpenseEntry expense,
    String? walletId,
  }) async {
    final borrowRows = await txn.query(
      'borrowed_money',
      where: 'id = ?',
      whereArgs: [borrowId],
      limit: 1,
    );
    if (borrowRows.isEmpty) {
      throw StateError('Borrowed record not found.');
    }
    final bRow = borrowRows.first;
    final borrowedAmount = roundCurrency(
      (bRow['amount'] as num?)?.toDouble() ?? 0.0,
    );
    final borrowedDate =
        DateTime.tryParse(bRow['borrowed_date']?.toString() ?? '') ??
        DateTime.now();
    final rawDue = bRow['due_date']?.toString() ?? '';

    final existingRepRows = await txn.query(
      'borrowed_repayments',
      where: 'borrow_id = ?',
      whereArgs: [borrowId],
      orderBy: 'date DESC',
    );

    final existingRepayments = <RepaymentEntry>[];
    double totalRepaid = 0.0;
    for (final r in existingRepRows) {
      final existingId = r['id']?.toString() ?? '';
      final existingIdemKey = r['idempotency_key']?.toString();
      if (existingId == repayment.id ||
          (repayment.idempotencyKey != null &&
              repayment.idempotencyKey!.isNotEmpty &&
              existingIdemKey == repayment.idempotencyKey)) {
        throw StateError('Duplicate repayment request ignored.');
      }
      final amt = roundCurrency((r['amount'] as num?)?.toDouble() ?? 0.0);
      totalRepaid = roundCurrency(totalRepaid + amt);
      final rwId = r['wallet_id']?.toString();
      final rwName = r['wallet_name']?.toString();
      final rExpId = r['expense_id']?.toString();
      existingRepayments.add(
        RepaymentEntry(
          id: existingId,
          amount: amt,
          date:
              DateTime.tryParse(r['date']?.toString() ?? '') ?? DateTime.now(),
          note: r['note']?.toString() ?? '',
          walletId: rwId != null && rwId.isNotEmpty ? rwId : null,
          walletName: rwName != null && rwName.isNotEmpty ? rwName : null,
          expenseId: rExpId != null && rExpId.isNotEmpty ? rExpId : null,
          idempotencyKey: existingIdemKey != null && existingIdemKey.isNotEmpty
              ? existingIdemKey
              : null,
        ),
      );
    }

    final remaining = roundCurrency(borrowedAmount - totalRepaid);
    if (remaining <= 0.009) {
      throw StateError('This borrowed amount is already fully paid.');
    }
    final cleanAmount = roundCurrency(repayment.amount);
    if (cleanAmount <= 0) {
      throw StateError('Repayment amount must be greater than zero.');
    }
    if (cleanAmount > remaining + 0.009) {
      throw StateError(
        'Repayment cannot exceed pending balance (₹${remaining.toStringAsFixed(2)}).',
      );
    }
    final appliedAmount = (cleanAmount - remaining).abs() <= 0.009
        ? remaining
        : cleanAmount;

    WalletAccount? updatedWallet;
    String? resolvedWalletName = repayment.walletName;
    if (walletId != null && walletId.isNotEmpty) {
      final walletRows = await txn.query(
        'wallets',
        where: 'id = ?',
        whereArgs: [walletId],
        limit: 1,
      );
      if (walletRows.isEmpty) {
        throw StateError('Selected wallet/account not found.');
      }
      final wRow = walletRows.first;
      final wallet = WalletAccount.fromJson({
        ...wRow,
        'is_primary': (wRow['is_primary'] as int? ?? 0) == 1,
        'pendingSync': (wRow['pending_sync'] as int? ?? 0) == 1,
      });
      final nextBalance = roundCurrency(wallet.currentBalance - appliedAmount);
      updatedWallet = wallet.copyWith(currentBalance: nextBalance);
      resolvedWalletName =
          (resolvedWalletName != null && resolvedWalletName.trim().isNotEmpty)
          ? resolvedWalletName
          : wallet.name;

      await txn.update(
        'wallets',
        {
          'current_balance': nextBalance,
          'updated_at': updatedWallet.updatedAt.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [walletId],
      );
    }

    final finalRepayment = repayment.copyWith(
      amount: appliedAmount,
      walletId: walletId,
      walletName: resolvedWalletName,
    );
    final finalExpense = ExpenseEntry(
      id: expense.id,
      title: expense.title,
      category: expense.category,
      amount: appliedAmount,
      date: expense.date,
      walletId: walletId,
      walletName: resolvedWalletName,
    );

    await txn.insert('borrowed_repayments', {
      'id': finalRepayment.id,
      'borrow_id': borrowId,
      'amount': roundCurrency(finalRepayment.amount),
      'date': finalRepayment.date.toIso8601String(),
      'note': finalRepayment.note,
      'wallet_id': finalRepayment.walletId,
      'wallet_name': finalRepayment.walletName,
      'expense_id': finalRepayment.expenseId,
      'idempotency_key': finalRepayment.idempotencyKey,
    }, conflictAlgorithm: ConflictAlgorithm.abort);

    await txn.insert('transactions', {
      'id': finalExpense.id,
      'tx_type': 'expense',
      'title': finalExpense.title,
      'category': finalExpense.category,
      'amount': roundCurrency(finalExpense.amount),
      'occurred_on': finalExpense.date.toIso8601String(),
      'month_key': monthKeyFor(finalExpense.date),
      'wallet_id': finalExpense.walletId,
      'wallet_name': finalExpense.walletName,
    }, conflictAlgorithm: ConflictAlgorithm.abort);

    final updatedRepayments = [finalRepayment, ...existingRepayments]
      ..sort((a, b) => b.date.compareTo(a.date));

    final updatedEntry = BorrowedMoneyEntry(
      id: borrowId,
      personName: bRow['person_name']?.toString() ?? 'Unknown',
      amount: borrowedAmount,
      borrowedDate: borrowedDate,
      dueDate: rawDue.isNotEmpty ? DateTime.tryParse(rawDue) : null,
      description: bRow['description']?.toString() ?? '',
      repayments: updatedRepayments,
    );

    return (
      updatedEntry: updatedEntry,
      expense: finalExpense,
      updatedWallet: updatedWallet,
    );
  }

  /// Atomically records a borrowed-money repayment, inserts the corresponding
  /// expense transaction, and deducts [repayment.amount] from [walletId] (if set).
  ///
  /// Any validation failure or SQLite error rolls back all three writes so
  /// borrowed records, transactions, and wallet balances cannot diverge.
  Future<
    ({
      BorrowedMoneyEntry updatedEntry,
      ExpenseEntry expense,
      WalletAccount? updatedWallet,
    })
  >
  recordBorrowedRepaymentAtomic({
    required String borrowId,
    required RepaymentEntry repayment,
    required ExpenseEntry expense,
    String? walletId,
    Future<void> Function()? beforeCommit,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final result = await _applyBorrowedRepaymentInTxn(
        txn,
        borrowId: borrowId,
        repayment: repayment,
        expense: expense,
        walletId: walletId,
      );
      if (beforeCommit != null) {
        await beforeCommit();
      }
      return result;
    });
  }

  /// Atomically records multiple repayments allocated across a person's loans
  /// in a single SQLite transaction.
  Future<
    ({
      List<BorrowedMoneyEntry> updatedEntries,
      List<ExpenseEntry> expenses,
      WalletAccount? updatedWallet,
    })
  >
  recordBorrowedGroupRepaymentAtomic({
    required List<
      ({String borrowId, RepaymentEntry repayment, ExpenseEntry expense})
    >
    allocations,
    String? walletId,
    Future<void> Function()? beforeCommit,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final updatedEntries = <BorrowedMoneyEntry>[];
      final createdExpenses = <ExpenseEntry>[];
      WalletAccount? latestWallet;

      for (final item in allocations) {
        final result = await _applyBorrowedRepaymentInTxn(
          txn,
          borrowId: item.borrowId,
          repayment: item.repayment,
          expense: item.expense,
          walletId: walletId,
        );
        updatedEntries.add(result.updatedEntry);
        createdExpenses.add(result.expense);
        if (result.updatedWallet != null) {
          latestWallet = result.updatedWallet;
        }
      }

      if (beforeCommit != null) {
        await beforeCommit();
      }

      return (
        updatedEntries: updatedEntries,
        expenses: createdExpenses,
        updatedWallet: latestWallet,
      );
    });
  }

  /// Atomically deletes a borrowed-money repayment, removes its linked expense
  /// transaction (if any), and refunds the wallet balance (if any).
  Future<({String? deletedExpenseId, WalletAccount? updatedWallet})?>
  deleteBorrowedRepaymentAtomic({
    required String borrowId,
    required String repaymentId,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'borrowed_repayments',
        where: 'id = ? AND borrow_id = ?',
        whereArgs: [repaymentId, borrowId],
        limit: 1,
      );
      if (rows.isEmpty) return null;

      final row = rows.first;
      final amount = roundCurrency((row['amount'] as num?)?.toDouble() ?? 0.0);
      final walletId = row['wallet_id']?.toString();
      final expenseId = row['expense_id']?.toString();

      await txn.delete(
        'borrowed_repayments',
        where: 'id = ? AND borrow_id = ?',
        whereArgs: [repaymentId, borrowId],
      );

      String? deletedExpenseId;
      if (expenseId != null && expenseId.isNotEmpty) {
        await txn.delete(
          'transactions',
          where: 'id = ? AND tx_type = ?',
          whereArgs: [expenseId, 'expense'],
        );
        deletedExpenseId = expenseId;
      }

      WalletAccount? updatedWallet;
      if (walletId != null && walletId.isNotEmpty && amount > 0) {
        final walletRows = await txn.query(
          'wallets',
          where: 'id = ?',
          whereArgs: [walletId],
          limit: 1,
        );
        if (walletRows.isNotEmpty) {
          final wRow = walletRows.first;
          final wallet = WalletAccount.fromJson({
            ...wRow,
            'is_primary': (wRow['is_primary'] as int? ?? 0) == 1,
            'pendingSync': (wRow['pending_sync'] as int? ?? 0) == 1,
          });
          final nextBalance = roundCurrency(wallet.currentBalance + amount);
          updatedWallet = wallet.copyWith(currentBalance: nextBalance);
          await txn.update(
            'wallets',
            {
              'current_balance': nextBalance,
              'updated_at': updatedWallet.updatedAt.toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [walletId],
          );
        }
      }

      return (deletedExpenseId: deletedExpenseId, updatedWallet: updatedWallet);
    });
  }

  /// Atomically deletes a borrowed loan along with all of its repayment rows,
  /// removes any linked Loan Repayment expense rows from `transactions`, and
  /// refunds the corresponding wallet balances.
  Future<({List<String> deletedExpenseIds, List<WalletAccount> updatedWallets})>
  deleteBorrowedEntryAtomic(String borrowId) async {
    final db = await database;
    return db.transaction((txn) async {
      final repRows = await txn.query(
        'borrowed_repayments',
        where: 'borrow_id = ?',
        whereArgs: [borrowId],
      );

      final deletedExpenseIds = <String>[];
      final refundByWallet = <String, double>{};

      for (final row in repRows) {
        final amount = roundCurrency(
          (row['amount'] as num?)?.toDouble() ?? 0.0,
        );
        final walletId = row['wallet_id']?.toString();
        final expenseId = row['expense_id']?.toString();

        if (expenseId != null && expenseId.isNotEmpty) {
          await txn.delete(
            'transactions',
            where: 'id = ? AND tx_type = ?',
            whereArgs: [expenseId, 'expense'],
          );
          deletedExpenseIds.add(expenseId);
        }

        if (walletId != null && walletId.isNotEmpty && amount > 0) {
          refundByWallet[walletId] = roundCurrency(
            (refundByWallet[walletId] ?? 0.0) + amount,
          );
        }
      }

      final updatedWallets = <WalletAccount>[];
      for (final entry in refundByWallet.entries) {
        final walletRows = await txn.query(
          'wallets',
          where: 'id = ?',
          whereArgs: [entry.key],
          limit: 1,
        );
        if (walletRows.isEmpty) continue;
        final wRow = walletRows.first;
        final wallet = WalletAccount.fromJson({
          ...wRow,
          'is_primary': (wRow['is_primary'] as int? ?? 0) == 1,
          'pendingSync': (wRow['pending_sync'] as int? ?? 0) == 1,
        });
        final nextBalance = roundCurrency(wallet.currentBalance + entry.value);
        final updatedWallet = wallet.copyWith(currentBalance: nextBalance);
        await txn.update(
          'wallets',
          {
            'current_balance': nextBalance,
            'updated_at': updatedWallet.updatedAt.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [entry.key],
        );
        updatedWallets.add(updatedWallet);
      }

      await txn.delete(
        'borrowed_repayments',
        where: 'borrow_id = ?',
        whereArgs: [borrowId],
      );
      await txn.delete(
        'borrowed_money',
        where: 'id = ?',
        whereArgs: [borrowId],
      );

      return (
        deletedExpenseIds: deletedExpenseIds,
        updatedWallets: updatedWallets,
      );
    });
  }

  Future<void> deleteBorrowedEntry(String id) async {
    await deleteBorrowedEntryAtomic(id);
  }

  // ---------------------------------------------------------------------------
  // Money to Receive & Repayments
  // ---------------------------------------------------------------------------

  Future<List<MoneyToReceiveEntry>> fetchMoneyToReceiveEntries() async {
    final db = await database;
    final entryRows = await db.query(
      'money_to_receive',
      orderBy: 'given_date DESC',
    );
    final repaymentRows = await db.query(
      'money_to_receive_repayments',
      orderBy: 'date DESC',
    );

    final repaymentsByReceive = <String, List<ReceivedPaymentEntry>>{};
    for (final r in repaymentRows) {
      final parentId = r['receive_id']?.toString() ?? '';
      final rawIdemKey = r['idempotency_key']?.toString();
      repaymentsByReceive
          .putIfAbsent(parentId, () => [])
          .add(
            ReceivedPaymentEntry(
              id: r['id']?.toString() ?? '',
              amount: roundCurrency((r['amount'] as num?)?.toDouble() ?? 0.0),
              date:
                  DateTime.tryParse(r['date']?.toString() ?? '') ??
                  DateTime.now(),
              note: r['note']?.toString() ?? '',
              idempotencyKey: rawIdemKey != null && rawIdemKey.isNotEmpty
                  ? rawIdemKey
                  : null,
            ),
          );
    }

    return entryRows.map((row) {
      final id = row['id']?.toString() ?? '';
      final rawExpected = row['expected_return_date']?.toString() ?? '';
      return MoneyToReceiveEntry(
        id: id,
        personName: row['person_name']?.toString() ?? 'Unknown',
        amount: roundCurrency((row['amount'] as num?)?.toDouble() ?? 0.0),
        givenDate:
            DateTime.tryParse(row['given_date']?.toString() ?? '') ??
            DateTime.now(),
        expectedReturnDate: rawExpected.isNotEmpty
            ? DateTime.tryParse(rawExpected)
            : null,
        notes: row['notes']?.toString() ?? '',
        repayments: repaymentsByReceive[id] ?? const [],
      );
    }).toList();
  }

  Future<void> upsertMoneyToReceiveEntry(MoneyToReceiveEntry entry) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('money_to_receive', {
        'id': entry.id,
        'person_name': entry.personName,
        'amount': roundCurrency(entry.amount),
        'given_date': entry.givenDate.toIso8601String(),
        'expected_return_date': entry.expectedReturnDate?.toIso8601String(),
        'notes': entry.notes,
        'month_key': entry.monthKey,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.delete(
        'money_to_receive_repayments',
        where: 'receive_id = ?',
        whereArgs: [entry.id],
      );
      for (final rep in entry.repayments) {
        await txn.insert(
          'money_to_receive_repayments',
          {
            'id': rep.id,
            'receive_id': entry.id,
            'amount': roundCurrency(rep.amount),
            'date': rep.date.toIso8601String(),
            'note': rep.note,
            'idempotency_key': rep.idempotencyKey,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> deleteMoneyToReceiveEntry(String id) async {
    final db = await database;
    await db.delete('money_to_receive', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // Recurring Transactions & Reminders
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchRecurringRows() async {
    final db = await database;
    return db.query(
      'recurring_transactions',
      orderBy: 'is_active DESC, next_run_on ASC',
    );
  }

  Future<void> upsertRecurringRow(Map<String, dynamic> row) async {
    final db = await database;
    await db.insert(
      'recurring_transactions',
      row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteRecurringRow(String id) async {
    final db = await database;
    await db.delete('recurring_transactions', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> fetchReminderRows() async {
    final db = await database;
    return db.query('reminders', orderBy: 'is_done ASC, remind_at ASC');
  }

  Future<void> upsertReminderRow(Map<String, dynamic> row) async {
    final db = await database;
    await db.insert(
      'reminders',
      row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteReminderRow(String id) async {
    final db = await database;
    await db.delete('reminders', where: 'id = ?', whereArgs: [id]);
  }
}
