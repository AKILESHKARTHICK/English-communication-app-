import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Compile-time Supabase client configuration loaded via `--dart-define-from-file=.env`
/// or explicit `--dart-define` flags.
///
/// Only `SUPABASE_URL` / `SUPABASE_API_URL` and `SUPABASE_PUBLISHABLE_KEY` are
/// read on the client; `SUPABASE_SECRET_KEY` is intentionally never referenced
/// in client Dart code.
abstract final class SupabaseConfig {
  static const String _rawUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _rawApiUrl = String.fromEnvironment('SUPABASE_API_URL');
  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// Normalized project base URL (e.g. `https://<ref>.supabase.co`).
  static String get url {
    final primary = _rawUrl.trim();
    if (primary.isNotEmpty) {
      return _stripRestSuffix(primary);
    }
    final fallback = _rawApiUrl.trim();
    if (fallback.isNotEmpty) {
      return _stripRestSuffix(fallback);
    }
    return '';
  }

  static bool get isConfigured =>
      url.isNotEmpty && publishableKey.trim().isNotEmpty;

  static String _stripRestSuffix(String value) {
    var normalized = value.replaceAll(RegExp(r'/+$'), '');
    if (normalized.endsWith('/rest/v1')) {
      normalized = normalized.substring(0, normalized.length - '/rest/v1'.length);
    }
    return normalized;
  }
}

/// Safe Supabase initializer that skips initialization when Supabase defines
/// are absent or inside a Flutter widget test binding.
abstract final class SupabaseBootstrap {
  static bool _isInitialized = false;

  /// Whether Supabase initialized successfully in the current environment.
  static bool get isInitialized => _isInitialized;

  /// Active [SupabaseClient] when [isInitialized] is `true`.
  static SupabaseClient get client => Supabase.instance.client;

  /// Initializes Supabase if `SUPABASE_URL` (or `SUPABASE_API_URL`) and
  /// `SUPABASE_PUBLISHABLE_KEY` are supplied and we are not running inside a
  /// Flutter widget test binding.
  static Future<bool> initialize() async {
    if (_isInitialized) return true;

    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (isTestBinding || !SupabaseConfig.isConfigured) {
      _isInitialized = false;
      return false;
    }

    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.publishableKey.trim(),
      );
      _isInitialized = true;
      return true;
    } catch (error) {
      debugPrint('Supabase initialization skipped: $error');
      _isInitialized = false;
      return false;
    }
  }
}
