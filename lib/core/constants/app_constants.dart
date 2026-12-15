/// Application-wide constants for layout, routes, and branding.
abstract final class AppConstants {
  /// Display name of the application.
  static const String appName = 'SpeakUp';

  /// Subtitle shown in onboarding / profile contexts.
  static const String appTagline = 'English Communication Training for Students';

  /// Default corner radius applied to cards across the app.
  static const double cardRadius = 16.0;

  /// Standard horizontal screen padding.
  static const double screenPadding = 16.0;

  /// Standard spacing increments.
  static const double spacingXs = 4.0;
  static const double spacingSm = 8.0;
  static const double spacingMd = 16.0;
  static const double spacingLg = 24.0;
  static const double spacingXl = 32.0;
}

/// Named route paths and identifiers for `go_router`.
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String verifyEmail = '/verify-email';
  static const String completeProfile = '/complete-profile';
  static const String placementTest = '/placement-test';
  static const String quiz = '/quiz';
  static const String home = '/home';
  static const String speaking = '/speaking';
  static const String test = '/test';
  static const String progress = '/progress';
  static const String profile = '/profile';
  static const String pronounceCompare = '/pronounce-compare';
  static const String pronounceGame = '/pronounce-compare/play';
}

/// Curated registration dropdown and chip options.
abstract final class AuthOptions {
  static const List<String> nativeLanguages = [
    'Hindi',
    'Tamil',
    'Telugu',
    'Bengali',
    'Spanish',
    'Mandarin',
    'Arabic',
    'Portuguese',
    'Other',
  ];

  static const List<String> goals = [
    'Interview',
    'School',
    'General speaking',
  ];

  static const List<int> dailyMinuteChoices = [15, 30, 45];
}
