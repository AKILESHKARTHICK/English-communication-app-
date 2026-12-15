import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../../core/network/connectivity_service.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/server_speech_scoring_service.dart';
import '../data/speaking_repository_impl.dart';
import '../data/speech_services.dart';
import '../domain/speaking_repository.dart';
import '../domain/speaking_topic.dart';
import '../domain/speech_recognition_service.dart';
import '../domain/speech_scoring_service.dart';

/// Swappable SpeechScoringService provider. Replace [ServerSpeechScoringService]
/// with an Azure Pronunciation Assessment or Google Cloud Speech adapter here.
final speechScoringServiceProvider = Provider<SpeechScoringService>((ref) {
  return ServerSpeechScoringService();
});

final speakingRepositoryProvider = Provider<SpeakingRepository>((ref) {
  return SpeakingRepositoryImpl();
});

final micPermissionServiceProvider = Provider<MicPermissionService>((ref) {
  return DeviceMicPermissionService();
});

final speechRecognitionServiceProvider = Provider<SpeechRecognitionService>((ref) {
  return SpeechToTextRecognitionService();
});

final speechRecognizerClientProvider = Provider<SpeechRecognizerClient>((ref) {
  return DeviceSpeechRecognizerClient();
});

final pronunciationTtsClientProvider = Provider<PronunciationTtsClient>((ref) {
  final client = DevicePronunciationTtsClient();
  ref.onDispose(client.dispose);
  return client;
});

enum SpeakingPhase {
  idle,
  recording,
  scoring,
  result,
}

/// UI state for the Speaking practice recording flow and result screen.
class SpeakingUiState {
  const SpeakingUiState({
    this.phase = SpeakingPhase.idle,
    this.allTopics = const <SpeakingTopic>[],
    this.topics = const <SpeakingTopic>[],
    this.isLoadingTopics = true,
    this.topicsError,
    this.topicIndex = 0,
    this.userLevel = 'Unplaced',
    this.locale = SpeechLocaleOption.enIn,
    this.customExpectedSentence,
    this.elapsedSeconds = 0,
    this.soundLevel = 0.0,
    this.liveTranscript = '',
    this.finalTranscript = '',
    this.pauseCount = 0,
    this.latestConfidence,
    this.permissionOutcome,
    this.errorMessage,
    this.result,
    this.isPlayingTts = false,
  });

  final SpeakingPhase phase;
  final List<SpeakingTopic> allTopics;
  final List<SpeakingTopic> topics;
  final bool isLoadingTopics;
  final String? topicsError;
  final int topicIndex;
  final String userLevel;
  final SpeechLocaleOption locale;
  final String? customExpectedSentence;
  final int elapsedSeconds;
  final double soundLevel;
  final String liveTranscript;
  final String finalTranscript;
  final int pauseCount;
  final double? latestConfidence;
  final MicPermissionOutcome? permissionOutcome;
  final String? errorMessage;
  final SpeechAssessmentResult? result;
  final bool isPlayingTts;

  SpeakingTopic? get currentTopic =>
      topics.isEmpty ? null : topics[topicIndex % topics.length];

  String? get activeExpectedSentence {
    final custom = customExpectedSentence?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    final topicRef = currentTopic?.referenceSentence?.trim() ?? '';
    return topicRef.isNotEmpty ? topicRef : null;
  }

  SpeakingUiState copyWith({
    SpeakingPhase? phase,
    List<SpeakingTopic>? allTopics,
    List<SpeakingTopic>? topics,
    bool? isLoadingTopics,
    String? topicsError,
    bool clearTopicsError = false,
    int? topicIndex,
    String? userLevel,
    SpeechLocaleOption? locale,
    String? customExpectedSentence,
    bool clearCustomExpectedSentence = false,
    int? elapsedSeconds,
    double? soundLevel,
    String? liveTranscript,
    String? finalTranscript,
    int? pauseCount,
    double? latestConfidence,
    MicPermissionOutcome? permissionOutcome,
    String? errorMessage,
    SpeechAssessmentResult? result,
    bool? isPlayingTts,
    bool clearError = false,
    bool clearResult = false,
    bool clearPermission = false,
  }) {
    return SpeakingUiState(
      phase: phase ?? this.phase,
      allTopics: allTopics ?? this.allTopics,
      topics: topics ?? this.topics,
      isLoadingTopics: isLoadingTopics ?? this.isLoadingTopics,
      topicsError:
          clearTopicsError ? null : (topicsError ?? this.topicsError),
      topicIndex: topicIndex ?? this.topicIndex,
      userLevel: userLevel ?? this.userLevel,
      locale: locale ?? this.locale,
      customExpectedSentence: clearCustomExpectedSentence
          ? null
          : (customExpectedSentence ?? this.customExpectedSentence),
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      soundLevel: soundLevel ?? this.soundLevel,
      liveTranscript: liveTranscript ?? this.liveTranscript,
      finalTranscript: finalTranscript ?? this.finalTranscript,
      pauseCount: pauseCount ?? this.pauseCount,
      latestConfidence: latestConfidence ?? this.latestConfidence,
      permissionOutcome: clearPermission
          ? null
          : (permissionOutcome ?? this.permissionOutcome),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      result: clearResult ? null : (result ?? this.result),
      isPlayingTts: isPlayingTts ?? this.isPlayingTts,
    );
  }
}

