/// Environment-based configuration for Supabase and Google Sign-In.
///
/// Values are supplied at compile time via `--dart-define` or
/// `--dart-define-from-file=config/supabase.local.json`:
/// - `SUPABASE_URL`
/// - `SUPABASE_PUBLISHABLE_KEY` (or `SUPABASE_ANON_KEY`)
/// - `GOOGLE_WEB_CLIENT_ID` (Web OAuth Client ID used as `serverClientId` on Android/iOS)
/// - `GOOGLE_ANDROID_CLIENT_ID` (optional client ID override)
/// - `GOOGLE_IOS_CLIENT_ID` (optional iOS client ID)
/// - `AUTH_REDIRECT_URL` (defaults to `com.example.todoapp://login-callback`)
///
/// Never place a Supabase `service_role` key or Google client secret here.
class SupabaseConfig {
  const SupabaseConfig._();

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String _publishableKeyPrimary = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  static const String _publishableKeyFallback = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static String get supabasePublishableKey {
    final primary = _publishableKeyPrimary.trim();
    if (primary.isNotEmpty && !isPlaceholderValue(primary)) {
      return primary;
    }
    final fallback = _publishableKeyFallback.trim();
    if (fallback.isNotEmpty) {
      return fallback;
    }
    return primary;
  }

  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  static const String googleAndroidClientId = String.fromEnvironment(
    'GOOGLE_ANDROID_CLIENT_ID',
    defaultValue: '',
  );

  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  static const String authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'com.example.todoapp://login-callback',
  );

  static const String profilePhotosBucket = 'profile-photos';

  /// Returns `true` when [value] matches a known template placeholder.
  static bool isPlaceholderValue(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    final upper = trimmed.toUpperCase();
    return upper.contains('YOUR_PROJECT_REF.SUPABASE.CO') ||
        upper == 'YOUR_PROJECT_REF' ||
        upper == 'YOUR_SUPABASE_PUBLISHABLE_KEY' ||
        upper == 'YOUR_SUPABASE_ANON_KEY' ||
        upper.startsWith('YOUR_WEB_CLIENT_ID') ||
        (trimmed.startsWith('<') && trimmed.endsWith('>'));
  }

  /// Returns `true` when [value] is a non-empty, non-placeholder HTTP(S) URL with a host.
  static bool isValidSupabaseUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || isPlaceholderValue(trimmed)) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  /// Returns `true` when [value] is a non-empty, non-placeholder API key.
  static bool isValidSupabaseKey(String value) {
    final trimmed = value.trim();
    return trimmed.isNotEmpty && !isPlaceholderValue(trimmed);
  }

  /// Validates required Supabase compile-time configuration and returns a
  /// clear actionable error message when invalid/missing, or `null` when valid.
  static String? validateConfiguration({
    String? urlOverride,
    String? publishableKeyOverride,
  }) {
    final url = (urlOverride ?? supabaseUrl).trim();
    final key = (publishableKeyOverride ?? supabasePublishableKey).trim();

    final missing = <String>[];
    final placeholders = <String>[];

    if (url.isEmpty) {
      missing.add('SUPABASE_URL');
    } else if (isPlaceholderValue(url)) {
      placeholders.add('SUPABASE_URL');
    } else if (!isValidSupabaseUrl(url)) {
      return 'Invalid SUPABASE_URL "$url". Provide a valid http(s) URL such as https://<project-ref>.supabase.co in config/supabase.local.json (or via --dart-define-from-file).';
    }

    if (key.isEmpty) {
      missing.add('SUPABASE_PUBLISHABLE_KEY');
    } else if (isPlaceholderValue(key)) {
      placeholders.add('SUPABASE_PUBLISHABLE_KEY');
    }

    if (missing.isNotEmpty || placeholders.isNotEmpty) {
      final details = <String>[
        if (missing.isNotEmpty) 'missing: ${missing.join(', ')}',
        if (placeholders.isNotEmpty)
          'still using template placeholders: ${placeholders.join(', ')}',
      ].join('; ');
      return 'Supabase is not configured ($details). Put your real Project URL and Publishable key in config/supabase.local.json, then fully stop and re-run with --dart-define-from-file=config/supabase.local.json. Offline features remain available.';
    }

    return null;
  }

  static bool get isConfigured => validateConfiguration() == null;

  static bool get isGoogleSignInConfigured =>
      googleWebClientId.trim().isNotEmpty &&
      !isPlaceholderValue(googleWebClientId);
}
