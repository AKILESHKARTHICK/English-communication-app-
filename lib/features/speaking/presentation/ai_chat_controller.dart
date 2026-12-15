import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/network/connectivity_service.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/ai_chat_repository_impl.dart';
import '../data/speech_services.dart';
import '../domain/ai_chat_models.dart';
import '../domain/ai_chat_repository.dart';
import 'speaking_controller.dart';

final aiChatRepositoryProvider = Provider<AiChatRepository>((ref) {
  final networkStatus = ref.read(networkStatusServiceProvider);
  if (SupabaseBootstrap.isInitialized) {
    return SupabaseAiChatRepository(networkStatus: networkStatus);
  }
  if (FirebaseBootstrap.isInitialized) {
    return FirebaseAiChatRepository(networkStatus: networkStatus);
  }
  throw StateError('No AI Assistant backend is configured.');
});

class AiChatUiState {
  const AiChatUiState({
    this.mode = AiChatMode.coach,
    this.messages = const <AiChatMessage>[],
    this.remainingFreeMessages = AiChatRepository.freeDailyLimit,
    this.isPremium = false,
    this.isLoadingHistory = false,
    this.isSending = false,
    this.isListeningVoice = false,
    this.liveVoiceText = '',
    this.errorMessage,
    this.limitReached = false,
  });

  final AiChatMode mode;
  final List<AiChatMessage> messages;
  final int remainingFreeMessages;
  final bool isPremium;
  final bool isLoadingHistory;
  final bool isSending;
  final bool isListeningVoice;
  final String liveVoiceText;
  final String? errorMessage;
  final bool limitReached;

  AiChatUiState copyWith({
    AiChatMode? mode,
    List<AiChatMessage>? messages,
    int? remainingFreeMessages,
    bool? isPremium,
    bool? isLoadingHistory,
    bool? isSending,
    bool? isListeningVoice,
    String? liveVoiceText,
    String? errorMessage,
    bool? limitReached,
    bool clearError = false,
  }) {
    return AiChatUiState(
      mode: mode ?? this.mode,
      messages: messages ?? this.messages,
      remainingFreeMessages:
          remainingFreeMessages ?? this.remainingFreeMessages,
      isPremium: isPremium ?? this.isPremium,
      isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
      isSending: isSending ?? this.isSending,
      isListeningVoice: isListeningVoice ?? this.isListeningVoice,
      liveVoiceText: liveVoiceText ?? this.liveVoiceText,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      limitReached: limitReached ?? this.limitReached,
    );
  }
}

class AiChatController extends StateNotifier<AiChatUiState> {
  AiChatController(this._ref, {SpeakUpUser? user})
      : _user = user,
        super(
          AiChatUiState(
            isPremium: user?.isPremium ?? false,
            remainingFreeMessages: (user?.isPremium ?? false)
                ? -1
                : AiChatRepository.freeDailyLimit,
          ),
        ) {
    _initialize();
  }

  final Ref _ref;
  final SpeakUpUser? _user;

  AiChatRepository get _repo => _ref.read(aiChatRepositoryProvider);
  MicPermissionService get _permissions =>
      _ref.read(micPermissionServiceProvider);
  SpeechRecognizerClient get _recognizer =>
      _ref.read(speechRecognizerClientProvider);

  AiChatMessage _welcomeMessage() => AiChatMessage(
        id: 'welcome_coach',
        isUser: false,
        rawText: '',
        tag: 'AI Coach',
        correctedSentence: 'Share an English sentence or question to begin.',
        explanation:
            'I will give the corrected phrasing, a brief explanation, and a follow-up question—or switch to Mock interview mode.',
        createdAt: DateTime.now(),
      );

