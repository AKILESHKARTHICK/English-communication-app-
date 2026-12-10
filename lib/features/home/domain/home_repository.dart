import '../../test/domain/mcq_test_result.dart';
import 'home_dashboard_models.dart';
import 'streak_service.dart';

/// Outcome returned after evaluating and persisting a lesson quiz attempt.
class LessonQuizCompletionResult {
  const LessonQuizCompletionResult({
    required this.passed,
    required this.alreadyCompleted,
    required this.scorePercentage,
    this.unlockedNextLessonId,
  });

  final bool passed;
  final bool alreadyCompleted;
  final int scorePercentage;
  final String? unlockedNextLessonId;
}

/// Repository contract abstracting Home dashboard persistence (dailyPlans,
/// lesson progress, leaderboard, challenge, and transactional streak updates).
abstract class HomeRepository {
  /// Loads today's [DailyPlan] idempotently for [date] (`Asia/Kolkata`).
  Future<DailyPlan> fetchOrCreateDailyPlan({
    required String uid,
    required DateTime date,
    McqTestResult? latestTest,
    List<LessonUnit>? lessons,
    DailyChallenge? challenge,
    String? userLevel,
    int dailyMinutes = 30,
  });

  /// Persists an updated [DailyPlan].
  Future<void> saveDailyPlan(DailyPlan plan);

  /// Loads ordered [LessonUnit]s with personalized learning path ordering and
  /// sequential unlock state resolved from user progress. Returns `[]` if empty.
  Future<List<LessonUnit>> fetchLessons(
    String uid, {
    String? userLevel,
    List<SectionScore>? sectionScores,
  });

  /// Persists partial lesson unit progress (below full quiz completion).
  Future<void> saveLessonProgress({
    required String uid,
    required LessonUnit unit,
  });

  /// Completes a lesson & its quiz when [scorePercentage] >= 60%, preventing
  /// duplicate completion writes and unlocking [nextLessonId].
  Future<LessonQuizCompletionResult> completeLessonQuiz({
    required String uid,
    required LessonUnit unit,
    required int scorePercentage,
    String? nextLessonId,
  });

  /// Returns today's tough speaking challenge, or `null` if none is published.
  Future<DailyChallenge?> fetchDailyChallenge(DateTime date, {String uid = ''});

  /// Marks today's tough challenge as completed for [uid].
  Future<void> markChallengeCompleted(String challengeId, {String uid = ''});

  /// Returns top 3 weekly leaderboard entries and the student's rank (if any).
  Future<(List<LeaderboardEntry>, int?)> fetchLeaderboardPreview(String uid);

  /// Loads persisted streak count and last completed date.
  Future<(int streak, DateTime? lastCompletedDate)> fetchStreakState({
    required String uid,
    required int fallbackStreak,
  });

  /// Evaluates and persists streak inside a backend transaction using server
  /// `Asia/Kolkata` dates.
  Future<StreakEvaluation> applyStreakTransaction({
    required String uid,
    required DateTime todayIst,
    required bool isPlanFullyComplete,
    int fallbackStreak = 0,
  });

  /// Persists updated streak count and last completed calendar date.
  Future<void> saveStreakState({
    required String uid,
    required int streak,
    required DateTime? lastCompletedDate,
  });
}
