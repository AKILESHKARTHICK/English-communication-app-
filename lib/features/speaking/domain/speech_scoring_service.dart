import 'speaking_topic.dart';

/// Input payload passed to any [SpeechScoringService] implementation.
class SpeechScoringRequest {
  const SpeechScoringRequest({
    required this.topicId,
    required this.topicPrompt,
    required this.transcript,
    required this.durationSeconds,
    required this.pauseCount,
    this.expectedText,
    this.overallConfidence,
    this.wordConfidences = const <String, double>{},
  });

  final String topicId;
  final String topicPrompt;
  final String transcript;
  final int durationSeconds;
  final int pauseCount;

  /// Optional expected sentence for word-by-word answer comparison.
  final String? expectedText;

  /// Optional overall recognizer confidence `[0.0, 1.0]`.
  final double? overallConfidence;

  /// Optional per-word confidence map `[0.0, 1.0]` supplied by cloud or
  /// pronunciation engines (e.g. Azure Pronunciation Assessment / Google Cloud).
  final Map<String, double> wordConfidences;
}

/// Pluggable speech assessment interface.
///
/// Swap [LocalSpeechScoringService] for an Azure Pronunciation Assessment or
/// Google Cloud Speech-to-Text implementation via `speechScoringServiceProvider`
/// without changing any UI or controller code.
abstract class SpeechScoringService {
  Future<SpeechAssessmentResult> scoreSpeech(SpeechScoringRequest request);
}
