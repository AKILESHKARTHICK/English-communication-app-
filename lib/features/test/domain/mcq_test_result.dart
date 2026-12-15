import 'mcq_question.dart';

/// Marks breakdown for a single [McqSection] inside a completed test.
class SectionScore {
  const SectionScore({
    required this.section,
    required this.earnedMarks,
    required this.totalMarks,
    required this.correctCount,
    required this.questionCount,
  });

  final McqSection section;
  final int earnedMarks;
  final int totalMarks;
  final int correctCount;
  final int questionCount;
}

/// Per-question attempt record used for Answer Key review and Firestore logging.
class QuestionAttempt {
  const QuestionAttempt({
    required this.question,
    required this.selectedIndex,
    required this.isCorrect,
    this.timedOut = false,
  });

  final McqQuestion question;
  final int? selectedIndex;
  final bool isCorrect;
  final bool timedOut;
}

/// Evaluated summary of a completed placement test or lesson quiz.
class McqTestResult {
  const McqTestResult({
    required this.testId,
    required this.title,
    required this.isPlacementTest,
    this.testType,
    required this.totalEarnedMarks,
    required this.totalPossibleMarks,
    required this.level,
    required this.sectionScores,
    required this.attempts,
    required this.completedAt,
  });

  final String testId;
  final String title;
  final bool isPlacementTest;
  final String? testType;

  /// Canonical persistence type (`'placement'`, `'daily_test'`, or `'quiz'`).
  String get effectiveTestType =>
      testType ?? (isPlacementTest ? 'placement' : 'quiz');
  final int totalEarnedMarks;
  final int totalPossibleMarks;
  final String level;
  final List<SectionScore> sectionScores;
  final List<QuestionAttempt> attempts;
  final DateTime completedAt;

  /// Percentage `[0, 100]` for circular progress ring rendering.
  double get progressRatio => totalPossibleMarks <= 0
      ? 0
      : (totalEarnedMarks / totalPossibleMarks).clamp(0.0, 1.0);

  int get percentage => (progressRatio * 100).round();

  /// Serializes result payload for the Firestore `tests` collection.
  Map<String, dynamic> toFirestore({
    required String uid,
    Object? serverTimestamp,
  }) {
    return <String, dynamic>{
      'uid': uid,
      'testId': testId,
      'title': title,
      'testType': effectiveTestType,
      'score': totalEarnedMarks,
      'totalMarks': totalPossibleMarks,
      'level': level,
      'sectionScores': <String, Map<String, int>>{
        for (final s in sectionScores)
          s.section.key: <String, int>{
            'earned': s.earnedMarks,
            'total': s.totalMarks,
            'correct': s.correctCount,
            'questions': s.questionCount,
          },
      },
      'answers': attempts
          .map(
            (a) => <String, dynamic>{
              'questionId': a.question.id,
              'section': a.question.section.key,
              'question': a.question.question,
              'options': a.question.options,
              'explanation': a.question.explanation,
              'marks': a.question.marks,
              'selectedIndex': a.selectedIndex,
              'correctIndex': a.question.correctIndex,
              'isCorrect': a.isCorrect,
              'timedOut': a.timedOut,
              'marksEarned': a.isCorrect ? a.question.marks : 0,
            },
          )
          .toList(),
      'createdAt': serverTimestamp ?? completedAt.toIso8601String(),
    };
  }
}
