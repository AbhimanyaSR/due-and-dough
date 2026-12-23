import 'package:flutter/material.dart';

class MyLedgerTheme {
  const MyLedgerTheme._();

  static const Color primaryPurple = Color(0xFF6C4CE0);
  static const Color darkPurple = Color(0xFF2D1B69);
  static const Color softLavender = Color(0xFFEDE8FA);
  static const Color bgColor = Color(0xFFF6F4FB);
  static const Color offWhite = Color(0xFFFCFBFF);
  static const Color subtitleInk = Color(0xFF5D5378);
}

class MyLedgerBrandLogo extends StatelessWidget {
  final double iconSize;
  final double titleSize;
  final bool showTagline;

  const MyLedgerBrandLogo({
    super.key,
    this.iconSize = 84,
    this.titleSize = 30,
    this.showTagline = true,
  });

  @override
  Widget build(BuildContext context) {
    final radius = iconSize * 0.25;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: iconSize,
          height: iconSize,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(
                color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.22),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Transform.scale(
              scale: 1.03,
              child: Image.asset(
                'assests/appicon.png',
                width: iconSize,
                height: iconSize,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Due ',
                style: TextStyle(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: MyLedgerTheme.primaryPurple,
                ),
              ),
              TextSpan(
                text: 'and Dough',
                style: TextStyle(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: MyLedgerTheme.darkPurple,
                ),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
        if (showTagline) ...[
          const SizedBox(height: 6),
          const Text(
            'Your Money. Your Records. Your Control.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: MyLedgerTheme.subtitleInk,
            ),
          ),
        ],
      ],
    );
  }
}

class AuthBackgroundScaffold extends StatelessWidget {
  final Widget child;
  final PreferredSizeWidget? appBar;

  const AuthBackgroundScaffold({super.key, required this.child, this.appBar});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: appBar,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              MyLedgerTheme.softLavender,
              MyLedgerTheme.bgColor,
              MyLedgerTheme.offWhite,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthStatusBanner extends StatelessWidget {
  final String message;
  final bool isError;

  const AuthStatusBanner({
    super.key,
    required this.message,
    required this.isError,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isError ? const Color(0xFFFEECEE) : const Color(0xFFEAF7F0);
    final border = isError ? const Color(0xFFF5B7BE) : const Color(0xFFA7DFC0);
    final fg = isError ? const Color(0xFFB42318) : const Color(0xFF067647);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: fg,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: fg, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class GoogleContinueButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool isLoading;
  final String label;

  const GoogleContinueButton({
    super.key,
    required this.onPressed,
    this.isLoading = false,
    this.label = 'Continue with Google',
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: isLoading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: MyLedgerTheme.darkPurple,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        side: BorderSide(
          color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.25),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: MyLedgerTheme.softLavender,
            ),
            child: const Text(
              'G',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: MyLedgerTheme.primaryPurple,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ],
      ),
    );
  }
}
