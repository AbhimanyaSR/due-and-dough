import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/widgets/auth_widgets.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final bool recoveryMode;

  const ForgotPasswordScreen({super.key, this.recoveryMode = false});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _newPasswordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  AuthController get _authController => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : Get.put(AuthController());

  @override
  void dispose() {
    _emailCtrl.dispose();
    _newPasswordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendResetLink() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await _authController.sendPasswordReset(_emailCtrl.text.trim());
  }

  Future<void> _updatePassword() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final auth = _authController;
    final ok = await auth.changePassword(_newPasswordCtrl.text);
    if (ok && mounted) {
      auth.navigateForCurrentAuthState();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = _authController;
    final isRecovery = widget.recoveryMode || auth.isPasswordRecovery.value;

    return AuthBackgroundScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(isRecovery ? 'Set New Password' : 'Forgot Password'),
      ),
      child: Obx(() {
        final recovery = widget.recoveryMode || auth.isPasswordRecovery.value;

        return Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.08),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: MyLedgerTheme.softLavender,
                  child: Icon(
                    recovery ? Icons.lock_reset : Icons.mail_lock_outlined,
                    size: 30,
                    color: MyLedgerTheme.primaryPurple,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  recovery ? 'Create New Password' : 'Reset Your Password',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: MyLedgerTheme.darkPurple,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  recovery
                      ? 'Enter a new password for your Due and Dough account.'
                      : 'Enter your registered email address and we will send you a password reset link.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: MyLedgerTheme.subtitleInk,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),
                if (auth.errorMessage.value != null) ...[
                  AuthStatusBanner(
                    message: auth.errorMessage.value!,
                    isError: true,
                  ),
                  const SizedBox(height: 14),
                ],
                if (auth.infoMessage.value != null) ...[
                  AuthStatusBanner(
                    message: auth.infoMessage.value!,
                    isError: false,
                  ),
                  const SizedBox(height: 14),
                ],
                if (!recovery) ...[
                  TextFormField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Email Address *',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final email = v?.trim() ?? '';
                      if (email.isEmpty || !email.contains('@')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: auth.isLoading.value ? null : _sendResetLink,
                    style: FilledButton.styleFrom(
                      backgroundColor: MyLedgerTheme.primaryPurple,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: auth.isLoading.value
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Send Reset Link',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ] else ...[
                  TextFormField(
                    controller: _newPasswordCtrl,
                    obscureText: _obscureNew,
                    decoration: InputDecoration(
                      labelText: 'New Password *',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      helperText: 'Minimum 8 characters',
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureNew = !_obscureNew),
                        icon: Icon(
                          _obscureNew
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (v) => v == null || v.length < 8
                        ? 'Password must be at least 8 characters'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _confirmPasswordCtrl,
                    obscureText: _obscureConfirm,
                    decoration: InputDecoration(
                      labelText: 'Confirm New Password *',
                      prefixIcon: const Icon(Icons.lock_reset_outlined),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureConfirm = !_obscureConfirm),
                        icon: Icon(
                          _obscureConfirm
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (v) => v != _newPasswordCtrl.text
                        ? 'Passwords do not match'
                        : null,
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: auth.isLoading.value ? null : _updatePassword,
                    style: FilledButton.styleFrom(
                      backgroundColor: MyLedgerTheme.primaryPurple,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Update Password',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }),
    );
  }
}
