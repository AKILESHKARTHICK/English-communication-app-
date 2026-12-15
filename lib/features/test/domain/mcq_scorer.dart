import 'mcq_question.dart';
import 'mcq_test_result.dart';

/// Pure scoring and CEFR-friendly level classification logic for MCQ tests.
abstract final class McqScorer {
  /// Maps a score out of 50 to the SpeakUp proficiency tier:
  /// - 0–15: Beginner
  /// - 16–30: Intermediate
  /// - 31–40: Advanced
  /// - 41–50: Expert
  static String levelFor50Score(int score) {
    final safeScore = score.clamp(0, 50);
    if (safeScore <= 15) return 'Beginner';
    if (safeScore <= 30) return 'Intermediate';
    if (safeScore <= 40) return 'Advanced';
    return 'Expert';
  }

  /// Classifies any test score by normalizing against [totalMarks] when
  /// [totalMarks] differs from 50 (e.g., short lesson quizzes).
  static String levelForScore({
    required int earnedMarks,
    required int totalMarks,
  }) {
    if (totalMarks <= 0) return 'Beginner';
    if (totalMarks == 50) return levelFor50Score(earnedMarks);

    final clamped = earnedMarks.clamp(0, totalMarks);
    final normalizedTo50 = ((clamped * 50) / totalMarks).round();
    return levelFor50Score(normalizedTo50);
  }

  /// Evaluates a list of [questions] against [selectedAnswers] (keyed by
  /// question index) and returns a complete [McqTestResult].
  static McqTestResult evaluate({
    required List<McqQuestion> questions,
    required Map<int, int?> selectedAnswers,
    Set<int> timedOutIndices = const <int>{},
    required String title,
    required bool isPlacementTest,
    String? testId,
    String? testType,
    DateTime? completedAt,
  }) {
    var totalEarned = 0;
    var totalPossible = 0;

    final sectionEarned = <McqSection, int>{};
    final sectionTotal = <McqSection, int>{};
    final sectionCorrect = <McqSection, int>{};
    final sectionCount = <McqSection, int>{};
    final attempts = <QuestionAttempt>[];

    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      final chosen = selectedAnswers[i];
      final isCorrect = chosen != null && chosen == q.correctIndex;
      final timedOut = timedOutIndices.contains(i);

      totalPossible += q.marks;
      if (isCorrect) {
        totalEarned += q.marks;
      }

      sectionTotal[q.section] = (sectionTotal[q.section] ?? 0) + q.marks;
      sectionCount[q.section] = (sectionCount[q.section] ?? 0) + 1;
      sectionEarned[q.section] =
          (sectionEarned[q.section] ?? 0) + (isCorrect ? q.marks : 0);
      sectionCorrect[q.section] =
          (sectionCorrect[q.section] ?? 0) + (isCorrect ? 1 : 0);

      attempts.add(
        QuestionAttempt(
          question: q,
          selectedIndex: chosen,
          isCorrect: isCorrect,
          timedOut: timedOut,
        ),
      );
    }

    final sectionScores = <SectionScore>[
      for (final section in McqSection.values)
        if (isPlacementTest || (sectionCount[section] ?? 0) > 0)
          SectionScore(
            section: section,
            earnedMarks: sectionEarned[section] ?? 0,
            totalMarks: sectionTotal[section] ?? 0,
            correctCount: sectionCorrect[section] ?? 0,
            questionCount: sectionCount[section] ?? 0,
          ),
    ];

    final level = levelForScore(
      earnedMarks: totalEarned,
      totalMarks: totalPossible,
    );

    final timestamp = completedAt ?? DateTime.now();

    return McqTestResult(
      testId: testId ?? 'test_${timestamp.microsecondsSinceEpoch}',
      title: title,
      isPlacementTest: isPlacementTest,
      testType: testType ?? (isPlacementTest ? 'placement' : 'quiz'),
      totalEarnedMarks: totalEarned,
      totalPossibleMarks: totalPossible,
      level: level,
      sectionScores: sectionScores,
      attempts: attempts,
      completedAt: timestamp,
    );
  }

  /// Friendly celebration heading matching the Stitch result card.
  static String headlineForLevel(String level) {
    switch (level) {
      case 'Expert':
        return 'Outstanding!';
      case 'Advanced':
        return 'Well done!';
      case 'Intermediate':
        return 'Good progress!';
      default:
        return 'Great start!';
    }
  }
}
