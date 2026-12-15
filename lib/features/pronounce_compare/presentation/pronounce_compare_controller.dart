import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../speaking/data/speech_services.dart';
import '../../speaking/presentation/speaking_controller.dart';
import '../data/pronounce_repository_impl.dart';
import '../domain/pronounce_models.dart';
import '../domain/pronounce_repository.dart';
import '../domain/pronounce_word_scorer.dart';

final pronounceRepositoryProvider = Provider<PronounceCompareRepository>((ref) {
  return PronounceCompareRepositoryImpl();
});

final pronounceWordScorerProvider = Provider<PronounceWordScorer>((ref) {
  return PronounceWordScorer(ref.watch(speechScoringServiceProvider));
});

/// State for the Friends / College / All India leaderboard and 1v1 challenges.
class PronounceLeaderboardState {
  const PronounceLeaderboardState({
    this.scope = LeaderboardScope.allIndia,
    this.period = LeaderboardPeriod.weekly,
    this.entries = const <PronounceLeaderboardEntry>[],
    this.challenges = const <ChallengeMatch>[],
    this.isLoading = false,
    this.errorMessage,
    this.statusMessage,
  });

  final LeaderboardScope scope;
  final LeaderboardPeriod period;
  final List<PronounceLeaderboardEntry> entries;
  final List<ChallengeMatch> challenges;
  final bool isLoading;
  final String? errorMessage;
  final String? statusMessage;

  int? get currentUserRank {
    final idx = entries.indexWhere((e) => e.isCurrentUser);
    return idx >= 0 ? idx + 1 : null;
  }

  int get currentUserScore {
    final idx = entries.indexWhere((e) => e.isCurrentUser);
    if (idx < 0) return 0;
    return entries[idx].scoreFor(period);
  }

  PronounceLeaderboardState copyWith({
    LeaderboardScope? scope,
    LeaderboardPeriod? period,
    List<PronounceLeaderboardEntry>? entries,
    List<ChallengeMatch>? challenges,
    bool? isLoading,
    String? errorMessage,
    String? statusMessage,
    bool clearMessages = false,
  }) {
    return PronounceLeaderboardState(
      scope: scope ?? this.scope,
      period: period ?? this.period,
      entries: entries ?? this.entries,
      challenges: challenges ?? this.challenges,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      statusMessage:
          clearMessages ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

class PronounceLeaderboardController
    extends StateNotifier<PronounceLeaderboardState> {
  PronounceLeaderboardController({
    required PronounceCompareRepository repository,
    required SpeakUpUser? Function() readUser,
  }) : _repository = repository,
       _readUser = readUser,
       super(const PronounceLeaderboardState()) {
    load();
  }

  final PronounceCompareRepository _repository;
  final SpeakUpUser? Function() _readUser;

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearMessages: true);
    try {
      final user = _readUser();
      if (user == null) {
        if (!mounted) return;
        state = state.copyWith(
          entries: const <PronounceLeaderboardEntry>[],
          challenges: const <ChallengeMatch>[],
          isLoading: false,
          errorMessage: 'Please sign in to view the leaderboard.',
        );
        return;
      }
      final entries = await _repository.fetchLeaderboard(
        user: user,
        scope: state.scope,
        period: state.period,
      );
      final challenges = await _repository.fetchChallenges(user.uid);
      if (!mounted) return;
      state = state.copyWith(
        entries: entries,
        challenges: challenges,
        isLoading: false,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to load leaderboard right now.',
      );
    }
  }

  Future<void> setScope(LeaderboardScope scope) async {
    if (state.scope == scope) return;
    state = state.copyWith(scope: scope);
    await load();
  }

  Future<void> setPeriod(LeaderboardPeriod period) async {
    if (state.period == period) return;
    state = state.copyWith(period: period);
    await load();
  }

  Future<ChallengeMatch?> createChallenge({
    String? friendUid,
    String? friendName,
  }) async {
    final user = _readUser();
    if (user == null) {
      state = state.copyWith(errorMessage: 'Please sign in to create a challenge.');
      return null;
    }
    state = state.copyWith(isLoading: true, clearMessages: true);
    try {
      final match = await _repository.createChallenge(
        user: user,
        friendUid: friendUid,
        friendName: friendName,
      );
      await load();
      return match;
    } on StateError catch (e) {
      if (!mounted) return null;
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      if (!mounted) return null;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not create 1v1 challenge. Please try again.',
      );
      return null;
    }
  }

