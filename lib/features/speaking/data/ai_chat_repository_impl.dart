import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../../core/network/connectivity_service.dart';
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

Map<String, dynamic>? _decodeJsonObject(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is String && raw.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  return null;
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
  return AppErrorClassifier.isTransportException(error);
}

void _debugLogAiError(String source, Object error, [StackTrace? stackTrace]) {
  if (!kDebugMode) return;
  debugPrint('[AiAssistant][$source] type=${error.runtimeType} error=$error');
  if (error is FirebaseFunctionsException) {
    debugPrint(
      '[AiAssistant][$source] firebaseCode=${error.code} '
      'message=${error.message} details=${error.details}',
    );
  } else if (error is FunctionException) {
    debugPrint(
      '[AiAssistant][$source] status=${error.status} '
      'reason=${error.reasonPhrase} details=${error.details}',
    );
  }
  if (stackTrace != null) {
    debugPrint('[AiAssistant][$source] stack:\n$stackTrace');
  }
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
  SupabaseAiChatRepository({
    SupabaseClient? client,
    NetworkStatusService? networkStatus,
  })  : _client = client ?? SupabaseBootstrap.client,
        _networkStatus = networkStatus ?? LiveNetworkStatusService();

  final SupabaseClient _client;
  final NetworkStatusService _networkStatus;

  Future<bool> _hasServerPremium(String uid) async {
    if (uid.isEmpty || uid == 'guest') return false;
    try {
      final profile = await _client
          .from('profiles')
          .select('is_premium')
          .eq('id', uid)
          .maybeSingle();
      if (profile?['is_premium'] == true) return true;
    } on PostgrestException catch (_) {}

    try {
      final paid = await _client
          .from('payment_orders')
          .select('id')
          .eq('uid', uid)
          .eq('status', 'paid')
          .limit(1)
          .maybeSingle();
      return paid != null;
    } on PostgrestException catch (_) {
      return false;
    }
  }

  @override
  Future<int> fetchRemainingFreeMessages({
    required String uid,
    required bool isPremium,
  }) async {
    if (isPremium) return -1;
    if (uid.isEmpty || uid == 'guest') return AiChatRepository.freeDailyLimit;

    if (await _hasServerPremium(uid)) {
      return -1;
    }

    final dateKey = _utcDateKey(DateTime.now());
    try {
      final row = await _client
          .from('ai_usage')
          .select('count')
          .eq('uid', uid)
          .eq('date', dateKey)
          .maybeSingle();
      final used = (row?['count'] as num?)?.toInt() ?? 0;
      return (AiChatRepository.freeDailyLimit - used)
          .clamp(0, AiChatRepository.freeDailyLimit);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205') return AiChatRepository.freeDailyLimit;
      rethrow;
    }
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

      final map = _decodeJsonObject(response.data);
      if (map == null) {
        throw const AiChatException(
          'Received an unexpected response from the AI server. Please try again.',
        );
      }
      if (map['error'] != null) {
        final code = map['code']?.toString() ?? '';
        final isLimit = code == 'limit-reached' || code == 'resource-exhausted';
        final isMissingKey =
            code == 'missing-api-key' || code == 'upstream-auth-error';
        throw AiChatException(
          isMissingKey
              ? 'AI Assistant is not configured on the server yet.'
              : map['error'].toString(),
          isLimitReached: isLimit,
          isRetryable: !isLimit && !isMissingKey,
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
            final detailsMap = _decodeJsonObject(error.details);
            final code = detailsMap?['code']?.toString() ?? '';
            if (code == 'missing-api-key' || code == 'upstream-auth-error') {
              return false;
            }
            return error.status >= 500 || error.status == 0;
          }
          return _isNetworkOrTimeoutError(error);
        },
      );
    } on AiChatException {
      rethrow;
    } on TimeoutException catch (e, st) {
      _debugLogAiError('Supabase.timeout', e, st);
      final isOnline = await _networkStatus.hasInternetConnection();
      if (!isOnline) {
        throw const AiChatException(AppErrorClassifier.offlineRetryMessage);
      }
      throw const AiChatException('The assistant is busy, try again');
    } on FunctionException catch (e, st) {
      _debugLogAiError('Supabase.function', e, st);
      final detailsMap = _decodeJsonObject(e.details);
      final isOnline = await _networkStatus.hasInternetConnection();
      if (!isOnline &&
          (e.status == 0 ||
              (e.details != null && _isNetworkOrTimeoutError(e.details!)) ||
              _isNetworkOrTimeoutError(e))) {
        throw const AiChatException(AppErrorClassifier.offlineRetryMessage);
      }
      final code = detailsMap?['code']?.toString() ?? '';
      if (code == 'missing-api-key' || code == 'upstream-auth-error') {
        throw const AiChatException(
          'AI Assistant is not configured on the server yet.',
          isRetryable: false,
        );
      }
      final isLimit = e.status == 429 &&
          (code == 'limit-reached' || code == 'resource-exhausted');
      if (isLimit) {
        final msg = detailsMap?['error'] != null
            ? detailsMap!['error'].toString()
            : 'Daily limit reached (5/5 free messages). Pay for SpeakUp Plus to unlock unlimited chats.';
        throw AiChatException(msg, isLimitReached: true, isRetryable: false);
      }
      if (e.status == 429 || e.status == 503 || e.status == 504) {
        throw const AiChatException('The assistant is busy, try again');
      }
      if (e.status == 401 || e.status == 403) {
        throw const AiChatException(
          'Please sign in again to chat with the AI Assistant.',
          isRetryable: false,
        );
      }
      throw const AiChatException('Assistant is not available right now');
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: _networkStatus,
        context: 'SupabaseAiChatRepository.sendMessage',
        stackTrace: st,
      );
      if (classified.isOffline) {
        throw const AiChatException(AppErrorClassifier.offlineRetryMessage);
      }
      throw const AiChatException('Assistant is not available right now');
    }
  }
}

