/// General-purpose formatting and helper utilities for SpeakUp.
abstract final class AppUtils {
  /// Returns a time-of-day greeting for the student dashboard.
  static String greetingForHour(int hour) {
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  /// Formats a duration in seconds as `MM:SS` (e.g., `02:05`).
  static String formatDurationSeconds(int totalSeconds) {
    final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
    final minutes = (safeSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (safeSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// Clamps a score percentage to `[0, 100]` and formats it with `%`.
  static String formatScorePercent(num score) {
    final clamped = score.clamp(0, 100).round();
    return '$clamped%';
  }
}