  Future<void> _initialize() async {
    state = state.copyWith(isLoadingHistory: true);
    final user = _user ?? _ref.read(authStateProvider).valueOrNull?.user;
    final uid = user?.uid ?? '';
    var isPremium = user?.isPremium ?? false;
    var remaining = isPremium ? -1 : AiChatRepository.freeDailyLimit;
    var loadedMessages = const <AiChatMessage>[];
    String? initError;

    if (uid.isNotEmpty) {
      try {
        remaining = await _repo.fetchRemainingFreeMessages(
          uid: uid,
          isPremium: isPremium,
        );
        if (remaining < 0) {
          isPremium = true;
          remaining = -1;
        }
      } catch (_) {
        // Non-fatal if offline when opening chat.
      }
      try {
        loadedMessages = await _repo.loadRecentMessages(
          uid: uid,
          limit: AiChatRepository.maxPersistedHistoryToLoad,
        );
      } catch (e) {
        initError = 'Could not load previous chat history right now.';
      }
    }

    if (!mounted) return;
    state = state.copyWith(
      isLoadingHistory: false,
      isPremium: isPremium,
      remainingFreeMessages: remaining,
      limitReached: !isPremium && remaining <= 0,
      errorMessage: initError,
      clearError: initError == null,
      messages: loadedMessages.isNotEmpty
          ? loadedMessages
          : <AiChatMessage>[_welcomeMessage()],
    );
  }

  void setMode(AiChatMode targetMode) {
    if (state.mode == targetMode) return;
    final updatedMessages = List<AiChatMessage>.from(state.messages);
    if (targetMode == AiChatMode.mockInterview) {
      updatedMessages.add(
        AiChatMessage(
          id: 'interview_intro_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          rawText: '',
          tag: 'Mock interviewer',
          correctedSentence: 'Welcome to your mock interview!',
          explanation:
              'Answer naturally as if you are speaking with a hiring manager or college admissions panel.',
          followUp:
              'To start, could you introduce yourself and share one skill you are proud of?',
          createdAt: DateTime.now(),
        ),
      );
    }

    state = state.copyWith(
      mode: targetMode,
      messages: updatedMessages,
      clearError: true,
    );
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.isSending) return;

    final user = _user ?? _ref.read(authStateProvider).valueOrNull?.user;
    if (user?.isPremium == true && !state.isPremium) {
      state = state.copyWith(
        isPremium: true,
        remainingFreeMessages: -1,
        limitReached: false,
        clearError: true,
      );
    }

    if (!state.isPremium && state.remainingFreeMessages <= 0) {
      final uid = user?.uid ?? '';
      if (uid.isNotEmpty && uid != 'guest') {
        try {
          final liveRemaining = await _repo.fetchRemainingFreeMessages(
            uid: uid,
            isPremium: false,
          );
          if (!mounted) return;
          if (liveRemaining < 0) {
            state = state.copyWith(
              isPremium: true,
              remainingFreeMessages: -1,
              limitReached: false,
              clearError: true,
            );
          } else if (liveRemaining > 0) {
            state = state.copyWith(
              remainingFreeMessages: liveRemaining,
              limitReached: false,
              clearError: true,
            );
          }
        } catch (_) {}
      }
    }

    if (!state.isPremium && state.remainingFreeMessages <= 0) {
      state = state.copyWith(
        limitReached: true,
        errorMessage:
            'Daily limit reached (5/5 free messages). Please upgrade and pay for SpeakUp Plus for unlimited chats.',
      );
      return;
    }

    final userMsg = AiChatMessage(
      id: 'user_${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      rawText: trimmed,
      createdAt: DateTime.now(),
    );

    final historySnapshot = List<AiChatMessage>.from(state.messages);
    state = state.copyWith(
      messages: <AiChatMessage>[...state.messages, userMsg],
      isSending: true,
      clearError: true,
    );

