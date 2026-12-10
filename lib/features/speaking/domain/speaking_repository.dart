import 'speaking_topic.dart';

/// Repository for speaking practice prompts and saving scored attempts.
abstract class SpeakingRepository {
  Future<List<SpeakingTopic>> fetchTopics();

  /// Saves a scored speaking attempt to Firestore `"speechAttempts"` (or in
  /// memory when running in mock mode).
  Future<void> saveSpeechAttempt({
    required String uid,
    required SpeechAssessmentResult result,
  });
}
