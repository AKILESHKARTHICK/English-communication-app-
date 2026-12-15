import 'mcq_question.dart';
import 'mcq_test_result.dart';

/// Saved mid-test placement progress allowing a student to resume cleanly.
class PlacementDraft {
  const PlacementDraft({
    required this.currentIndex,
    required this.selectedAnswers,
    this.timedOutIndices = const <int>{},
    this.questionIds = const <String>[],
    this.updatedAt,
  });

  final int currentIndex;
  final Map<int, int?> selectedAnswers;
  final Set<int> timedOutIndices;
  final List<String> questionIds;
  final DateTime? updatedAt;
}

/// 30-day placement retake cooldown policy helpers.
abstract final class PlacementCooldown {
  static const int cooldownDays = 30;

  /// Returns remaining cooldown duration from [lastPlacementAt], or [Duration.zero]
  /// if no prior placement exists or 30 days have elapsed.
  static Duration remainingCooldown(
    DateTime? lastPlacementAt, {
    DateTime? now,
  }) {
    if (lastPlacementAt == null) return Duration.zero;
    final current = now ?? DateTime.now();
    final unlockAt = lastPlacementAt.add(const Duration(days: cooldownDays));
    if (!current.isBefore(unlockAt)) return Duration.zero;
    return unlockAt.difference(current);
  }

  /// Remaining whole days (rounded up, minimum 1 when active, 0 when unlocked).
  static int remainingDays(
    DateTime? lastPlacementAt, {
    DateTime? now,
  }) {
    final rem = remainingCooldown(lastPlacementAt, now: now);
    if (rem <= Duration.zero) return 0;
    return (rem.inHours / 24).ceil().clamp(1, cooldownDays);
  }
}

/// Repository contract for loading MCQ questions and persisting test results.
abstract class McqRepository {
  /// Loads the 50-question placement test bank.
  Future<List<McqQuestion>> loadPlacementQuestions();

  /// Loads today's auto-updated 50-question daily assessment bank (IST date).
  Future<List<McqQuestion>> loadDailyTestQuestions(DateTime dateIst);

  /// Returns the user's saved result for today's daily 50-question test, if taken.
  Future<McqTestResult?> fetchDailyTestResult(String uid, DateTime dateIst);

  /// Loads a focused subset of questions for short in-lesson quizzes.
  Future<List<McqQuestion>> loadQuickQuiz({
    required McqSection section,
    int limit = 5,
  });

  /// Persists the completed test result to `"tests"` (with server timestamp)
  /// and updates the user's `"level"` & `"testCompleted"` for placement tests.
  Future<void> saveTestResult({
    required String uid,
    required McqTestResult result,
  });

  /// Returns the student's most recent test result for weak-section planning.
  Future<McqTestResult?> fetchLatestTestResult(String uid);

  /// Returns the student's latest completed placement test result.
  Future<McqTestResult?> fetchLatestPlacementResult(String uid);

  /// Loads mid-test placement progress if the user exited before finishing.
  Future<PlacementDraft?> loadPlacementDraft(String uid);

  /// Persists mid-test placement progress so the user can resume on the same question.
  Future<void> savePlacementDraft({
    required String uid,
    required PlacementDraft draft,
  });

  /// Clears saved mid-test placement progress after submission.
  Future<void> clearPlacementDraft(String uid);

  /// Returns the timestamp of the user's most recent completed placement test.
  Future<DateTime?> fetchLastPlacementDate(String uid);
}
