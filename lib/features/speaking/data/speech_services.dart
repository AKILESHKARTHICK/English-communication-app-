import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../domain/speech_recognition_service.dart';

/// Status of microphone permission requested before speech recording.
enum MicPermissionOutcome {
  granted,
  denied,
  permanentlyDenied,
}

/// Abstract microphone permission service so UI & controller can be tested.
abstract class MicPermissionService {
  Future<MicPermissionOutcome> checkStatus();
  Future<MicPermissionOutcome> requestPermission();
  Future<bool> openSettings();
}

/// Abstract on-device speech-to-text wrapper.
///
/// NOTE: On-device `speech_to_text` provides ASR transcript + phrase confidence
/// (what the engine understood), not true phoneme-level acoustic scoring.
abstract class SpeechRecognizerClient {
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMessage) onError,
  });

  Future<void> startListening({
    required void Function(String transcript, double? confidence, bool isFinal)
        onResult,
    required void Function(double soundLevel) onSoundLevel,
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
    Duration silenceTimeout = const Duration(seconds: 8),
    Duration maxDuration = const Duration(seconds: 90),
  });

  Future<void> stopListening();
  Future<void> cancelListening();
}

/// Abstract text-to-speech playback wrapper for pronunciation help.
abstract class PronunciationTtsClient {
  Future<void> speak(
    String text, {
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
  });
  Future<void> stop();
  Future<void> dispose();
}

/// Real `permission_handler` implementation for Android & iOS microphone access.
class DeviceMicPermissionService implements MicPermissionService {
  @override
  Future<MicPermissionOutcome> checkStatus() async {
    if (kIsWeb) return MicPermissionOutcome.granted;
    final status = await Permission.microphone.status;
    return _mapStatus(status);
  }

  @override
  Future<MicPermissionOutcome> requestPermission() async {
    if (kIsWeb) return MicPermissionOutcome.granted;
    final status = await Permission.microphone.request();
    return _mapStatus(status);
  }

  @override
  Future<bool> openSettings() async {
    if (kIsWeb) return false;
    return openAppSettings();
  }

  MicPermissionOutcome _mapStatus(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return MicPermissionOutcome.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MicPermissionOutcome.permanentlyDenied;
    }
    return MicPermissionOutcome.denied;
  }
}

/// Adapter mapping raw `speech_to_text` engine errors to [SpeechRecognitionErrorKind].
SpeechRecognitionErrorKind classifySpeechError(String rawError) {
  final lower = rawError.toLowerCase();
  if (lower.contains('permission')) {
    return SpeechRecognitionErrorKind.permissionDenied;
  }
  if (lower.contains('no_match') || lower.contains('speech_timeout')) {
    return SpeechRecognitionErrorKind.noSpeech;
  }
  if (lower.contains('network')) {
    return SpeechRecognitionErrorKind.network;
  }
  if (lower.contains('busy')) {
    return SpeechRecognitionErrorKind.busy;
  }
  if (lower.contains('not_available') || lower.contains('unavailable')) {
    return SpeechRecognitionErrorKind.unavailable;
  }
  return SpeechRecognitionErrorKind.unknown;
}

/// Friendly UI error copy for each [SpeechRecognitionErrorKind].
String friendlySpeechErrorMessage(
  SpeechRecognitionErrorKind kind,
  String rawError,
) {
  switch (kind) {
    case SpeechRecognitionErrorKind.noSpeech:
      return 'No speech detected before the silence timeout. Tap Retry and speak near your mic.';
    case SpeechRecognitionErrorKind.network:
      return 'Speech recognition network error. Check your internet connection and tap Retry.';
    case SpeechRecognitionErrorKind.busy:
      return 'Speech recognizer is busy with another session. Wait a moment and tap Retry.';
    case SpeechRecognitionErrorKind.permissionDenied:
      return 'Microphone permission is required to record your speech.';
    case SpeechRecognitionErrorKind.unavailable:
      return 'Speech recognition is unavailable on this device. Check system speech services.';
    case SpeechRecognitionErrorKind.unknown:
      return 'Could not complete speech recognition ($rawError). Tap Retry to try again.';
  }
}

/// Real `speech_to_text` implementation of [SpeechRecognitionService].
///
/// NOTE: `speech_to_text` reports ASR words understood by the OS recognizer
/// (not phoneme-level pronunciation acoustics). For phoneme-level GOP scoring,
/// swap this class for an Azure Pronunciation Assessment adapter.
class SpeechToTextRecognitionService implements SpeechRecognitionService {
  SpeechToTextRecognitionService({SpeechToText? speechToText})
      : _speech = speechToText ?? SpeechToText();

