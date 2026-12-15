import 'speech_answer_evaluator.dart';

/// Domain model for an English speaking practice topic.
class SpeakingTopic {
  const SpeakingTopic({
    required this.id,
    required this.title,
    required this.level,
    required this.estimatedMinutes,
    this.targetSeconds = 90,
    this.referenceSentence,
    this.locale = 'All',
  });

  final String id;
  final String title;
  final String level;
  final int estimatedMinutes;
  final int targetSeconds;

  /// Optional expected sentence when practicing exact read-aloud evaluation.
  final String? referenceSentence;

  /// Target English locale (`en-IN`, `en-US`, `en-GB`, or `All`).
  final String locale;

  /// Selects and orders topics according to the learner's English placement
  /// [userLevel] (`Beginner`, `Intermediate`, `Advanced`, `Expert`) and active
  /// regional English [localeCode] (`en-IN`, `en-US`, `en-GB`).
  static List<SpeakingTopic> filterForPlacementAndLocale(
    List<SpeakingTopic> source, {
    String? userLevel,
    String? localeCode,
  }) {
    if (source.isEmpty) return const <SpeakingTopic>[];

    final normalizedLocale = (localeCode ?? '').trim().toLowerCase();
    final localeMatched = normalizedLocale.isEmpty
        ? source
        : source.where((t) {
            final tLoc = t.locale.trim().toLowerCase();
            return tLoc == normalizedLocale || tLoc == 'all' || tLoc.isEmpty;
          }).toList();
    final localePool = localeMatched.isNotEmpty ? localeMatched : source;

    final normalizedLevel = (userLevel ?? '').trim().toLowerCase();
    final hasValidLevel = normalizedLevel.isNotEmpty &&
        normalizedLevel != 'unplaced' &&
        normalizedLevel != 'all';

    List<SpeakingTopic> levelPool = localePool;
    if (hasValidLevel) {
      final exactLevel = localePool
          .where((t) => t.level.trim().toLowerCase() == normalizedLevel)
          .toList();
      if (exactLevel.isNotEmpty) {
        levelPool = exactLevel;
      }
    }

    final sorted = List<SpeakingTopic>.from(levelPool)
      ..sort((a, b) {
        final aExactLocale =
            a.locale.trim().toLowerCase() == normalizedLocale ? 0 : 1;
        final bExactLocale =
            b.locale.trim().toLowerCase() == normalizedLocale ? 0 : 1;
        return aExactLocale.compareTo(bExactLocale);
      });
    return sorted;
  }
}

/// Word-level token inside a scored transcript for highlighting errors.
class SpeechTranscriptToken {
  const SpeechTranscriptToken({
    required this.rawText,
    required this.cleanWord,
    required this.isMispronounced,
    required this.isFiller,
  });

  final String rawText;
  final String cleanWord;
  final bool isMispronounced;
  final bool isFiller;
}

/// Complete speaking assessment output matching the Stitch result layout and
/// Supabase `speech_attempts` / Firestore `speechAttempts` schema.
class SpeechAssessmentResult {
  const SpeechAssessmentResult({
    required this.attemptId,
    required this.topicId,
    required this.topicPrompt,
    required this.overallScore,
    required this.pronunciationScore,
    required this.fluencyScore,
    required this.grammarScore,
    required this.vocabularyScore,
    required this.confidenceScore,
    required this.wordsPerMinute,
    required this.pauseCount,
    required this.fillerWordCount,
    required this.durationSeconds,
    required this.transcript,
    required this.tokens,
    required this.flaggedWords,
    required this.createdAt,
    this.expectedText,
    this.accuracyPercentage,
    this.perWordResults = const <WordAlignmentResult>[],
  });

  final String attemptId;
  final String topicId;
  final String topicPrompt;
  final int overallScore;
  final int pronunciationScore;
  final int fluencyScore;
  final int grammarScore;
  final int vocabularyScore;
  final int confidenceScore;
  final double wordsPerMinute;
  final int pauseCount;
  final int fillerWordCount;
  final int durationSeconds;
  final String transcript;
  final List<SpeechTranscriptToken> tokens;
  final List<String> flaggedWords;
  final DateTime createdAt;

  /// Expected reference text when comparing read-aloud / target answers.
  final String? expectedText;

  /// Word-level accuracy percentage `[0, 100]` when [expectedText] is evaluated.
  final int? accuracyPercentage;

  /// Per-word alignment statuses (`correct`, `wrong`, `missing`, `extra`).
  final List<WordAlignmentResult> perWordResults;

  String get badgeLabel {
    if (overallScore >= 85) return 'Excellent!';
    if (overallScore >= 70) return 'Great effort!';
    if (overallScore >= 50) return 'Keep practicing';
    return 'Good start';
  }

  /// Serializes attempt record for Firestore `"speechAttempts"` collection.
  Map<String, dynamic> toFirestore({
    required String uid,
    Object? serverTimestamp,
  }) {
    return <String, dynamic>{
      'uid': uid,
      'attemptId': attemptId,
      'topicId': topicId,
      'topicPrompt': topicPrompt,
      'expectedText': expectedText ?? '',
      'recognizedText': transcript,
      'score': overallScore,
      if (accuracyPercentage != null) 'accuracyPercentage': accuracyPercentage,
      'perWordResults': perWordResults.map((w) => w.toMap()).toList(),
      'overallScore': overallScore,
      'scores': <String, int>{
        'pronunciation': pronunciationScore,
        'fluency': fluencyScore,
        'grammar': grammarScore,
        'vocabulary': vocabularyScore,
        'confidence': confidenceScore,
      },
      'wordsPerMinute': wordsPerMinute,
      'pauseCount': pauseCount,
      'fillerWordCount': fillerWordCount,
      'durationSeconds': durationSeconds,
      'transcript': transcript,
      'flaggedWords': flaggedWords,
      'createdAt': serverTimestamp ?? createdAt.toIso8601String(),
    };
  }
}
