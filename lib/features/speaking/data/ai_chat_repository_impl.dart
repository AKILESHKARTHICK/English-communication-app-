import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/supabase_bootstrap.dart';
import '../domain/ai_chat_models.dart';
import '../domain/ai_chat_repository.dart';

String _utcDateKey(DateTime now) {
  final utc = now.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

const Duration _aiRequestTimeout = Duration(seconds: 20);

List<Map<String, String>> _compactRecentHistory(List<AiChatMessage> history) {
  final valid = history.where((m) => !m.isFailed).toList();
  final start = valid.length > AiChatRepository.maxHistoryMessagesSentToApi
      ? valid.length - AiChatRepository.maxHistoryMessagesSentToApi
      : 0;
  return valid
      .sublist(start)
      .map((m) => m.toHistoryEntry())
      .toList(growable: false);
}

bool _isNetworkOrTimeoutError(Object error) {
  if (error is TimeoutException) return true;
  final lower = error.toString().toLowerCase();
  return lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection refused') ||
      lower.contains('timed out') ||
      lower.contains('xmlhttprequest');
}

/// Runs [operation] with a 20-second timeout and 1 automatic retry for
/// transient network/timeout/server failures (never retrying quota/auth errors).
Future<T> _executeWithTimeoutAndSingleRetry<T>(
  Future<T> Function() operation, {
  required bool Function(Object error) shouldRetry,
}) async {
  try {
    return await operation().timeout(_aiRequestTimeout);
  } catch (firstError) {
    if (!shouldRetry(firstError)) rethrow;
    return operation().timeout(_aiRequestTimeout);
  }
}

/// Production repository calling the Supabase Edge Function `ai-assistant`.
class SupabaseAiChatRepository implements AiChatRepository {
  SupabaseAiChatRepository({SupabaseClient? client})
      : _client = client ?? SupabaseBootstrap.client;

  final SupabaseClient _client;

  @override
  Future<int> fetchRemainingFreeMessages({
    required String uid,
    required bool isPremium,
  }) async {
    if (isPremium) return -1;
    if (uid.isEmpty) return AiChatRepository.freeDailyLimit;

    final dateKey = _utcDateKey(DateTime.now());
    final row = await _client
        .from('ai_usage')
        .select('count')
        .eq('uid', uid)
        .eq('date', dateKey)
        .maybeSingle();
    final used = (row?['count'] as num?)?.toInt() ?? 0;
    return (AiChatRepository.freeDailyLimit - used)
        .clamp(0, AiChatRepository.freeDailyLimit);
  }

  @override
  Future<List<AiChatMessage>> loadRecentMessages({
    required String uid,
    int limit = AiChatRepository.maxPersistedHistoryToLoad,
  }) async {
    if (uid.isEmpty || uid == 'guest') return const <AiChatMessage>[];
    try {
      final rows = await _client
          .from('ai_chat_messages')
          .select()
          .eq('uid', uid)
          .order('created_at', ascending: false)
          .limit(limit);
      return rows
          .map((r) => AiChatMessage.fromStorageMap(r))
          .toList()
          .reversed
          .toList(growable: false);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205') return const <AiChatMessage>[];
      rethrow;
    }
  }

  @override
  Future<void> saveMessage({
    required String uid,
    required AiChatMessage message,
  }) async {
    if (uid.isEmpty || uid == 'guest') return;
    try {
      await _client.from('ai_chat_messages').upsert(<String, dynamic>{
        'id': message.id,
        'uid': uid,
        'role': message.isUser ? 'user' : 'assistant',
        'raw_text': message.rawText,
        if (message.tag != null) 'tag': message.tag,
        if (message.correctedSentence != null)
          'corrected_sentence': message.correctedSentence,
        if (message.explanation != null) 'explanation': message.explanation,
        if (message.followUp != null) 'follow_up': message.followUp,
        'created_at': message.createdAt.toUtc().toIso8601String(),
      });
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205') return;
      rethrow;
    }
  }

  @override
  Future<AiAssistantReply> sendMessage({
    required String uid,
    required String message,
    required String userLevel,
    required AiChatMode mode,
    required bool isPremium,
    required List<AiChatMessage> history,
  }) async {
    final trimmedHistory = _compactRecentHistory(history);

    Future<AiAssistantReply> invokeOnce() async {
      final response = await _client.functions.invoke(
        'ai-assistant',
        body: <String, dynamic>{
          'message': message,
          'level': userLevel,
          'mode': mode.apiValue,
          'history': trimmedHistory,
        },
      );

      final data = response.data;
      if (data is! Map) {
        throw const AiChatException(
          'Received an unexpected response from the AI server. Please try again.',
        );
      }
      final map = Map<String, dynamic>.from(data);
      if (map['error'] != null) {
        final code = map['code']?.toString() ?? '';
        final isLimit = code == 'limit-reached' || code == 'resource-exhausted';
        throw AiChatException(
          map['error'].toString(),
          isLimitReached: isLimit,
          isRetryable: !isLimit,
        );
      }

      return AiAssistantReply(
        tag: (map['tag'] as String?) ?? 'Answer',
        correctedSentence: (map['correctedSentence'] as String?) ?? '',
        explanation: (map['explanation'] as String?) ?? '',
        followUp: (map['followUp'] as String?) ?? '',
        remainingFreeMessages:
            (map['remainingFreeMessages'] as num?)?.toInt() ??
                (isPremium ? -1 : 0),
        isPremium: (map['isPremium'] as bool?) ?? isPremium,
      );
    }

    try {
      return await _executeWithTimeoutAndSingleRetry(
        invokeOnce,
        shouldRetry: (error) {
          if (error is AiChatException) return false;
          if (error is FunctionException) {
            return error.status >= 500 || error.status == 0;
          }
          return _isNetworkOrTimeoutError(error);
        },
      );
    } on AiChatException {
      rethrow;
    } on TimeoutException {
      throw const AiChatException(
        'The request timed out after 20 seconds. Please check your connection and tap Retry.',
      );
    } on FunctionException catch (e) {
      final details = e.details;
      if (e.status == 0 ||
          (details != null && _isNetworkOrTimeoutError(details)) ||
          _isNetworkOrTimeoutError(e)) {
        throw const AiChatException(
          'No internet connection. Connect to the internet and tap Retry.',
        );
      }
      final code =
          details is Map ? (details['code']?.toString() ?? '') : '';
      final isLimit = e.status == 429 &&
          (code == 'limit-reached' || code == 'resource-exhausted');
      if (isLimit) {
        final msg = details is Map && details['error'] != null
            ? details['error'].toString()
            : 'Daily limit reached (3/3 free messages). Upgrade to SpeakUp Plus for unlimited chats.';
        throw AiChatException(msg, isLimitReached: true, isRetryable: false);
      }
      if (e.status == 429) {
        throw const AiChatException(
          'AI service is busy right now. Please wait a moment and tap Retry.',
        );
      }
      if (e.status == 401 || e.status == 403) {
        throw const AiChatException(
          'Please sign in again to chat with the AI Assistant.',
          isRetryable: false,
        );
      }
      if (e.status == 404) {
        throw const AiChatException(
          'AI Assistant function is not deployed yet on Supabase.',
          isRetryable: false,
        );
      }
      final rawReason = e.reasonPhrase?.trim();
      final serverMessage = details is Map && details['error'] != null
          ? details['error'].toString()
          : (rawReason != null && rawReason.isNotEmpty
              ? rawReason
              : 'AI server error (${e.status}). Please tap Retry.');
      throw AiChatException(serverMessage);
    } catch (e) {
      if (_isNetworkOrTimeoutError(e)) {
        throw const AiChatException(
          'No internet connection. Connect to the internet and tap Retry.',
        );
      }
      throw const AiChatException(
        'Could not reach the AI Assistant right now. Please tap Retry.',
      );
    }
  }
}

/// Production repository calling the `aiAssistant` Firebase Cloud Function and
/// persisting conversation messages in `aiChats/{uid}/messages`.
class FirebaseAiChatRepository implements AiChatRepository {
  FirebaseAiChatRepository({
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
  })  : _functions =
            functions ?? FirebaseFunctions.instanceFor(region: 'us-central1'),
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFunctions _functions;
  final FirebaseFirestore _firestore;

  @override
  Future<int> fetchRemainingFreeMessages({
    required String uid,
    required bool isPremium,
  }) async {
    if (isPremium) return -1;
    if (uid.isEmpty) return AiChatRepository.freeDailyLimit;

    final dateKey = _utcDateKey(DateTime.now());
    final snap = await _firestore
        .collection('users')
        .doc(uid)
        .collection('aiUsage')
        .doc(dateKey)
        .get();
    final used = snap.exists ? ((snap.data()?['count'] as num?)?.toInt() ?? 0) : 0;
    return (AiChatRepository.freeDailyLimit - used)
        .clamp(0, AiChatRepository.freeDailyLimit);
  }

  @override
  Future<List<AiChatMessage>> loadRecentMessages({
    required String uid,
    int limit = AiChatRepository.maxPersistedHistoryToLoad,
  }) async {
    if (uid.isEmpty || uid == 'guest') return const <AiChatMessage>[];
    final snap = await _firestore
        .collection('aiChats')
        .doc(uid)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    return snap.docs
        .map(
          (doc) => AiChatMessage.fromStorageMap(doc.data(), fallbackId: doc.id),
        )
        .toList()
        .reversed
        .toList(growable: false);
  }

  @override
  Future<void> saveMessage({
    required String uid,
    required AiChatMessage message,
  }) async {
    if (uid.isEmpty || uid == 'guest') return;
    await _firestore
        .collection('aiChats')
        .doc(uid)
        .collection('messages')
        .doc(message.id)
        .set(
          message.toStorageMap(serverTimestamp: FieldValue.serverTimestamp()),
        );
  }

  @override
  Future<AiAssistantReply> sendMessage({
    required String uid,
    required String message,
    required String userLevel,
    required AiChatMode mode,
    required bool isPremium,
    required List<AiChatMessage> history,
  }) async {
    final trimmedHistory = _compactRecentHistory(history);

    Future<AiAssistantReply> callOnce() async {
      final callable = _functions.httpsCallable(
        'aiAssistant',
        options: HttpsCallableOptions(timeout: _aiRequestTimeout),
      );
      final response = await callable.call<Map<String, dynamic>>(<String, dynamic>{
        'message': message,
        'level': userLevel,
        'mode': mode.apiValue,
        'history': trimmedHistory,
      });

      final data = response.data;
      return AiAssistantReply(
        tag: (data['tag'] as String?) ?? 'Answer',
        correctedSentence: (data['correctedSentence'] as String?) ?? '',
        explanation: (data['explanation'] as String?) ?? '',
        followUp: (data['followUp'] as String?) ?? '',
        remainingFreeMessages:
            (data['remainingFreeMessages'] as num?)?.toInt() ??
                (isPremium ? -1 : 0),
        isPremium: (data['isPremium'] as bool?) ?? isPremium,
      );
    }

    try {
      return await _executeWithTimeoutAndSingleRetry(
        callOnce,
        shouldRetry: (error) {
          if (error is FirebaseFunctionsException) {
            return error.code == 'deadline-exceeded' ||
                error.code == 'unavailable' ||
                error.code == 'internal';
          }
          return _isNetworkOrTimeoutError(error);
        },
      );
    } on TimeoutException {
      throw const AiChatException(
        'Request timed out after 20 seconds. Check your connection and tap Retry.',
      );
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'resource-exhausted') {
        final isUpstreamRate =
            e.details is Map && e.details['code'] == 'upstream-rate-limit';
        if (isUpstreamRate) {
          throw const AiChatException(
            'AI service is busy right now. Please wait a moment and tap Retry.',
          );
        }
        throw AiChatException(
          e.message ??
              'Daily limit reached: you have used all 3 free AI messages today. Upgrade for unlimited access.',
          isLimitReached: true,
          isRetryable: false,
        );
      }
      if (e.code == 'unauthenticated') {
        throw const AiChatException(
          'Please sign in to chat with the AI Assistant.',
          isRetryable: false,
        );
      }
      if (e.code == 'deadline-exceeded') {
        throw const AiChatException(
          'Request timed out after 20 seconds. Please tap Retry.',
        );
      }
      if (e.code == 'unavailable') {
        throw const AiChatException(
          'No internet connection or service unavailable. Please tap Retry.',
        );
      }
      throw AiChatException(
        e.message ?? 'AI Assistant server error. Please tap Retry.',
      );
    } catch (e) {
      if (_isNetworkOrTimeoutError(e)) {
        throw const AiChatException(
          'No internet connection. Connect to the internet and tap Retry.',
        );
      }
      throw const AiChatException(
        'Could not reach AI Assistant. Check your connection and tap Retry.',
      );
    }
  }
}