  final SpeechToText _speech;
  bool _initialized = false;

  @override
  Future<bool> isAvailable() async {
    if (_initialized) return _speech.isAvailable;
    return _speech.initialize();
  }

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionErrorKind kind, String message)
        onError,
  }) async {
    if (_initialized && _speech.isAvailable) return true;
    _initialized = await _speech.initialize(
      onStatus: onStatus,
      onError: (err) {
        final kind = classifySpeechError(err.errorMsg);
        onError(kind, friendlySpeechErrorMessage(kind, err.errorMsg));
      },
    );
    return _initialized;
  }

  Future<bool> _initializeClient({
    required void Function(String status) onStatus,
    required void Function(String errorMessage) onError,
  }) async {
    return initialize(
      onStatus: onStatus,
      onError: (_, msg) => onError(msg),
    );
  }

  @override
  Future<void> startListening({
    required void Function(String transcript, double? confidence, bool isFinal)
        onResult,
    required void Function(double soundLevel) onSoundLevel,
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
    Duration silenceTimeout = const Duration(seconds: 8),
    Duration maxDuration = const Duration(seconds: 90),
  }) async {
    if (_speech.isListening) {
      await _speech.stop();
    }

    String? resolvedLocaleId = locale.speechLocaleId;
    try {
      final locales = await _speech.locales();
      if (locales.isNotEmpty) {
        final exact = locales.where(
          (l) =>
              l.localeId.toLowerCase() == locale.speechLocaleId.toLowerCase() ||
              l.localeId.toLowerCase() == locale.bcp47.toLowerCase(),
        );
        if (exact.isNotEmpty) {
          resolvedLocaleId = exact.first.localeId;
        }
      }
    } catch (_) {
      // Fallback to requested locale ID cleanly.
    }

    await _speech.listen(
      onResult: (result) {
        final conf = result.hasConfidenceRating && result.confidence > 0
            ? result.confidence
            : null;
        onResult(result.recognizedWords, conf, result.finalResult);
      },
      onSoundLevelChange: onSoundLevel,
      listenOptions: SpeechListenOptions(
        localeId: resolvedLocaleId,
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: false,
        listenFor: maxDuration,
        pauseFor: silenceTimeout,
      ),
    );
  }

  @override
  Future<void> stopListening() async {
    if (_speech.isListening) {
      await _speech.stop();
    }
  }

  @override
  Future<void> cancelListening() async {
    if (_speech.isListening) {
      await _speech.cancel();
    }
  }
}

/// Backward-compatible alias wrapping [SpeechToTextRecognitionService] for existing
/// DI call sites that pass `onError(String rawOrFriendly)`.
class DeviceSpeechRecognizerClient implements SpeechRecognizerClient {
  DeviceSpeechRecognizerClient({SpeechToText? speechToText})
      : _delegate = SpeechToTextRecognitionService(speechToText: speechToText);

  final SpeechToTextRecognitionService _delegate;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMessage) onError,
  }) =>
      _delegate._initializeClient(onStatus: onStatus, onError: onError);

  @override
  Future<void> startListening({
    required void Function(String transcript, double? confidence, bool isFinal)
        onResult,
    required void Function(double soundLevel) onSoundLevel,
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
    Duration silenceTimeout = const Duration(seconds: 8),
    Duration maxDuration = const Duration(seconds: 90),
  }) =>
      _delegate.startListening(
        onResult: onResult,
        onSoundLevel: onSoundLevel,
        locale: locale,
        silenceTimeout: silenceTimeout,
        maxDuration: maxDuration,
      );

  @override
  Future<void> stopListening() => _delegate.stopListening();

  @override
  Future<void> cancelListening() => _delegate.cancelListening();
}

/// Real `flutter_tts` implementation configured for clear English pronunciation.
class DevicePronunciationTtsClient implements PronunciationTtsClient {
  DevicePronunciationTtsClient({FlutterTts? tts}) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;
  String? _configuredLocale;

  Future<void> _ensureConfigured(SpeechLocaleOption locale) async {
    if (_configuredLocale == locale.bcp47) return;
    await _tts.setLanguage(locale.bcp47);
    await _tts.setSpeechRate(0.42);
    await _tts.setPitch(1.0);
    _configuredLocale = locale.bcp47;
  }

  @override
  Future<void> speak(
    String text, {
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
  }) async {
    await _ensureConfigured(locale);
    await _tts.stop();
    await _tts.speak(text);
  }

  @override
  Future<void> stop() => _tts.stop();

  @override
  Future<void> dispose() => _tts.stop();
}
