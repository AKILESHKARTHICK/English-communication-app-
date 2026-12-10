import 'ai_chat_models.dart';

/// Repository contract for the AI Assistant chat feature.
///
/// The client never calls Claude/Gemini directly; production calls go
/// through the `aiAssistant` Firebase Cloud Function or Supabase Edge Function.
abstract class AiChatRepository {
  static const int freeDailyLimit = 3;
  static const int maxPersistedHistoryToLoad = 20;
  static const int maxHistoryMessagesSentToApi = 6;

  /// Returns how many free messages remain today for [uid] (`-1` if premium).
  Future<int> fetchRemainingFreeMessages({
    required String uid,
    required bool isPremium,
  });

  /// Loads up to [limit] recent persisted messages for [uid] (chronological order).
  Future<List<AiChatMessage>> loadRecentMessages({
    required String uid,
    int limit = maxPersistedHistoryToLoad,
  });

  /// Persists a user or assistant message (`aiChats/{uid}/messages` or `ai_chat_messages`).
  Future<void> saveMessage({
    required String uid,
    required AiChatMessage message,
  });

  /// Sends a learner message to the backend assistant and returns a corrected
  /// sentence, learner-friendly explanation, and follow-up question.
  Future<AiAssistantReply> sendMessage({
    required String uid,
    required String message,
    required String userLevel,
    required AiChatMode mode,
    required bool isPremium,
    required List<AiChatMessage> history,
  });
}
