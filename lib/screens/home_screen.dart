import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/screens/borrowed_money_screen.dart';
import 'package:todo_app/screens/finance_screen.dart';
import 'package:todo_app/screens/money_to_receive_screen.dart';
import 'package:todo_app/screens/reports_screen.dart';
import 'package:todo_app/screens/tasks_screen.dart';
import 'package:todo_app/screens/todo_screen.dart';
import 'package:todo_app/widgets/migration_prompt_dialog.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _primaryPurple = Color(0xFF6C4CE0);
  final RxInt _tabIndex = 0.obs;
  bool _checkedMigration = false;

  @override
  void initState() {
    super.initState();
    if (!Get.isRegistered<TodoController>()) {
      Get.put(TodoController());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLocalMigration());
  }

  Future<void> _checkLocalMigration() async {
    if (!mounted || _checkedMigration) return;
    _checkedMigration = true;

    if (!Get.isRegistered<AuthController>()) return;
    final auth = Get.find<AuthController>();
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    // Skip Supabase cloud migration prompt when running offline.
    if (auth.isLocalOnlyMode) return;
    final userId = auth.session.value?.userId;
    if (userId == null) return;

    final migration = Get.isRegistered<MigrationController>()
        ? Get.find<MigrationController>()
        : Get.put(MigrationController(), permanent: true);

    final shouldPrompt = await migration.shouldPromptMigration(userId);
    if (shouldPrompt && mounted) {
      await showLocalDataMigrationDialog(
        context,
        userId: userId,
        migrationController: migration,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => Scaffold(
        floatingActionButton: _tabIndex.value == 0
            ? FloatingActionButton.extended(
                heroTag: 'homeTodoFab',
                backgroundColor: _primaryPurple,
                foregroundColor: Colors.white,
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                icon: const Icon(Icons.add),
                label: const Text(
                  'Add Task',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                onPressed: () => Get.to(() => const TodoScreen(index: null)),
              )
            : null,
        body: IndexedStack(
          index: _tabIndex.value,
          children: [
            const TasksScreen(),
            FinanceScreen(
              onOpenBorrowedTab: () => _tabIndex.value = 2,
              onOpenReceiveTab: () => _tabIndex.value = 3,
            ),
            const BorrowedMoneyScreen(),
            const MoneyToReceiveScreen(),
            ReportsScreen(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tabIndex.value,
          backgroundColor: Colors.white,
          indicatorColor: const Color(0xFFEDE8FA),
          onDestinationSelected: (index) => _tabIndex.value = index,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.check_circle_outline),
              selectedIcon: Icon(Icons.check_circle, color: _primaryPurple),
              label: 'Tasks',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(
                Icons.account_balance_wallet,
                color: _primaryPurple,
              ),
              label: 'Finance',
            ),
            NavigationDestination(
              icon: Icon(Icons.handshake_outlined),
              selectedIcon: Icon(Icons.handshake, color: _primaryPurple),
              label: 'Borrowed',
            ),
            NavigationDestination(
              icon: Icon(Icons.call_received_outlined),
              selectedIcon: Icon(Icons.call_received, color: _primaryPurple),
              label: 'Receive',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(
                Icons.bar_chart_rounded,
                color: _primaryPurple,
              ),
              label: 'Reports',
            ),
          ],
        ),
      ),
    );
  }
}