/// Production repository calling the `aiAssistant` Firebase Cloud Function and
/// persisting conversation messages in `aiChats/{uid}/messages`.
class FirebaseAiChatRepository implements AiChatRepository {
  FirebaseAiChatRepository({
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
    NetworkStatusService? networkStatus,
  })  : _functions =
            functions ?? FirebaseFunctions.instanceFor(region: 'us-central1'),
        _firestore = firestore ?? FirebaseFirestore.instance,
        _networkStatus = networkStatus ?? LiveNetworkStatusService();

  final FirebaseFunctions _functions;
  final FirebaseFirestore _firestore;
  final NetworkStatusService _networkStatus;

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

  @visibleForTesting
  static AiChatException mapFirebaseFunctionsError({
    required String code,
    String? message,
    Object? details,
    required bool isOnline,
  }) {
    if (code == 'resource-exhausted') {
      final isUpstreamRate =
          details is Map && details['code'] == 'upstream-rate-limit';
      if (isUpstreamRate) {
        return const AiChatException('The assistant is busy, try again');
      }
      return AiChatException(
        message ??
            'Daily limit reached: you have used all 5 free AI messages today. Pay for SpeakUp Plus for unlimited access.',
        isLimitReached: true,
        isRetryable: false,
      );
    }
    if (code == 'unauthenticated') {
      return const AiChatException(
        'Please sign in again to chat with the AI Assistant.',
        isRetryable: false,
      );
    }
    if (code == 'unavailable' || code == 'deadline-exceeded') {
      if (!isOnline) {
        return const AiChatException(AppErrorClassifier.offlineRetryMessage);
      }
      return const AiChatException('The assistant is busy, try again');
    }
    if (code == 'not-found' ||
        code == 'internal' ||
        code == 'failed-precondition') {
      return const AiChatException('Assistant is not available right now');
    }
    return const AiChatException('Assistant is not available right now');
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
    } on TimeoutException catch (e, st) {
      _debugLogAiError('Firebase.timeout', e, st);
      final isOnline = await _networkStatus.hasInternetConnection();
      if (!isOnline) {
        throw const AiChatException(AppErrorClassifier.offlineRetryMessage);
      }
      throw const AiChatException('The assistant is busy, try again');
    } on FirebaseFunctionsException catch (e, st) {
      _debugLogAiError('Firebase.functions', e, st);
      final isOnline =
          (e.code == 'unavailable' || e.code == 'deadline-exceeded')
              ? await _networkStatus.hasInternetConnection()
              : true;
      throw mapFirebaseFunctionsError(
        code: e.code,
        message: e.message,
        details: e.details,
        isOnline: isOnline,
      );
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: _networkStatus,
        context: 'FirebaseAiChatRepository.sendMessage',
        stackTrace: st,
      );
      if (classified.isOffline) {
        throw const AiChatException(AppErrorClassifier.offlineRetryMessage);
      }
      throw const AiChatException('Assistant is not available right now');
    }
  }
}