  Future<ChallengeMatch?> joinChallenge(String inviteCode) async {
    final user = _readUser();
    if (user == null) {
      state = state.copyWith(errorMessage: 'Please sign in to join a challenge.');
      return null;
    }
    state = state.copyWith(isLoading: true, clearMessages: true);
    try {
      final match = await _repository.joinChallengeByCode(
        user: user,
        inviteCode: inviteCode,
      );
      await load();
      return match;
    } on StateError catch (e) {
      if (!mounted) return null;
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      if (!mounted) return null;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not join challenge. Check the code and retry.',
      );
      return null;
    }
  }

  Future<void> addFriend(String friendCodeOrUid) async {
    final user = _readUser();
    if (user == null) return;
    try {
      await _repository.addFriend(
        uid: user.uid,
        friendCodeOrUid: friendCodeOrUid,
      );
      await load();
      if (mounted) {
        state = state.copyWith(statusMessage: 'Friend added to leaderboard.');
      }
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(errorMessage: 'Could not add friend right now.');
    }
  }

  void clearMessages() {
    state = state.copyWith(clearMessages: true);
  }
}

final pronounceLeaderboardProvider = StateNotifierProvider<
    PronounceLeaderboardController, PronounceLeaderboardState>((ref) {
  return PronounceLeaderboardController(
    repository: ref.watch(pronounceRepositoryProvider),
    readUser: () => ref.watch(authStateProvider).valueOrNull?.user,
  );
});

enum PronounceGamePhase {
  ready,
  recording,
  scoring,
  wordFeedback,
  submitting,
  summary,
}

class PronounceGameState {
  const PronounceGameState({
    this.words = const <PronounceWord>[],
    this.isLoadingWords = true,
    this.currentIndex = 0,
    this.attemptsOnCurrentWord = 0,
    this.bestScoreForCurrentWord,
    this.lastAttemptScore,
    this.lastTranscript = '',
    this.liveTranscript = '',
    this.soundLevel = 0,
    this.elapsedMs = 0,
    this.completedResults = const <WordRoundResult>[],
    this.phase = PronounceGamePhase.ready,
    this.challenge,
    this.submissionResult,
    this.errorMessage,
  });

  final List<PronounceWord> words;
  final bool isLoadingWords;
  final int currentIndex;
  final int attemptsOnCurrentWord;
  final int? bestScoreForCurrentWord;
  final int? lastAttemptScore;
  final String lastTranscript;
  final String liveTranscript;
  final double soundLevel;
  final int elapsedMs;
  final List<WordRoundResult> completedResults;
  final PronounceGamePhase phase;
  final ChallengeMatch? challenge;
  final RoundSubmissionResult? submissionResult;
  final String? errorMessage;

  PronounceWord? get currentWord =>
      currentIndex >= 0 && currentIndex < words.length
      ? words[currentIndex]
      : null;

  int get retriesRemaining => math.max(
    0,
    PronounceRules.maxAttemptsPerWord -
        (attemptsOnCurrentWord == 0 ? 1 : attemptsOnCurrentWord),
  );

  bool get canRetry =>
      phase == PronounceGamePhase.wordFeedback &&
      attemptsOnCurrentWord < PronounceRules.maxAttemptsPerWord;

  int get runningTotal =>
      completedResults.fold<int>(0, (sum, w) => sum + w.score);

