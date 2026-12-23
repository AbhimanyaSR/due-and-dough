import 'package:flutter_test/flutter_test.dart';
import 'package:todo_app/config/supabase_config.dart';
import 'package:todo_app/services/supabase_service.dart';

void main() {
  group('SupabaseConfig validation', () {
    test(
      'reports missing SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY clearly',
      () {
        final err = SupabaseConfig.validateConfiguration(
          urlOverride: '',
          publishableKeyOverride: '',
        );

        expect(err, isNotNull);
        expect(err, contains('SUPABASE_URL'));
        expect(err, contains('SUPABASE_PUBLISHABLE_KEY'));
        expect(err, contains('config/supabase.local.json'));
        expect(err, contains('Offline features remain available'));
      },
    );

    test('detects template placeholders as unconfigured', () {
      final err = SupabaseConfig.validateConfiguration(
        urlOverride: 'https://YOUR_PROJECT_REF.supabase.co',
        publishableKeyOverride: 'YOUR_SUPABASE_PUBLISHABLE_KEY',
      );

      expect(err, isNotNull);
      expect(err, contains('still using template placeholders'));
      expect(err, contains('SUPABASE_URL'));
      expect(err, contains('SUPABASE_PUBLISHABLE_KEY'));
      expect(
        SupabaseConfig.isPlaceholderValue(
          'YOUR_WEB_CLIENT_ID.apps.googleusercontent.com',
        ),
        isTrue,
      );
      expect(
        SupabaseConfig.isPlaceholderValue('sb_publishable_real_YOUR_key'),
        isFalse,
      );
    });

    test('rejects malformed SUPABASE_URL without scheme or host', () {
      final err = SupabaseConfig.validateConfiguration(
        urlOverride: 'not-a-valid-url',
        publishableKeyOverride: 'sb_publishable_valid_key',
      );

      expect(err, isNotNull);
      expect(err, contains('Invalid SUPABASE_URL'));
    });

    test('accepts valid HTTPS Supabase URL and publishable key', () {
      final err = SupabaseConfig.validateConfiguration(
        urlOverride: 'https://exampleproject.supabase.co',
        publishableKeyOverride: 'sb_publishable_example_key_12345',
      );

      expect(err, isNull);
    });

    test('defaults AUTH_REDIRECT_URL when not overridden', () {
      expect(SupabaseConfig.authRedirectUrl, isNotEmpty);
    });

    test(
      'reads compile-time --dart-define values when expectation flag is set',
      () {
        const expectConfigured = bool.fromEnvironment('EXPECT_CONFIGURED');
        if (!expectConfigured) return;

        expect(SupabaseConfig.supabaseUrl, 'https://demo.supabase.co');
        expect(
          SupabaseConfig.supabasePublishableKey,
          'sb_publishable_demo_key',
        );
        expect(
          SupabaseConfig.googleWebClientId,
          'demo.apps.googleusercontent.com',
        );
        expect(
          SupabaseConfig.authRedirectUrl,
          'com.example.todoapp://login-callback',
        );
        expect(SupabaseConfig.isConfigured, isTrue);
        expect(SupabaseConfig.isGoogleSignInConfigured, isTrue);
      },
    );

    test('reads values from --dart-define-from-file JSON when enabled', () {
      const expectExample = bool.fromEnvironment('EXPECT_EXAMPLE_FILE');
      if (!expectExample) return;

      expect(
        SupabaseConfig.supabaseUrl,
        'https://YOUR_PROJECT_REF.supabase.co',
      );
      expect(
        SupabaseConfig.supabasePublishableKey,
        'YOUR_SUPABASE_PUBLISHABLE_KEY',
      );
      expect(
        SupabaseConfig.googleWebClientId,
        'YOUR_WEB_CLIENT_ID.apps.googleusercontent.com',
      );
      expect(
        SupabaseConfig.authRedirectUrl,
        'com.example.todoapp://login-callback',
      );
      expect(SupabaseConfig.isConfigured, isFalse);
    });
  });

  group('SupabaseService offline-safe startup', () {
    test(
      'initialize returns false and sets clear error when credentials missing',
      () async {
        final ok = await SupabaseService.instance.initialize(
          urlOverride: '',
          publishableKeyOverride: '',
        );

        expect(ok, isFalse);
        expect(SupabaseService.instance.isInitialized, isFalse);
        expect(SupabaseService.instance.initializationError, isNotNull);
        expect(
          SupabaseService.instance.initializationError,
          contains('SUPABASE_URL'),
        );
        expect(
          SupabaseService.instance.initializationError,
          contains('SUPABASE_PUBLISHABLE_KEY'),
        );
      },
    );
  });
}
