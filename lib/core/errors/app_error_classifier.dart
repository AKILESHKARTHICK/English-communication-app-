import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../network/connectivity_service.dart';

/// Shared taxonomy for backend and device failures across SpeakUp screens.
///
/// Empty collections (`emptyCollection`) are never treated as network errors.
enum AppErrorKind {
  offline,
  permissionDeniedOrMissingIndex,
  emptyCollection,
  unexpected,
}

/// Structured result produced by [AppErrorClassifier].
class ClassifiedError implements Exception {
  const ClassifiedError({
    required this.kind,
    required this.userMessage,
    required this.debugCode,
    required this.debugMessage,
    required this.rawError,
  });

  final AppErrorKind kind;
  final String userMessage;
  final String debugCode;
  final String debugMessage;
  final Object rawError;

  bool get isOffline => kind == AppErrorKind.offline;

  bool get isRetryable => kind != AppErrorKind.emptyCollection;

  @override
  String toString() => userMessage;
}

/// Central classifier separating:
/// - (a) truly offline errors (requires BOTH `!isOnline` AND a transport/network exception),
/// - (b) permission-denied or missing database index errors,
/// - (c) empty/uninitialized schema states, and
/// - (d) unexpected errors.
abstract final class AppErrorClassifier {
  static const String genericRetryMessage =
      'Something went wrong. Please try again.';
  static const String offlineRetryMessage =
      'No internet connection. Connect to the internet and tap Retry.';

  /// Checks whether [error] looks like a connectivity/transport failure rather
  /// than a permission, validation, or server logic error.
  static bool isTransportException(Object error) {
    if (error is ClassifiedError) return error.isOffline;
    if (error is TimeoutException) return true;
    if (error is FirebaseException) {
      final code = error.code.toLowerCase();
      if (code == 'unavailable' || code == 'deadline-exceeded') {
        return true;
      }
      if (code == 'permission-denied' ||
          code == 'failed-precondition' ||
          code == 'unauthenticated' ||
          code == 'invalid-argument' ||
          code == 'not-found' ||
          code == 'resource-exhausted') {
        return false;
      }
    }
    if (error is FunctionException) {
      if (error.status == 0) return true;
      final detailsText = (error.details ?? '').toString().toLowerCase();
      if (error.status >= 400 && !looksLikeNetworkText(detailsText)) {
        return false;
      }
    }
    if (error is PostgrestException) {
      return false;
    }
    return looksLikeNetworkText(error.toString());
  }

  /// Exposed for transport/repository layers that already caught raw HTTP/SDK errors.
  static bool looksLikeNetworkText(String raw) {
    final lower = raw.toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('connection closed') ||
        lower.contains('timed out') ||
        lower.contains('xmlhttprequest') ||
        lower.contains('failed to fetch') ||
        lower.contains('client is offline');
  }

  /// Synchronously classifies [error] given a known connectivity state [isOnline].
  static ClassifiedError classify(
    Object error, {
    required bool isOnline,
  }) {
    if (error is ClassifiedError) return error;

    final (debugCode, debugMessage) = _extractDebugInfo(error);
    final lowerCode = debugCode.toLowerCase();
    final lowerMsg = debugMessage.toLowerCase();

    // (c) Empty / unseeded schema sentinel (Supabase PostgREST table absent).
    if (error is PostgrestException && error.code == 'PGRST205') {
      return ClassifiedError(
        kind: AppErrorKind.emptyCollection,
        userMessage: '',
        debugCode: debugCode,
        debugMessage: debugMessage,
        rawError: error,
      );
    }

    // (b) Permission denied or missing Firestore/Postgres index.
    if (lowerCode == 'permission-denied' ||
        lowerCode == 'failed-precondition' ||
        lowerCode == '42501' ||
        lowerCode == 'pgrst301' ||
        lowerMsg.contains('permission_denied') ||
        lowerMsg.contains('permission-denied') ||
        lowerMsg.contains('missing or insufficient permissions') ||
        lowerMsg.contains('requires an index') ||
        lowerMsg.contains('create_composite')) {
      return ClassifiedError(
        kind: AppErrorKind.permissionDeniedOrMissingIndex,
        userMessage: genericRetryMessage,
        debugCode: debugCode,
        debugMessage: debugMessage,
        rawError: error,
      );
    }

    // (a) Offline: only when BOTH connectivity check is offline AND the error
    // matches a transport/network failure.
    if (!isOnline && isTransportException(error)) {
      return ClassifiedError(
        kind: AppErrorKind.offline,
        userMessage: offlineRetryMessage,
        debugCode: debugCode,
        debugMessage: debugMessage,
        rawError: error,
      );
    }

    // (d) Unexpected / online server failure.
    return ClassifiedError(
      kind: AppErrorKind.unexpected,
      userMessage: genericRetryMessage,
      debugCode: debugCode,
      debugMessage: debugMessage,
      rawError: error,
    );
  }

  /// Checks live connectivity via [networkStatus] (or [LiveNetworkStatusService]),
  /// classifies [error], and logs full debug diagnostics in debug builds.
  static Future<ClassifiedError> classifyWithConnectivity(
    Object error, {
    NetworkStatusService? networkStatus,
    String context = 'App',
    StackTrace? stackTrace,
  }) async {
    if (error is ClassifiedError) {
      debugLog(context, error, stackTrace: stackTrace);
      return error;
    }
    var isOnline = true;
    try {
      isOnline = await (networkStatus ?? LiveNetworkStatusService())
          .hasInternetConnection();
    } catch (_) {
      isOnline = false;
    }
    final classified = classify(error, isOnline: isOnline);
    debugLog(context, classified, stackTrace: stackTrace);
    return classified;
  }

  /// Prints exception class, code, and message only in debug mode.
  static void debugLog(
    String context,
    ClassifiedError classified, {
    StackTrace? stackTrace,
  }) {
    if (!kDebugMode) return;
    debugPrint(
      '[Error][$context] kind=${classified.kind.name} '
      'type=${classified.rawError.runtimeType} '
      'code=${classified.debugCode} '
      'message=${classified.debugMessage}',
    );
    if (stackTrace != null) {
      debugPrint('[Error][$context] stack:\n$stackTrace');
    }
  }

  /// Logs developer-only instructions (such as `/tools` scripts) in debug mode
  /// so they never appear on user-facing screens.
  static void logDeveloperHint(String message) {
    if (!kDebugMode) return;
    debugPrint('[DevHint] $message');
  }

  static (String code, String message) _extractDebugInfo(Object error) {
    if (error is FirebaseException) {
      return (error.code, error.message ?? error.toString());
    }
    if (error is PostgrestException) {
      return (error.code ?? 'postgrest', error.message);
    }
    if (error is FunctionException) {
      return (
        'http_${error.status}',
        '${error.reasonPhrase ?? ''} ${error.details ?? ''}'.trim(),
      );
    }
    if (error is TimeoutException) {
      return ('timeout', error.message ?? error.toString());
    }
    return (error.runtimeType.toString(), error.toString());
  }
}
