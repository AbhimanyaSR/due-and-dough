import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/budget_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/recurring_transaction_controller.dart';
import 'package:todo_app/controllers/reminder_controller.dart';
import 'package:todo_app/controllers/savings_goal_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/controllers/wallet_controller.dart';
import 'package:todo_app/services/local_database.dart';
// TEMPORARILY DISABLED IN LOCAL-ONLY MODE:
// import 'package:todo_app/services/supabase_service.dart';

class SplashScreen extends StatefulWidget {
  final Duration splashDuration;
  final Future<void> Function()? onInitialize;
  final WidgetBuilder? nextScreenBuilder;

  const SplashScreen({
    super.key,
    this.splashDuration = const Duration(milliseconds: 2400),
    this.onInitialize,
    this.nextScreenBuilder,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Color _primaryPurple = Color(0xFF6C4CE0);
  static const Color _darkPurple = Color(0xFF2D1B69);
  static const Color _softLavender = Color(0xFFEDE8FA);
  static const Color _midLavender = Color(0xFFF7F4FD);
  static const Color _offWhite = Color(0xFFFCFBFF);
  static const Color _taglineColor = Color(0xFF5D5378);

  late final AnimationController _animController;
  late final Animation<double> _iconFade;
  late final Animation<double> _iconScale;
  late final Animation<double> _titleFade;
  late final Animation<double> _taglineFade;
  late final Animation<Offset> _taglineSlide;
  late final Animation<double> _loaderFade;

  bool _initializationStarted = false;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );

    _iconFade = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOut),
    );
    _iconScale = Tween<double>(begin: 0.86, end: 1.0).animate(
      CurvedAnimation(
        parent: _animController,
        curve: const Interval(0.0, 0.65, curve: Curves.easeOutBack),
      ),
    );
    _titleFade = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.28, 0.78, curve: Curves.easeOut),
    );
    _taglineFade = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.45, 0.95, curve: Curves.easeOut),
    );
    _taglineSlide =
        Tween<Offset>(begin: const Offset(0, 0.18), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _animController,
            curve: const Interval(0.45, 0.95, curve: Curves.easeOutCubic),
          ),
        );
    _loaderFade = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.35, 0.85, curve: Curves.easeIn),
    );

    _animController.forward();
    _startInitializationAndNavigate();
  }

  Future<void> _startInitializationAndNavigate() async {
    if (_initializationStarted) return;
    _initializationStarted = true;

    try {
      await Future.wait<void>([
        Future<void>.delayed(widget.splashDuration),
        _initializeAppServices(),
      ]);
    } finally {
      _navigateToHomeOnce();
    }
  }

  Future<void> _initializeAppServices() async {
    if (widget.onInitialize != null) {
      await widget.onInitialize!();
      return;
    }

    await GetStorage.init();
    // TEMPORARILY DISABLED SUPABASE INITIALIZATION in local-only mode.
    // await SupabaseService.instance.initialize();
    await LocalDatabase.instance.initialize();
    await LocalDatabase.instance.migrateFromGetStorageIfNeeded();
    if (!Get.isRegistered<TodoController>()) {
      Get.put(TodoController());
    }
    if (!Get.isRegistered<FinanceController>()) {
      Get.put(FinanceController());
    }
    if (!Get.isRegistered<BorrowedMoneyController>()) {
      Get.put(BorrowedMoneyController());
    }
    if (!Get.isRegistered<MoneyToReceiveController>()) {
      Get.put(MoneyToReceiveController());
    }
    if (!Get.isRegistered<WalletController>()) {
      Get.put(WalletController(), permanent: true);
    }
    if (!Get.isRegistered<BudgetController>()) {
      Get.put(BudgetController(), permanent: true);
    }
    if (!Get.isRegistered<SavingsGoalController>()) {
      Get.put(SavingsGoalController(), permanent: true);
    }
    if (!Get.isRegistered<RecurringTransactionController>()) {
      Get.put(RecurringTransactionController(), permanent: true);
    }
    if (!Get.isRegistered<ReminderController>()) {
      Get.put(ReminderController(), permanent: true);
    }
    final authController = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : Get.put(AuthController(), permanent: true);
    if (!Get.isRegistered<MigrationController>()) {
      Get.put(MigrationController(), permanent: true);
    }
    await authController.restoreSession();
  }

  void _navigateToHomeOnce() {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;

    if (widget.nextScreenBuilder != null) {
      Get.offAll(
        () => Builder(builder: widget.nextScreenBuilder!),
        transition: Transition.fadeIn,
        duration: const Duration(milliseconds: 350),
      );
      return;
    }

    final authController = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : Get.put(AuthController(), permanent: true);

    Get.offAll(
      authController.destinationScreen,
      transition: Transition.fadeIn,
      duration: const Duration(milliseconds: 350),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final shortestSide = math.min(size.width, size.height);
    final iconSize = (shortestSide * 0.28).clamp(88.0, 124.0);
    final titleSize = (shortestSide * 0.085).clamp(28.0, 36.0);
    final taglineSize = (shortestSide * 0.036).clamp(13.0, 15.5);

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_softLavender, _midLavender, _offWhite],
            stops: [0.0, 0.52, 1.0],
          ),
        ),
        child: Stack(
          children: [
            _DecorativeBackgroundShapes(
              size: size,
              primaryPurple: _primaryPurple,
              darkPurple: _darkPurple,
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                        minHeight: constraints.maxHeight,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 24,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const SizedBox(height: 16),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                FadeTransition(
                                  opacity: _iconFade,
                                  child: ScaleTransition(
                                    scale: _iconScale,
                                    child: _MyLedgerAppIcon(size: iconSize),
                                  ),
                                ),
                                SizedBox(
                                  height: math.max(20.0, iconSize * 0.24),
                                ),
                                FadeTransition(
                                  opacity: _titleFade,
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: 'Due ',
                                          style: TextStyle(
                                            fontSize: titleSize,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.6,
                                            color: _primaryPurple,
                                          ),
                                        ),
                                        TextSpan(
                                          text: 'and Dough',
                                          style: TextStyle(
                                            fontSize: titleSize,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.6,
                                            color: _darkPurple,
                                          ),
                                        ),
                                      ],
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FadeTransition(
                                  opacity: _taglineFade,
                                  child: SlideTransition(
                                    position: _taglineSlide,
                                    child: Text(
                                      'Your Money. Your Records. Your Control.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: taglineSize,
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: 0.2,
                                        color: _taglineColor,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            FadeTransition(
                              opacity: _loaderFade,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.6,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                          _primaryPurple,
                                        ),
                                    backgroundColor: _primaryPurple.withValues(
                                      alpha: 0.16,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DecorativeBackgroundShapes extends StatelessWidget {
  final Size size;
  final Color primaryPurple;
  final Color darkPurple;

  const _DecorativeBackgroundShapes({
    required this.size,
    required this.primaryPurple,
    required this.darkPurple,
  });

  @override
  Widget build(BuildContext context) {
    final topBlobSize = math.max(180.0, size.width * 0.56);
    final bottomBlobSize = math.max(160.0, size.width * 0.50);

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -topBlobSize * 0.28,
            right: -topBlobSize * 0.22,
            child: Container(
              width: topBlobSize,
              height: topBlobSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    primaryPurple.withValues(alpha: 0.14),
                    primaryPurple.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -bottomBlobSize * 0.30,
            left: -bottomBlobSize * 0.24,
            child: Container(
              width: bottomBlobSize,
              height: bottomBlobSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    darkPurple.withValues(alpha: 0.10),
                    darkPurple.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: size.height * 0.18,
            left: size.width * 0.09,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: primaryPurple.withValues(alpha: 0.11),
                  width: 1.5,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: size.height * 0.22,
            right: size.width * 0.11,
            child: Transform.rotate(
              angle: math.pi / 6,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: primaryPurple.withValues(alpha: 0.07),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MyLedgerAppIcon extends StatelessWidget {
  final double size;

  const _MyLedgerAppIcon({required this.size});

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.25;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6C4CE0).withValues(alpha: 0.24),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: const Color(0xFF2D1B69).withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Transform.scale(
          scale: 1.03,
          child: Image.asset(
            'assests/appicon.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}
