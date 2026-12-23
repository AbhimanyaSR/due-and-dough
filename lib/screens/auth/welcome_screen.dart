import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/screens/auth/login_screen.dart';
import 'package:todo_app/screens/auth/register_screen.dart';
import 'package:todo_app/widgets/auth_widgets.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  AuthController get _authController => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : Get.put(AuthController());

  Future<void> _handleGoogleSignIn() async {
    final auth = _authController;
    final res = await auth.signInWithGoogle();
    if (res.success) {
      auth.navigateForCurrentAuthState();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = _authController;

    return AuthBackgroundScaffold(
      child: Obx(
        () => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const MyLedgerBrandLogo(iconSize: 96, titleSize: 34),
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.08),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Track tasks, cashflow, lent & borrowed records securely in one place.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: MyLedgerTheme.subtitleInk,
                      height: 1.45,
                    ),
                  ),
                  if (auth.errorMessage.value != null) ...[
                    const SizedBox(height: 14),
                    AuthStatusBanner(
                      message: auth.errorMessage.value!,
                      isError: true,
                    ),
                  ],
                  if (!auth.isSupabaseConfigured) ...[
                    const SizedBox(height: 14),
                    AuthStatusBanner(
                      message: auth.configurationErrorMessage,
                      isError: false,
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: auth.isLoading.value
                        ? null
                        : () {
                            auth.clearMessages();
                            Get.to(() => const RegisterScreen());
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: MyLedgerTheme.primaryPurple,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Create Account',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: auth.isLoading.value
                        ? null
                        : () {
                            auth.clearMessages();
                            Get.to(() => const LoginScreen());
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MyLedgerTheme.primaryPurple,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      side: const BorderSide(
                        color: MyLedgerTheme.primaryPurple,
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Login',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'or',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 16),
                  GoogleContinueButton(
                    isLoading: auth.isLoading.value,
                    onPressed: _handleGoogleSignIn,
                  ),
                  if (auth.isLoading.value) ...[
                    const SizedBox(height: 14),
                    const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
