import 'dart:math' as math;

import '../domain/speaking_topic.dart';
import '../domain/speech_answer_evaluator.dart';
import '../domain/speech_scoring_service.dart';

/// Local heuristic implementation of [SpeechScoringService] computing
/// pronunciation/recognition accuracy, fluency (WPM & pauses), grammar,
/// vocabulary, confidence, and filler-word counts from ASR output.
///
/// NOTE: Because `speech_to_text` provides ASR transcript & phrase confidence
/// rather than acoustic phoneme scores, this service measures word accuracy
/// and fluency rather than true phoneme-level pronunciation quality.
class LocalSpeechScoringService implements SpeechScoringService {
  const LocalSpeechScoringService();

  static const Set<String> _fillerWords = <String>{
    'um',
    'uh',
    'uhm',
    'erm',
    'ah',
    'like',
  };

  static final List<RegExp> _grammarErrorPatterns = <RegExp>[
    RegExp(r'\bi is\b', caseSensitive: false),
    RegExp(r'\bshe go\b', caseSensitive: false),
    RegExp(r'\bhe go\b', caseSensitive: false),
    RegExp(r'\bthey was\b', caseSensitive: false),
    RegExp(r'\bwe was\b', caseSensitive: false),
    RegExp(r"\bhe don't\b", caseSensitive: false),
    RegExp(r"\bshe don't\b", caseSensitive: false),
    RegExp(r"\bdidn't went\b", caseSensitive: false),
    RegExp(r'\ba ([aeiou][a-z]+)\b', caseSensitive: false),
  ];

  @override
  Future<SpeechAssessmentResult> scoreSpeech(
    SpeechScoringRequest request,
  ) async {
    final trimmed = request.transcript.trim();
    final safeDuration = request.durationSeconds <= 0 ? 1 : request.durationSeconds;

    if (trimmed.isEmpty) {
      return SpeechAssessmentResult(
        attemptId: 'spk_${DateTime.now().microsecondsSinceEpoch}',
        topicId: request.topicId,
        topicPrompt: request.topicPrompt,
        overallScore: 0,
        pronunciationScore: 0,
        fluencyScore: 0,
        grammarScore: 0,
        vocabularyScore: 0,
        confidenceScore: 0,
        wordsPerMinute: 0,
        pauseCount: request.pauseCount,
        fillerWordCount: 0,
        durationSeconds: request.durationSeconds,
        transcript: '',
        tokens: const <SpeechTranscriptToken>[],
        flaggedWords: const <String>[],
        createdAt: DateTime.now(),
      );
    }

    final rawTokens = trimmed.split(RegExp(r'\s+'));
    var fillerCount = 0;
    final cleanContentWords = <String>[];
    final tokens = <SpeechTranscriptToken>[];
    final flaggedSet = <String>{};

    for (var i = 0; i < rawTokens.length; i++) {
      final raw = rawTokens[i];
      final clean = raw.replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '').toLowerCase();
      final isFiller = clean.isNotEmpty && _fillerWords.contains(clean);
      if (isFiller) {
        fillerCount += 1;
      } else if (clean.isNotEmpty) {
        cleanContentWords.add(clean);
      }

      final wordConf = request.wordConfidences[clean];
      final lowWordConf = wordConf != null && wordConf < 0.72;
      final heuristicHardWord = !isFiller &&
          clean.length >= 8 &&
          request.overallConfidence != null &&
          request.overallConfidence! < 0.85 &&
          flaggedSet.length < 3;

      final isMispronounced = !isFiller &&
          clean.isNotEmpty &&
          (lowWordConf || heuristicHardWord);

      if (isMispronounced) {
        flaggedSet.add(clean);
      }

      tokens.add(
        SpeechTranscriptToken(
          rawText: raw,
          cleanWord: clean,
          isMispronounced: isMispronounced,
          isFiller: isFiller,
        ),
      );
    }

    final evaluation = (request.expectedText != null &&
            request.expectedText!.trim().isNotEmpty)
        ? SpeechAnswerEvaluator.evaluate(
            expectedText: request.expectedText!,
            recognizedText: trimmed,
            durationSeconds: safeDuration,
            pauseCount: request.pauseCount,
          )
        : null;

    final totalWords = rawTokens.length;
    final wpm = evaluation?.wordsPerMinute ?? (totalWords / (safeDuration / 60.0));