  PronounceGameState copyWith({
    List<PronounceWord>? words,
    bool? isLoadingWords,
    int? currentIndex,
    int? attemptsOnCurrentWord,
    int? bestScoreForCurrentWord,
    bool clearBestScore = false,
    int? lastAttemptScore,
    bool clearLastScore = false,
    String? lastTranscript,
    String? liveTranscript,
    double? soundLevel,
    int? elapsedMs,
    List<WordRoundResult>? completedResults,
    PronounceGamePhase? phase,
    ChallengeMatch? challenge,
    bool clearChallenge = false,
    RoundSubmissionResult? submissionResult,
    bool clearSubmission = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PronounceGameState(
      words: words ?? this.words,
      isLoadingWords: isLoadingWords ?? this.isLoadingWords,
      currentIndex: currentIndex ?? this.currentIndex,
      attemptsOnCurrentWord:
          attemptsOnCurrentWord ?? this.attemptsOnCurrentWord,
      bestScoreForCurrentWord: clearBestScore
          ? null
          : (bestScoreForCurrentWord ?? this.bestScoreForCurrentWord),
      lastAttemptScore: clearLastScore
          ? null
          : (lastAttemptScore ?? this.lastAttemptScore),
      lastTranscript: lastTranscript ?? this.lastTranscript,
      liveTranscript: liveTranscript ?? this.liveTranscript,
      soundLevel: soundLevel ?? this.soundLevel,
      elapsedMs: elapsedMs ?? this.elapsedMs,
      completedResults: completedResults ?? this.completedResults,
      phase: phase ?? this.phase,
      challenge: clearChallenge ? null : (challenge ?? this.challenge),
      submissionResult: clearSubmission
          ? null
          : (submissionResult ?? this.submissionResult),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PronounceGameController extends StateNotifier<PronounceGameState> {
  PronounceGameController({
    required MicPermissionService permissionService,
    required SpeechRecognizerClient recognizer,
    required PronunciationTtsClient ttsClient,
    required PronounceWordScorer wordScorer,
    required PronounceCompareRepository repository,
    required SpeakUpUser? Function() readUser,
    required Future<void> Function() onLeaderboardUpdated,
  }) : _permissionService = permissionService,
       _recognizer = recognizer,
       _ttsClient = ttsClient,
       _wordScorer = wordScorer,
       _repository = repository,
       _readUser = readUser,
       _onLeaderboardUpdated = onLeaderboardUpdated,
       super(const PronounceGameState());

  final MicPermissionService _permissionService;
  final SpeechRecognizerClient _recognizer;
  final PronunciationTtsClient _ttsClient;
  final PronounceWordScorer _wordScorer;
  final PronounceCompareRepository _repository;
  final SpeakUpUser? Function() _readUser;
  final Future<void> Function() _onLeaderboardUpdated;

  Stopwatch? _stopwatch;
  double? _lastConfidence;
  int _bestDurationMs = 0;
  String _bestTranscript = '';

  @override
  void dispose() {
    _recognizer.cancelListening();
    super.dispose();
  }

  Future<void> startRound({ChallengeMatch? challenge, int? seed}) async {
    _stopwatch = null;
    _lastConfidence = null;
    _bestDurationMs = 0;
    _bestTranscript = '';

    state = PronounceGameState(
      isLoadingWords: true,
      challenge: challenge,
    );

    try {
      final bank = await _repository.fetchWordBank();
      if (!mounted) return;
      final words = PronounceWordBank.pickRoundWords(
        bank,
        wordIds: challenge?.wordIds,
        seed: seed ?? DateTime.now().millisecondsSinceEpoch,
      );
      state = PronounceGameState(
        words: words,
        isLoadingWords: false,
        currentIndex: 0,
        attemptsOnCurrentWord: 0,
        phase: PronounceGamePhase.ready,
        challenge: challenge,
      );
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        context: 'PronounceGameController.startRound',
        stackTrace: st,
      );
      if (!mounted) return;
      state = PronounceGameState(
        words: const <PronounceWord>[],
        isLoadingWords: false,
        challenge: challenge,
        errorMessage: classified.userMessage,
      );
    }
  }

  Future<MicPermissionOutcome> checkMicPermission() =>
      _permissionService.checkStatus();

  Future<MicPermissionOutcome> requestMicPermission() =>
      _permissionService.requestPermission();

  Future<void> openAppSettingsPage() => _permissionService.openSettings();

  Future<void> speakCurrentWord() async {
    final word = state.currentWord;
    if (word == null) return;
    await _ttsClient.speak(word.word);
  }

  Future<void> startRecording() async {
    if (state.attemptsOnCurrentWord >= PronounceRules.maxAttemptsPerWord) {
      state = state.copyWith(
        errorMessage: 'No retries left for this word. Tap Next word to continue.',
      );
      return;
    }

    state = state.copyWith(clearError: true);
    final available = await _recognizer.initialize(
      onStatus: (_) {},
      onError: (msg) {
        if (!mounted || state.phase != PronounceGamePhase.recording) return;
        state = state.copyWith(
          errorMessage: 'Mic issue: $msg. Tap stop to score what was heard.',
        );
      },
    );

    if (!available) {
      state = state.copyWith(
        errorMessage:
            'Speech recognition is unavailable on this device. Check Google Speech Services.',
      );
      return;
    }

    _lastConfidence = null;
    _stopwatch = Stopwatch()..start();

    state = state.copyWith(
      phase: PronounceGamePhase.recording,
      liveTranscript: '',
      soundLevel: 0,
      clearError: true,
    );

    await _recognizer.startListening(
      onResult: (transcript, confidence, _) {
        if (!mounted || state.phase != PronounceGamePhase.recording) return;
        if (confidence != null) {
          _lastConfidence = confidence;
        }
        state = state.copyWith(liveTranscript: transcript);
      },
      onSoundLevel: (level) {
        if (!mounted || state.phase != PronounceGamePhase.recording) return;
        final normalized = ((level + 2.0) / 12.0).clamp(0.05, 1.0);
        state = state.copyWith(soundLevel: normalized);
      },
    );
  }

  Future<void> stopAndScore() async {
    if (state.phase != PronounceGamePhase.recording) return;
    final word = state.currentWord;
    if (word == null) return;

    _stopwatch?.stop();
    final durationMs = math.max(
      250,
      _stopwatch?.elapsedMilliseconds ?? 800,
    );

    state = state.copyWith(phase: PronounceGamePhase.scoring);
    await _recognizer.stopListening();

    final transcript = state.liveTranscript.trim();
    final score = await _wordScorer.scoreWordAttempt(
      target: word,
      transcript: transcript,
      durationMs: durationMs,
      confidence: _lastConfidence,
    );

    if (!mounted) return;
    final nextAttempts = state.attemptsOnCurrentWord + 1;
    final prevBest = state.bestScoreForCurrentWord;
    final isNewBest = prevBest == null || score >= prevBest;
    if (isNewBest) {
      _bestDurationMs = durationMs;
      _bestTranscript = transcript;
    }

    state = state.copyWith(
      attemptsOnCurrentWord: nextAttempts,
      bestScoreForCurrentWord: isNewBest ? score : prevBest,
      lastAttemptScore: score,
      lastTranscript: transcript,
      elapsedMs: durationMs,
      phase: PronounceGamePhase.wordFeedback,
    );
  }

  Future<void> confirmAndAdvance() async {
    final word = state.currentWord;
    final bestScore = state.bestScoreForCurrentWord;
    if (word == null || bestScore == null) return;

    final result = WordRoundResult(
      wordId: word.id,
      word: word.word,
      transcript: _bestTranscript,
      score: bestScore,
      retriesUsed: math.max(0, state.attemptsOnCurrentWord - 1),
      durationMs: _bestDurationMs > 0 ? _bestDurationMs : 500,
      isLiveRecording: true,
    );

    final updatedResults = [...state.completedResults, result];

    if (state.currentIndex + 1 < state.words.length) {
      _bestDurationMs = 0;
      _bestTranscript = '';
      state = state.copyWith(
        completedResults: updatedResults,
        currentIndex: state.currentIndex + 1,
        attemptsOnCurrentWord: 0,
        clearBestScore: true,
        clearLastScore: true,
        lastTranscript: '',
        liveTranscript: '',
        phase: PronounceGamePhase.ready,
        clearError: true,
      );
      return;
    }

    // All 10 words finished — submit server-validated round score.
    state = state.copyWith(
      completedResults: updatedResults,
      phase: PronounceGamePhase.submitting,
      clearError: true,
    );

    try {
      final user = _readUser();
      if (user == null) {
        throw StateError('Please sign in to submit your round score.');
      }

      final submission = await _repository.submitRound(
        user: user,
        wordResults: updatedResults,
        challengeId: state.challenge?.id,
      );
      await _onLeaderboardUpdated();

      if (!mounted) return;
      state = state.copyWith(
        phase: PronounceGamePhase.summary,
        submissionResult: submission,
        challenge: submission.updatedChallenge ?? state.challenge,
      );
    } catch (_) {
      if (!mounted) return;
      final fallbackTotal =
          updatedResults.fold<int>(0, (sum, w) => sum + w.score);
      state = state.copyWith(
        phase: PronounceGamePhase.summary,
        submissionResult: RoundSubmissionResult(
          roundTotal: fallbackTotal,
          averageScore:
              (fallbackTotal / PronounceRules.wordsPerRound).round(),
          dailyScore: fallbackTotal,
          weeklyScore: fallbackTotal,
        ),
        errorMessage:
            'Score calculated locally; could not sync with leaderboard server.',
      );
    }
  }
}

final pronounceGameControllerProvider =
    StateNotifierProvider.autoDispose<PronounceGameController, PronounceGameState>(
  (ref) {
    return PronounceGameController(
      permissionService: ref.watch(micPermissionServiceProvider),
      recognizer: ref.watch(speechRecognizerClientProvider),
      ttsClient: ref.watch(pronunciationTtsClientProvider),
      wordScorer: ref.watch(pronounceWordScorerProvider),
      repository: ref.watch(pronounceRepositoryProvider),
      readUser: () => ref.read(authStateProvider).valueOrNull?.user,
      onLeaderboardUpdated: () =>
          ref.read(pronounceLeaderboardProvider.notifier).load(),
    );
  },
);