class SpeakingController extends StateNotifier<SpeakingUiState> {
  SpeakingController(this._ref, {String userLevel = 'Unplaced'})
      : super(SpeakingUiState(userLevel: userLevel)) {
    loadTopics();
  }

  final Ref _ref;
  Timer? _elapsedTimer;
  DateTime? _lastSpeechWordAt;
  bool _hasCompletedStop = false;
  bool _receivedFinalResult = false;
  Completer<void>? _finalResultCompleter;

  static const Duration _silenceTimeout = Duration(seconds: 8);

  SpeakingRepository get _repo => _ref.read(speakingRepositoryProvider);
  SpeechScoringService get _scorer => _ref.read(speechScoringServiceProvider);
  MicPermissionService get _permissions =>
      _ref.read(micPermissionServiceProvider);
  SpeechRecognizerClient get _recognizer =>
      _ref.read(speechRecognizerClientProvider);
  PronunciationTtsClient get _tts => _ref.read(pronunciationTtsClientProvider);

  Future<void> loadTopics() async {
    final networkStatus = _ref.read(networkStatusServiceProvider);
    state = state.copyWith(isLoadingTopics: true, clearTopicsError: true);
    try {
      final fetched = await _repo.fetchTopics();
      if (!mounted) return;
      if (fetched.isEmpty) {
        AppErrorClassifier.logDeveloperHint(
          'speakingTopics collection is empty. Import topics via /tools to enable guided prompts.',
        );
      }
      final matched = SpeakingTopic.filterForPlacementAndLocale(
        fetched,
        userLevel: state.userLevel,
        localeCode: state.locale.bcp47,
      );
      state = state.copyWith(
        allTopics: fetched,
        topics: matched,
        topicIndex: 0,
        isLoadingTopics: false,
      );
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: networkStatus,
        context: 'SpeakingController.loadTopics',
        stackTrace: st,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoadingTopics: false,
        topicsError: classified.userMessage,
      );
    }
  }

  void setLocale(SpeechLocaleOption locale) {
    if (state.phase == SpeakingPhase.recording || state.locale == locale) {
      return;
    }
    final reMatched = SpeakingTopic.filterForPlacementAndLocale(
      state.allTopics,
      userLevel: state.userLevel,
      localeCode: locale.bcp47,
    );
    state = state.copyWith(
      locale: locale,
      topics: state.allTopics.isEmpty ? state.topics : reMatched,
      topicIndex: 0,
      clearError: true,
    );
  }

  void setExpectedSentence(String? sentence) {
    final trimmed = sentence?.trim() ?? '';
    state = state.copyWith(
      customExpectedSentence: trimmed.isEmpty ? null : trimmed,
      clearCustomExpectedSentence: trimmed.isEmpty,
      clearError: true,
    );
  }

  void nextTopic() {
    if (state.topics.isEmpty || state.phase == SpeakingPhase.recording) return;
    state = state.copyWith(
      topicIndex: (state.topicIndex + 1) % state.topics.length,
      clearError: true,
    );
  }

  Future<MicPermissionOutcome> checkMicPermission() async {
    final outcome = await _permissions.checkStatus();
    if (mounted) {
      state = state.copyWith(permissionOutcome: outcome);
    }
    return outcome;
  }

  Future<MicPermissionOutcome> requestMicPermission() async {
    final outcome = await _permissions.requestPermission();
    if (mounted) {
      state = state.copyWith(permissionOutcome: outcome, clearError: true);
    }
    return outcome;
  }

  Future<void> openAppSettingsPage() => _permissions.openSettings();

  /// Starts speech recognition with selectable locale, silence timeout, max
  /// duration, live partial transcripts, and final-result capture for scoring.
  Future<void> startRecording() async {
    if (state.phase == SpeakingPhase.recording) return;
    _hasCompletedStop = false;
    _receivedFinalResult = false;
    _finalResultCompleter = Completer<void>();
    _lastSpeechWordAt = null;

    state = state.copyWith(
      clearError: true,
      clearResult: true,
      clearPermission: true,
      elapsedSeconds: 0,
      soundLevel: 0.0,
      liveTranscript: '',
      finalTranscript: '',
      pauseCount: 0,
    );

    final ready = await _recognizer.initialize(
      onStatus: (status) {
        if ((status == 'done' || status == 'notListening') &&
            mounted &&
            state.phase == SpeakingPhase.recording &&
            !_hasCompletedStop) {
          stopAndScore();
        }
      },
      onError: (err) {
        if (!mounted) return;
        final kind = classifySpeechError(err);
        if (kind == SpeechRecognitionErrorKind.permissionDenied) {
          _elapsedTimer?.cancel();
          state = state.copyWith(
            phase: SpeakingPhase.idle,
            permissionOutcome: MicPermissionOutcome.denied,
            errorMessage: friendlySpeechErrorMessage(kind, err),
          );
          return;
        }
        if (kind == SpeechRecognitionErrorKind.noSpeech) {
          if (state.finalTranscript.trim().isNotEmpty ||
              state.liveTranscript.trim().isNotEmpty) {
            stopAndScore();
          } else {
            _elapsedTimer?.cancel();
            _hasCompletedStop = true;
            state = state.copyWith(
              phase: SpeakingPhase.idle,
              errorMessage: friendlySpeechErrorMessage(kind, err),
            );
          }
          return;
        }
        _elapsedTimer?.cancel();
        _hasCompletedStop = true;
        state = state.copyWith(
          phase: SpeakingPhase.idle,
          errorMessage: friendlySpeechErrorMessage(kind, err),
        );
      },
    );

    if (!mounted) return;
    if (!ready) {
      state = state.copyWith(
        phase: SpeakingPhase.idle,
        errorMessage: friendlySpeechErrorMessage(
          SpeechRecognitionErrorKind.unavailable,
          'not_available',
        ),
      );
      return;
    }

    final maxDurationSeconds = state.currentTopic?.targetSeconds ?? 90;
    state = state.copyWith(phase: SpeakingPhase.recording);

    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || state.phase != SpeakingPhase.recording) return;
      final nextElapsed = state.elapsedSeconds + 1;
      state = state.copyWith(elapsedSeconds: nextElapsed);
      if (nextElapsed >= maxDurationSeconds) {
        stopAndScore();
      }
    });

    try {
      await _recognizer.startListening(
        locale: state.locale,
        silenceTimeout: _silenceTimeout,
        maxDuration: Duration(seconds: maxDurationSeconds),
        onResult: (transcript, confidence, isFinal) {
          if (!mounted) return;
          final now = DateTime.now();
          var pauses = state.pauseCount;
          if (_lastSpeechWordAt != null &&
              transcript.trim().length > state.liveTranscript.trim().length) {
            final gapMs = now.difference(_lastSpeechWordAt!).inMilliseconds;
            if (gapMs >= 1800) {
              pauses += 1;
            }
          }
          if (transcript.trim().isNotEmpty) {
            _lastSpeechWordAt = now;
          }

          if (isFinal) {
            _receivedFinalResult = true;
            if (!(_finalResultCompleter?.isCompleted ?? true)) {
              _finalResultCompleter?.complete();
            }
          }

          state = state.copyWith(
            // Partial results drive only the live transcript indicator.
            liveTranscript: transcript,
            // Final results are reserved for authoritative scoring.
            finalTranscript: isFinal ? transcript : state.finalTranscript,
            pauseCount: pauses,
            latestConfidence: confidence ?? state.latestConfidence,
          );
        },
        onSoundLevel: (level) {
          if (!mounted) return;
          // Normalize dB (-2..10 or -60..0) into [0.0, 1.0] for waveform bars.
          final normalized = level < 0
              ? ((level + 50) / 50).clamp(0.0, 1.0)
              : (level / 10).clamp(0.0, 1.0);
          state = state.copyWith(soundLevel: normalized);
        },
      );
    } catch (e) {
      _elapsedTimer?.cancel();
      if (!mounted) return;
      final kind = classifySpeechError(e.toString());
      state = state.copyWith(
        phase: SpeakingPhase.idle,
        errorMessage: friendlySpeechErrorMessage(kind, e.toString()),
      );
    }
  }

  /// Stops recording, waits briefly for the final ASR transcript (scoring only
  /// on the finalized result when available), evaluates accuracy/fluency, and
  /// saves to `"speechAttempts"`.
  Future<void> stopAndScore() async {
    if (_hasCompletedStop || state.phase != SpeakingPhase.recording) return;
    _hasCompletedStop = true;
    _elapsedTimer?.cancel();

    state = state.copyWith(phase: SpeakingPhase.scoring, soundLevel: 0);
    await _recognizer.stopListening();

    // Give the speech engine up to 300ms to flush `isFinal: true` after stop().
    if (!_receivedFinalResult && _finalResultCompleter != null) {
      try {
        await _finalResultCompleter!.future
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
    }

    if (!mounted) return;

    // Prefer finalResult for scoring; use liveTranscript only if engine ended without
    // emitting finalResult.
    final authoritativeTranscript = _receivedFinalResult
        ? state.finalTranscript.trim()
        : state.liveTranscript.trim();

    if (authoritativeTranscript.isEmpty) {
      state = state.copyWith(
        phase: SpeakingPhase.idle,
        errorMessage:
            'No speech was detected. Tap Retry and speak clearly near your microphone.',
      );
      return;
    }

    final topic = state.currentTopic;
    final topicId = topic?.id ?? 'custom_phrase';
    final topicPrompt = topic?.title ??
        state.activeExpectedSentence ??
        'Free speaking practice';
    final expectedText = state.activeExpectedSentence;

    if (topic == null && expectedText == null) {
      state = state.copyWith(
        phase: SpeakingPhase.idle,
        errorMessage: 'No speaking topic or expected sentence is set yet.',
      );
      return;
    }

    final result = await _scorer.scoreSpeech(
      SpeechScoringRequest(
        topicId: topicId,
        topicPrompt: topicPrompt,
        expectedText: expectedText,
        transcript: authoritativeTranscript,
        durationSeconds:
            state.elapsedSeconds > 0 ? state.elapsedSeconds : 1,
        pauseCount: state.pauseCount,
        overallConfidence: state.latestConfidence,
      ),
    );

    final uid = _ref.read(authStateProvider).valueOrNull?.user.uid ?? '';
    try {
      await _repo.saveSpeechAttempt(uid: uid, result: result);
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: _ref.read(networkStatusServiceProvider),
        context: 'SpeakingController.saveSpeechAttempt',
        stackTrace: st,
      );
      if (mounted) {
        state = state.copyWith(
          errorMessage: classified.isOffline
              ? 'Score calculated, but cloud backup failed while offline.'
              : 'Score calculated, but cloud backup failed. Please try again later.',
        );
      }
    }

    if (!mounted) return;
    state = state.copyWith(
      phase: SpeakingPhase.result,
      result: result,
    );
  }

  /// Cancels an active recording and resets back to idle.
  Future<void> resetPractice() async {
    _elapsedTimer?.cancel();
    _hasCompletedStop = true;
    await _recognizer.cancelListening();
    await _tts.stop();
    if (!mounted) return;
    state = state.copyWith(
      phase: SpeakingPhase.idle,
      elapsedSeconds: 0,
      soundLevel: 0.0,
      liveTranscript: '',
      finalTranscript: '',
      pauseCount: 0,
      isPlayingTts: false,
      clearError: true,
      clearResult: true,
    );
  }

  /// Plays correct pronunciation of the expected sentence, flagged words, or
  /// transcript using `flutter_tts` in the selected English locale.
  Future<void> speakCorrectPronunciation() async {
    final result = state.result;
    if (result == null) return;

    final phrase = (result.expectedText != null &&
            result.expectedText!.trim().isNotEmpty)
        ? result.expectedText!
        : (result.flaggedWords.isNotEmpty
            ? result.flaggedWords.join('. ')
            : result.transcript);
    if (phrase.trim().isEmpty) return;

    state = state.copyWith(isPlayingTts: true);
    try {
      await _tts.speak(phrase, locale: state.locale);
    } finally {
      if (mounted) {
        state = state.copyWith(isPlayingTts: false);
      }
    }
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    super.dispose();
  }
}

final speakingControllerProvider =
    StateNotifierProvider<SpeakingController, SpeakingUiState>((ref) {
  final level = ref.watch(authStateProvider).valueOrNull?.user.level ?? 'Unplaced';
  return SpeakingController(ref, userLevel: level);
});
