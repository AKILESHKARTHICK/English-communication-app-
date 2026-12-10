import 'dart:math' as math;

import '../../../core/supabase/supabase_bootstrap.dart';
import '../../speaking/domain/speech_answer_evaluator.dart';
import '../../speaking/domain/speech_scoring_service.dart';
import 'pronounce_models.dart';

/// Scores single-word live recordings (`0–100`) by reusing [SpeechScoringService]
/// and combining it with target-word phonetic/string accuracy.
class PronounceWordScorer {
  const PronounceWordScorer(this._speechScoringService);

  final SpeechScoringService _speechScoringService;

  Future<int> scoreWordAttempt({
    required PronounceWord target,
    required String transcript,
    required int durationMs,
    double? confidence,
  }) async {
    final cleanedTranscript = transcript.trim().toLowerCase();
    if (cleanedTranscript.isEmpty) {
      return 0;
    }

    if (SupabaseBootstrap.isInitialized) {
      final response = await SupabaseBootstrap.client.functions.invoke(
        'speech-score',
        body: <String, dynamic>{
          'mode': 'pronounce_word',
          'targetWord': target.word,
          'transcript': transcript,
          'durationSeconds': math.max(1, (durationMs / 1000).round()),
          'overallConfidence': ?confidence,
        },
      );
      final data = response.data;
      if (data is Map && data['wordScore'] is num) {
        return (data['wordScore'] as num).toInt().clamp(0, 100);
      }
    }

    final assessment = await _speechScoringService.scoreSpeech(
      SpeechScoringRequest(
        topicId: 'pnc_${target.id}',
        topicPrompt: target.word,
        transcript: transcript,
        durationSeconds: math.max(1, (durationMs / 1000).round()),
        pauseCount: 0,
        overallConfidence: confidence,
      ),
    );

    final acceptedVariant = SpeechAnswerEvaluator.isSingleWordAccepted(
      expectedWord: target.word,
      recognizedText: transcript,
    );
    final matchScore = acceptedVariant
        ? 1.0
        : _bestTokenSimilarity(
            target.word.toLowerCase(),
            cleanedTranscript,
          );

    if (matchScore < 0.35) {
      // Clear mismatch — cap well below passing so saying unrelated words
      // cannot game the leaderboard.
      return (matchScore * 50 + assessment.confidenceScore * 0.12)
          .round()
          .clamp(0, 28);
    }

    final blended =
        matchScore * 68 +
        assessment.pronunciationScore * 0.17 +
        assessment.confidenceScore * 0.15;

    return blended.round().clamp(0, 100);
  }

  double _bestTokenSimilarity(String target, String transcript) {
    final tokens = transcript
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    if (tokens.isEmpty) return 0;

    var best = 0.0;
    for (final token in tokens) {
      best = math.max(best, _similarity(target, token));
    }
    // Also check collapsed multi-word split (e.g. "entrep reneur").
    final joined = tokens.join();
    best = math.max(best, _similarity(target, joined));
    return best;
  }

  double _similarity(String a, String b) {
    if (a == b) return 1.0;
    final maxLen = math.max(a.length, b.length);
    if (maxLen == 0) return 1.0;
    final dist = _levenshtein(a, b);
    return (1.0 - (dist / maxLen)).clamp(0.0, 1.0);
  }

  int _levenshtein(String s, String t) {
    final m = s.length;
    final n = t.length;
    final prev = List<int>.generate(n + 1, (j) => j);
    final curr = List<int>.filled(n + 1, 0);

    for (var i = 1; i <= m; i++) {
      curr[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = s[i - 1] == t[j - 1] ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      for (var j = 0; j <= n; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[n];
  }
}
