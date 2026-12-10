/// Interaction mode inside the SpeakUp AI Assistant chat panel.
enum AiChatMode {
  coach('coach', 'Speaking coach'),
  mockInterview('mock_interview', 'Mock interview');

  const AiChatMode(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

/// Exception thrown when an AI Assistant request is blocked (e.g. daily free
/// limit reached, timeout, offline, or server error).
class AiChatException implements Exception {
  const AiChatException(
    this.message, {
    this.isLimitReached = false,
    this.isRetryable = true,
  });

  final String message;
  final bool isLimitReached;
  final bool isRetryable;

  @override
  String toString() => message;
}

/// Single message bubble rendered in the AI Assistant chat sheet.
class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.isUser,
    required this.rawText,
    this.tag,
    this.correctedSentence,
    this.explanation,
    this.followUp,
    required this.createdAt,
    this.isFailed = false,
    this.errorText,
  });

  final String id;
  final bool isUser;
  final String rawText;
  final String? tag;
  final String? correctedSentence;
  final String? explanation;
  final String? followUp;
  final DateTime createdAt;
  final bool isFailed;
  final String? errorText;

  AiChatMessage copyWith({
    String? id,
    bool? isUser,
    String? rawText,
    String? tag,
    String? correctedSentence,
    String? explanation,
    String? followUp,
    DateTime? createdAt,
    bool? isFailed,
    String? errorText,
    bool clearError = false,
  }) {
    return AiChatMessage(
      id: id ?? this.id,
      isUser: isUser ?? this.isUser,
      rawText: rawText ?? this.rawText,
      tag: tag ?? this.tag,
      correctedSentence: correctedSentence ?? this.correctedSentence,
      explanation: explanation ?? this.explanation,
      followUp: followUp ?? this.followUp,
      createdAt: createdAt ?? this.createdAt,
      isFailed: isFailed ?? this.isFailed,
      errorText: clearError ? null : (errorText ?? this.errorText),
    );
  }

  /// Flattens message into `{role, content}` history for the Cloud Function.
  Map<String, String> toHistoryEntry() {
    final content = isUser
        ? rawText
        : [
            if (correctedSentence != null && correctedSentence!.isNotEmpty)
              correctedSentence!,
            if (explanation != null && explanation!.isNotEmpty) explanation!,
            if (followUp != null && followUp!.isNotEmpty) followUp!,
          ].join(' ');
    return <String, String>{
      'role': isUser ? 'user' : 'assistant',
      'content': content.isEmpty ? rawText : content,
    };
  }

  Map<String, dynamic> toStorageMap({Object? serverTimestamp}) {
    return <String, dynamic>{
      'id': id,
      'role': isUser ? 'user' : 'assistant',
      'rawText': rawText,
      if (tag != null) 'tag': tag,
      if (correctedSentence != null) 'correctedSentence': correctedSentence,
      if (explanation != null) 'explanation': explanation,
      if (followUp != null) 'followUp': followUp,
      'createdAt': serverTimestamp ?? createdAt.toUtc().toIso8601String(),
    };
  }

  factory AiChatMessage.fromStorageMap(
    Map<String, dynamic> map, {
    String? fallbackId,
  }) {
    final rawRole = (map['role'] as String?) ?? 'user';
    final isUserMsg = rawRole == 'user';
    final rawCreated = map['createdAt'] ?? map['created_at'];
    DateTime parsedAt;
    if (rawCreated is DateTime) {
      parsedAt = rawCreated;
    } else if (rawCreated is String) {
      parsedAt = DateTime.tryParse(rawCreated) ?? DateTime.now();
    } else {
      try {
        parsedAt = (rawCreated as dynamic).toDate() as DateTime;
      } catch (_) {
        parsedAt = DateTime.now();
      }
    }

    return AiChatMessage(
      id: (map['id'] as String?) ?? fallbackId ?? '',
      isUser: isUserMsg,
      rawText: (map['rawText'] as String?) ?? (map['raw_text'] as String?) ?? '',
      tag: map['tag'] as String?,
      correctedSentence: (map['correctedSentence'] as String?) ??
          (map['corrected_sentence'] as String?),
      explanation: map['explanation'] as String?,
      followUp: (map['followUp'] as String?) ?? (map['follow_up'] as String?),
      createdAt: parsedAt,
    );
  }
}

/// Structured response returned by the `aiAssistant` Cloud Function / Edge Function.
class AiAssistantReply {
  const AiAssistantReply({
    required this.tag,
    required this.correctedSentence,
    required this.explanation,
    required this.followUp,
    required this.remainingFreeMessages,
    required this.isPremium,
  });

  final String tag;
  final String correctedSentence;
  final String explanation;
  final String followUp;

  /// Remaining free messages today (`-1` for premium/unlimited users).
  final int remainingFreeMessages;
  final bool isPremium;
}