    // 1. Fluency: optimal ~105–155 WPM, penalized by pauses & fillers.
    final wpmScore = _scoreWpm(wpm);
    final pausePenalty = math.min(28, request.pauseCount * 5);
    final fillerPenalty = math.min(24, fillerCount * 4);
    final fluencyScore = evaluation?.fluencyScore ??
        (wpmScore - pausePenalty - fillerPenalty).clamp(25, 100);

    // 2. Pronunciation / Recognition accuracy: word comparison when expectedText
    // is given, otherwise recognizer confidence minus flagged ratio.
    final baseConf = ((request.overallConfidence ?? 0.82) * 100).round();
    final flaggedPenalty = totalWords == 0
        ? 0
        : ((flaggedSet.length / totalWords) * 45).round();
    final pronunciationScore = evaluation != null
        ? evaluation.accuracyPercentage
        : (baseConf - flaggedPenalty).clamp(35, 100);

    // 3. Grammar: baseline + length adequacy minus common grammar slips & duplicates.
    var grammarDeductions = 0;
    for (final pattern in _grammarErrorPatterns) {
      grammarDeductions += pattern.allMatches(trimmed).length * 8;
    }
    for (var i = 1; i < cleanContentWords.length; i++) {
      if (cleanContentWords[i] == cleanContentWords[i - 1]) {
        grammarDeductions += 5;
      }
    }
    final lengthBonus = totalWords >= 12 ? 0 : -12;
    final grammarScore = (86 + lengthBonus - grammarDeductions).clamp(30, 100);

    // 4. Vocabulary: lexical diversity + rich word usage.
    final uniqueWords = cleanContentWords.toSet();
    final ttr = cleanContentWords.isEmpty
        ? 0.0
        : uniqueWords.length / cleanContentWords.length;
    final longWords = cleanContentWords.where((w) => w.length >= 6).length;
    final vocabRaw = (48 + (ttr * 38) + math.min(14, longWords * 3)).round();
    final vocabularyScore = vocabRaw.clamp(30, 100);

    // 5. Confidence: steadiness (few fillers/pauses) + speech output volume.
    final fillerRatio = totalWords == 0 ? 0.0 : fillerCount / totalWords;
    final int confRaw = (88 -
            (fillerRatio * 80).round() -
            math.min<int>(20, request.pauseCount * 4) +
            (totalWords >= 15 ? 4 : -8))
        .clamp(30, 100);

    final overallScore = ((pronunciationScore +
                fluencyScore +
                grammarScore +
                vocabularyScore +
                confRaw) /
            5)
        .round()
        .clamp(0, 100);

    return SpeechAssessmentResult(
      attemptId: 'spk_${DateTime.now().microsecondsSinceEpoch}',
      topicId: request.topicId,
      topicPrompt: request.topicPrompt,
      overallScore: overallScore,
      pronunciationScore: pronunciationScore,
      fluencyScore: fluencyScore,
      grammarScore: grammarScore,
      vocabularyScore: vocabularyScore,
      confidenceScore: confRaw,
      wordsPerMinute: double.parse(wpm.toStringAsFixed(1)),
      pauseCount: request.pauseCount,
      fillerWordCount: fillerCount,
      durationSeconds: request.durationSeconds,
      transcript: trimmed,
      tokens: tokens,
      flaggedWords: evaluation != null && evaluation.wordsToPractice.isNotEmpty
          ? evaluation.wordsToPractice
          : flaggedSet.toList(growable: false),
      createdAt: DateTime.now(),
      expectedText: request.expectedText,
      accuracyPercentage: evaluation?.accuracyPercentage,
      perWordResults: evaluation?.wordResults ?? const <WordAlignmentResult>[],
    );
  }

  int _scoreWpm(double wpm) {
    if (wpm <= 0) return 25;
    if (wpm >= 105 && wpm <= 155) return 96;
    if (wpm >= 80 && wpm < 105) {
      return (75 + ((wpm - 80) / 25) * 21).round();
    }
    if (wpm > 155 && wpm <= 190) {
      return (96 - ((wpm - 155) / 35) * 18).round();
    }
    if (wpm < 80) {
      return math.max(35, (wpm / 80 * 75).round());
    }
    return 70;
  }
}