    await _dispatchMessage(userMsg: userMsg, historySnapshot: historySnapshot);
  }

  Future<void> retryMessage(String messageId) async {
    if (state.isSending) return;
    final idx = state.messages.indexWhere((m) => m.id == messageId && m.isUser);
    if (idx < 0) return;

    final target = state.messages[idx].copyWith(isFailed: false, clearError: true);
    final updated = List<AiChatMessage>.from(state.messages);
    updated[idx] = target;

    final historySnapshot = updated.sublist(0, idx);
    state = state.copyWith(
      messages: updated,
      isSending: true,
      clearError: true,
    );

    await _dispatchMessage(userMsg: target, historySnapshot: historySnapshot);
  }

  Future<void> _dispatchMessage({
    required AiChatMessage userMsg,
    required List<AiChatMessage> historySnapshot,
  }) async {
    final user = _user ?? _ref.read(authStateProvider).valueOrNull?.user;
    final uid = user?.uid ?? 'guest';
    final level = (user?.level == null || user?.level == 'Unplaced')
        ? 'Intermediate'
        : user!.level;

    try {
      final reply = await _repo.sendMessage(
        uid: uid,
        message: userMsg.rawText,
        userLevel: level,
        mode: state.mode,
        isPremium: state.isPremium,
        history: historySnapshot,
      );

      final aiMsg = AiChatMessage(
        id: 'ai_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        rawText: '',
        tag: reply.tag,
        correctedSentence: reply.correctedSentence,
        explanation: reply.explanation,
        followUp: reply.followUp,
        createdAt: DateTime.now(),
      );

      // Persist both turns cleanly (non-blocking failure if offline).
      if (uid != 'guest') {
        unawaited(_saveBestEffort(uid, userMsg));
        unawaited(_saveBestEffort(uid, aiMsg));
      }

      if (!mounted) return;
      final isNowPremium =
          reply.isPremium || reply.remainingFreeMessages < 0;
      state = state.copyWith(
        isSending: false,
        messages: <AiChatMessage>[...state.messages, aiMsg],
        remainingFreeMessages: isNowPremium ? -1 : reply.remainingFreeMessages,
        isPremium: isNowPremium,
        limitReached: !isNowPremium && reply.remainingFreeMessages <= 0,
      );
    } on AiChatException catch (e) {
      if (!mounted) return;
      if (e.isLimitReached) {
        state = state.copyWith(
          isSending: false,
          limitReached: true,
          remainingFreeMessages: 0,
          errorMessage: e.message,
        );
        return;
      }
      final updated = state.messages
          .map(
            (m) => m.id == userMsg.id
                ? m.copyWith(isFailed: e.isRetryable, errorText: e.message)
                : m,
          )
          .toList();
      state = state.copyWith(
        isSending: false,
        messages: updated,
        errorMessage: e.message,
      );
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: _ref.read(networkStatusServiceProvider),
        context: 'AiChatController._dispatchMessage',
        stackTrace: st,
      );
      if (!mounted) return;
      final msg = classified.userMessage;
      final updated = state.messages
          .map(
            (m) => m.id == userMsg.id
                ? m.copyWith(isFailed: true, errorText: msg)
                : m,
          )
          .toList();
      state = state.copyWith(
        isSending: false,
        messages: updated,
        errorMessage: msg,
      );
    }
  }

  Future<void> _saveBestEffort(String uid, AiChatMessage message) async {
    try {
      await _repo.saveMessage(uid: uid, message: message);
    } catch (_) {}
  }

  /// Toggles voice-to-text input for the chat text field using the shared
  /// speech recognition service.
  Future<void> toggleVoiceInput({
    required void Function(String recognizedText) onTranscriptUpdate,
  }) async {
    try {
      if (state.isListeningVoice) {
        await _recognizer.stopListening();
        if (mounted) {
          state = state.copyWith(isListeningVoice: false);
        }
        return;
      }

      var perm = await _permissions.checkStatus();
      if (perm != MicPermissionOutcome.granted) {
        perm = await _permissions.requestPermission();
      }
      if (perm != MicPermissionOutcome.granted) {
        if (mounted) {
          state = state.copyWith(
            errorMessage:
                'Microphone access is needed for voice chat input. You can still type your message below.',
          );
        }
        return;
      }

      final ready = await _recognizer.initialize(
        onStatus: (status) {
          if (status == 'done' && mounted && state.isListeningVoice) {
            state = state.copyWith(isListeningVoice: false);
          }
        },
        onError: (_) {
          if (mounted) {
            state = state.copyWith(isListeningVoice: false);
          }
        },
      );

      if (!ready) {
        if (mounted) {
          state = state.copyWith(
            errorMessage: 'Voice recognition is unavailable on this device.',
          );
        }
        return;
      }

      state = state.copyWith(isListeningVoice: true, clearError: true);
      await _recognizer.startListening(
        onResult: (transcript, _, isFinal) {
          if (!mounted) return;
          onTranscriptUpdate(transcript);
          state = state.copyWith(
            liveVoiceText: transcript,
            isListeningVoice: !isFinal,
          );
        },
        onSoundLevel: (_) {},
      );
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          isListeningVoice: false,
          errorMessage: 'Could not start voice input right now.',
        );
      }
    }
  }
}

final aiChatControllerProvider =
    StateNotifierProvider.autoDispose<AiChatController, AiChatUiState>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull?.user;
  return AiChatController(ref, user: user);
});
