/// Result returned by [StreakService] evaluations.
class StreakEvaluation {
  const StreakEvaluation({
    required this.streak,
    required this.lastCompletedDate,
    this.didIncrement = false,
    this.wasReset = false,
  });

  final int streak;
  final DateTime? lastCompletedDate;
  final bool didIncrement;
  final bool wasReset;
}

/// Pure, testable service governing SpeakUp's daily streak rules:
/// - Streak increases ONLY when the entire daily plan is completed.
/// - Completing the plan multiple times on the same calendar day does not
///   double-increment the streak.
/// - Missing at least one full calendar day resets the streak to 0.
class StreakService {
  const StreakService();

  /// Normalizes a [DateTime] to local midnight (`YYYY-MM-DD`).
  static DateTime dateOnly(DateTime dateTime) {
    return DateTime(dateTime.year, dateTime.month, dateTime.day);
  }

  /// Evaluates whether the student's streak should be reset because one or more
  /// full days were missed before [today].
  StreakEvaluation evaluateOnDayOpen({
    required int currentStreak,
    required DateTime? lastCompletedDate,
    required DateTime today,
  }) {
    final safeStreak = currentStreak < 0 ? 0 : currentStreak;
    if (lastCompletedDate == null) {
      return StreakEvaluation(
        streak: safeStreak,
        lastCompletedDate: null,
      );
    }

    final normalizedToday = dateOnly(today);
    final normalizedLast = dateOnly(lastCompletedDate);
    final daysElapsed = normalizedToday.difference(normalizedLast).inDays;

    if (daysElapsed > 1) {
      return StreakEvaluation(
        streak: 0,
        lastCompletedDate: normalizedLast,
        wasReset: safeStreak > 0,
      );
    }

    return StreakEvaluation(
      streak: safeStreak,
      lastCompletedDate: normalizedLast,
    );
  }

  /// Updates the student's streak when all tasks in today's daily plan are
  /// completed.
  ///
  /// When [isPlanFullyComplete] is `false`, returns the current streak
  /// unchanged without incrementing.
  StreakEvaluation recordPlanCompletion({
    required int currentStreak,
    required DateTime? lastCompletedDate,
    required DateTime today,
    required bool isPlanFullyComplete,
  }) {
    final dayCheck = evaluateOnDayOpen(
      currentStreak: currentStreak,
      lastCompletedDate: lastCompletedDate,
      today: today,
    );

    if (!isPlanFullyComplete) {
      return dayCheck;
    }

    final normalizedToday = dateOnly(today);
    if (lastCompletedDate != null &&
        dateOnly(lastCompletedDate) == normalizedToday) {
      // Already completed today's full plan; preserve current streak.
      return StreakEvaluation(
        streak: dayCheck.streak,
        lastCompletedDate: normalizedToday,
      );
    }

    return StreakEvaluation(
      streak: dayCheck.streak + 1,
      lastCompletedDate: normalizedToday,
      didIncrement: true,
      wasReset: dayCheck.wasReset,
    );
  }
}
