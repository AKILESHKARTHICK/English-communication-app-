/// Supported English locales for speech recognition and TTS playback.
enum SpeechLocaleOption {
  enIn('en-IN', 'en_IN', 'English (India)'),
  enUs('en-US', 'en_US', 'English (US)'),
  enGb('en-GB', 'en_GB', 'English (UK)');

  const SpeechLocaleOption(this.bcp47, this.speechLocaleId, this.label);

  /// Standard BCP-47 tag (used by TTS and display).
  final String bcp47;

  /// Locale ID accepted by `speech_to_text`.
  final String speechLocaleId;

  /// Human-readable picker label.
  final String label;
}

/// Typed speech recognition errors surfaced to controllers for friendly retry UI.
enum SpeechRecognitionErrorKind {
  noSpeech,
  network,
  busy,
  permissionDenied,
  unavailable,
  unknown,
}

/// Pluggable speech recognition contract.
///
/// NOTE ON SCORING LIMITS:
/// On-device/OS `speech_to_text` engines return the words the recognizer
/// *understood* plus an approximate phrase confidence. They do **not** measure
/// phoneme-level acoustic pronunciation accuracy, intonation, or stress.
/// Swap [SpeechToTextRecognitionService] for an Azure Pronunciation Assessment
/// or Google Cloud Speech-to-Text adapter behind this interface for phoneme-level
/// GOP (Goodness of Pronunciation) scoring.
abstract class SpeechRecognitionService {
  /// Checks whether speech recognition hardware/service is available on device.
  Future<bool> isAvailable();

  /// Initializes the recognition engine and binds status/error callbacks.
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionErrorKind kind, String message)
        onError,
  });

  /// Starts listening with [locale], [silenceTimeout], and [maxDuration].
  /// Emits partial results for live transcript UI and final results for scoring.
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
