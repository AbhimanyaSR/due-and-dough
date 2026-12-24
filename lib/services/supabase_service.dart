import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:todo_app/config/supabase_config.dart';

/// Centralized initialization and access point for Supabase.
///
/// TEMPORARILY DISABLED – LOCAL ONLY MODE
/// Supabase initialization is temporarily disabled in `main.dart` and
/// `SplashScreen` so the app runs completely offline without cloud
/// authentication or remote database access. Keep this service intact for
/// future re-enabling.
class SupabaseService {
  SupabaseService._();

  static final SupabaseService instance = SupabaseService._();

  bool _initialized = false;
  String? _initializationError;

  bool get isConfigured => SupabaseConfig.isConfigured;
  bool get isInitialized => _initialized;
  String? get initializationError => _initializationError;

  SupabaseClient? get clientOrNull =>
      _initialized ? Supabase.instance.client : null;

  SupabaseClient get client {
    if (!_initialized) {
      throw StateError(
        _initializationError ??
            'Supabase is not initialized. Provide SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY via --dart-define.',
      );
    }
    return Supabase.instance.client;
  }

  /// Initializes Supabase once when environment credentials are present.
  /// Safe to call multiple times; never throws when credentials are omitted
  /// so local offline features and tests remain functional.
  Future<bool> initialize({
    String? urlOverride,
    String? publishableKeyOverride,
  }) async {
    if (_initialized) return true;

    final url = (urlOverride ?? SupabaseConfig.supabaseUrl).trim();
    final key =
        (publishableKeyOverride ?? SupabaseConfig.supabasePublishableKey)
            .trim();

    final validationError = SupabaseConfig.validateConfiguration(
      urlOverride: url,
      publishableKeyOverride: key,
    );
    if (validationError != null) {
      _initializationError = validationError;
      if (kDebugMode) {
        debugPrint('[SupabaseService] $validationError');
      }
      return false;
    }

    if (kDebugMode && !SupabaseConfig.isGoogleSignInConfigured) {
      debugPrint(
        '[SupabaseService] GOOGLE_WEB_CLIENT_ID is not set; email authentication is enabled, while Google Sign-In remains disabled until configured.',
      );
    }

    try {
      await Supabase.initialize(
        url: url,
        publishableKey: key,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
        debug: kDebugMode,
      );
      _initialized = true;
      _initializationError = null;
      if (kDebugMode) {
        debugPrint('[SupabaseService] Supabase initialized successfully.');
      }
      return true;
    } catch (e) {
      _initializationError = 'Failed to initialize Supabase: $e';
      return false;
    }
  }
}
