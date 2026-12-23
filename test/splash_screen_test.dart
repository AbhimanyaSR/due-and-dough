import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/borrowed_money_controller.dart';
import 'package:todo_app/controllers/finance_controller.dart';
import 'package:todo_app/controllers/money_to_receive_controller.dart';
import 'package:todo_app/controllers/todo_controller.dart';
import 'package:todo_app/screens/home_screen.dart';
import 'package:todo_app/screens/splash_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  int containerCounter = 0;

  Future<GetStorage> createTestStorage() async {
    containerCounter++;
    final name = 'splash_test_container_$containerCounter';
    await GetStorage.init(name);
    final box = GetStorage(name);
    await box.erase();
    return box;
  }

  late GetStorage storage;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('todo_splash_test_');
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
    } catch (_) {
      // Ignore transient Windows file lock from GetStorage flush on exit.
    }
  });

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    storage = await createTestStorage();
  });

  testWidgets(
    'SplashScreen displays Due and Dough branding, exact tagline, loader, and navigates to HomeScreen once',
    (tester) async {
      Get.put(TodoController(storage: storage));
      Get.put(FinanceController(storage: storage));
      Get.put(BorrowedMoneyController(storage: storage));
      Get.put(MoneyToReceiveController(storage: storage));
      final authCtrl = Get.put(AuthController(storage: storage));
      authCtrl.authState.value = AuthGateState.authenticated;

      int initCalls = 0;

      await tester.pumpWidget(
        GetMaterialApp(
          home: SplashScreen(
            splashDuration: const Duration(milliseconds: 2200),
            onInitialize: () async {
              initCalls++;
            },
            nextScreenBuilder: (_) => const HomeScreen(),
          ),
        ),
      );

      // Advance partway through animations
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Due and Dough', findRichText: true), findsOneWidget);
      expect(
        find.text('Your Money. Your Records. Your Control.'),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Verify elements are horizontally centered on screen
      final screenCenterX =
          tester.view.physicalSize.width / tester.view.devicePixelRatio / 2;
      expect(
        tester.getCenter(find.byType(Image)).dx,
        closeTo(screenCenterX, 1.0),
      );
      expect(
        tester.getCenter(find.text('Due and Dough', findRichText: true)).dx,
        closeTo(screenCenterX, 1.0),
      );
      expect(
        tester
            .getCenter(find.text('Your Money. Your Records. Your Control.'))
            .dx,
        closeTo(screenCenterX, 1.0),
      );
      expect(
        tester.getCenter(find.byType(CircularProgressIndicator)).dx,
        closeTo(screenCenterX, 1.0),
      );

      // Verify dual-purple TextSpan styling for "Due " and "and Dough"
      final richText = tester.widget<RichText>(
        find.text('Due and Dough', findRichText: true),
      );
      final spans = <TextSpan>[];
      richText.text.visitChildren((span) {
        if (span is TextSpan && span.text != null) {
          spans.add(span);
        }
        return true;
      });
      expect(spans.length, 2);
      expect(spans[0].text, 'Due ');
      expect(spans[0].style?.color, const Color(0xFF6C4CE0));
      expect(spans[1].text, 'and Dough');
      expect(spans[1].style?.color, const Color(0xFF2D1B69));

      // Not navigated yet before splashDuration elapses
      expect(find.text('My Tasks'), findsNothing);
      expect(initCalls, 1);

      // Complete splash duration and transition to HomeScreen
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      expect(find.text('My Tasks'), findsOneWidget);
      expect(find.text('Tasks'), findsOneWidget);
      expect(find.text('Finance'), findsOneWidget);
      expect(find.text('Borrowed'), findsOneWidget);
      expect(find.text('Receive'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SplashScreen prevents duplicate navigation across rebuilds and disposes cleanly',
    (tester) async {
      int buildsOfNextScreen = 0;
      int initCalls = 0;

      Widget buildSplash() => GetMaterialApp(
        home: SplashScreen(
          splashDuration: const Duration(milliseconds: 2000),
          onInitialize: () async {
            initCalls++;
          },
          nextScreenBuilder: (_) {
            buildsOfNextScreen++;
            return const Scaffold(
              body: Center(child: Text('Destination Home')),
            );
          },
        ),
      );

      await tester.pumpWidget(buildSplash());
      await tester.pump(const Duration(milliseconds: 400));
      // Trigger another build before splash completes
      await tester.pumpWidget(buildSplash());
      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pumpAndSettle();

      expect(initCalls, 1);
      expect(buildsOfNextScreen, 1);
      expect(find.text('Destination Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SplashScreen renders cleanly without overflow on compact and landscape Android viewports',
    (tester) async {
      for (final size in const [
        Size(320, 480),
        Size(360, 780),
        Size(640, 360),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          GetMaterialApp(
            home: SplashScreen(
              splashDuration: const Duration(milliseconds: 2000),
              onInitialize: () async {},
              nextScreenBuilder: (_) => const Scaffold(body: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );
}
