import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/supabase_bootstrap.dart';
import '../domain/speaking_topic.dart';
import '../domain/speech_answer_evaluator.dart';
import '../domain/speech_scoring_service.dart';
import 'local_speech_scoring_service.dart';

/// Server-side [SpeechScoringService] backed by the Supabase Edge Function
/// `speech-score`, with clean fallback to [LocalSpeechScoringService] if the
/// Edge Function is not yet deployed.
class ServerSpeechScoringService implements SpeechScoringService {
  ServerSpeechScoringService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  @override
  Future<SpeechAssessmentResult> scoreSpeech(
    SpeechScoringRequest request,
  ) async {
    final evaluation = (request.expectedText != null &&
            request.expectedText!.trim().isNotEmpty)
        ? SpeechAnswerEvaluator.evaluate(
            expectedText: request.expectedText!,
            recognizedText: request.transcript,
            durationSeconds: request.durationSeconds,
            pauseCount: request.pauseCount,
          )
        : null;

    final client = _client ??
        (SupabaseBootstrap.isInitialized ? SupabaseBootstrap.client : null);
    if (client == null) {
      return const LocalSpeechScoringService().scoreSpeech(request);
    }

    try {
      final response = await client.functions.invoke(
        'speech-score',
        body: <String, dynamic>{
          'mode': 'speech',
          'topicId': request.topicId,
          'topicPrompt': request.topicPrompt,
          'transcript': request.transcript,
          'durationSeconds': request.durationSeconds,
          'pauseCount': request.pauseCount,
          if (request.expectedText != null) 'expectedText': request.expectedText,
          if (request.overallConfidence != null)
            'overallConfidence': request.overallConfidence,
          if (request.wordConfidences.isNotEmpty)
            'wordConfidences': request.wordConfidences,
        },
      );

      final data = response.data;
      if (data is! Map) {
        return const LocalSpeechScoringService().scoreSpeech(request);
      }
      final map = Map<String, dynamic>.from(data);
      if (map['error'] != null) {
        return const LocalSpeechScoringService().scoreSpeech(request);
      }

      final rawTokens = map['tokens'] as List<dynamic>? ?? const <dynamic>[];
      final tokens = rawTokens
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (t) => SpeechTranscriptToken(
              rawText: (t['rawText'] ?? '').toString(),
              cleanWord: (t['cleanWord'] ?? '').toString(),
              isMispronounced: t['isMispronounced'] == true,
              isFiller: t['isFiller'] == true,
            ),
          )
          .toList(growable: false);

      final flagged =
          (map['flaggedWords'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toList(growable: false);

      return SpeechAssessmentResult(
        attemptId: (map['attemptId'] ?? '').toString(),
        topicId: (map['topicId'] ?? request.topicId).toString(),
        topicPrompt: (map['topicPrompt'] ?? request.topicPrompt).toString(),
        overallScore: (map['overallScore'] as num?)?.toInt() ?? 0,
        pronunciationScore: evaluation?.accuracyPercentage ??
            ((map['pronunciationScore'] as num?)?.toInt() ?? 0),
        fluencyScore: evaluation?.fluencyScore ??
            ((map['fluencyScore'] as num?)?.toInt() ?? 0),
        grammarScore: (map['grammarScore'] as num?)?.toInt() ?? 0,
        vocabularyScore: (map['vocabularyScore'] as num?)?.toInt() ?? 0,
        confidenceScore: (map['confidenceScore'] as num?)?.toInt() ?? 0,
        wordsPerMinute: (map['wordsPerMinute'] as num?)?.toDouble() ?? 0,
        pauseCount: (map['pauseCount'] as num?)?.toInt() ?? request.pauseCount,
        fillerWordCount: (map['fillerWordCount'] as num?)?.toInt() ?? 0,
        durationSeconds:
            (map['durationSeconds'] as num?)?.toInt() ?? request.durationSeconds,
        transcript: (map['transcript'] ?? request.transcript).toString(),
        tokens: tokens,
        flaggedWords: evaluation != null && evaluation.wordsToPractice.isNotEmpty
            ? evaluation.wordsToPractice
            : flagged,
        createdAt: DateTime.tryParse((map['createdAt'] ?? '').toString()) ??
            DateTime.now(),
        expectedText: request.expectedText,
        accuracyPercentage: evaluation?.accuracyPercentage,
        perWordResults: evaluation?.wordResults ?? const <WordAlignmentResult>[],
      );
    } catch (_) {
      return const LocalSpeechScoringService().scoreSpeech(request);
    }
  }
}
