import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../speaking/data/speech_services.dart';
import '../domain/pronounce_models.dart';
import 'pronounce_compare_controller.dart';

/// 10-word Pronounce and Compare live-recording game & 1v1 challenge arena.
class PronounceGameScreen extends ConsumerStatefulWidget {
  const PronounceGameScreen({super.key, this.challenge});

  final ChallengeMatch? challenge;

  @override
  ConsumerState<PronounceGameScreen> createState() =>
      _PronounceGameScreenState();
}

class _PronounceGameScreenState extends ConsumerState<PronounceGameScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref
            .read(pronounceGameControllerProvider.notifier)
            .startRound(challenge: widget.challenge);
      }
    });
  }

  Future<void> _handleMicTap(PronounceGameState state) async {
    final controller = ref.read(pronounceGameControllerProvider.notifier);

    if (state.phase == PronounceGamePhase.recording) {
      await controller.stopAndScore();
      return;
    }

    final permission = await controller.checkMicPermission();
    if (permission == MicPermissionOutcome.granted) {
      await controller.startRecording();
      return;
    }

    if (!mounted) return;
    if (permission == MicPermissionOutcome.permanentlyDenied) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Enable microphone in Settings'),
          content: const Text(
            'Pronounce and Compare requires live microphone recording. Enable Microphone access in system settings to play.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                await controller.openAppSettingsPage();
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
      return;
    }

    final shouldRequest = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Live recording required'),
        content: const Text(
          'SpeakUp scores your live spoken pronunciation fairly for the leaderboard. Allow microphone access to record each word.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            key: const Key('pnc_allow_mic_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Allow microphone'),
          ),
        ],
      ),
    );

    if (shouldRequest != true) return;
    final granted = await controller.requestMicPermission();
    if (granted == MicPermissionOutcome.granted) {
      await controller.startRecording();
    }
  }

  @override
  Widget build(BuildContext context) {
    final gameState = ref.watch(pronounceGameControllerProvider);
    final currentUid =
        ref.watch(authStateProvider).valueOrNull?.user.uid ?? 'guest';
    final textTheme = Theme.of(context).textTheme;

    if (gameState.isLoadingWords) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.accentTeal),
        ),
      );
    }

    if (gameState.words.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          surfaceTintColor: Colors.transparent,
          title: const Text('Pronounce & Compare'),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  gameState.errorMessage != null
                      ? Icons.error_outline_rounded
                      : Icons.record_voice_over_outlined,
                  size: 44,
                  color: gameState.errorMessage != null
                      ? AppColors.error
                      : AppColors.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  gameState.errorMessage ??
                      'No pronunciation words are published yet. Import words via /tools to start playing.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref
                      .read(pronounceGameControllerProvider.notifier)
                      .startRound(challenge: widget.challenge),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (gameState.phase == PronounceGamePhase.summary) {
      return _RoundSummaryView(
        state: gameState,
        currentUid: currentUid,
        onDone: () => Navigator.of(context).pop(),
      );
    }

    final word = gameState.currentWord!;
    final totalWords = gameState.words.length;
    final progress = (gameState.currentIndex + 1) / totalWords;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          gameState.challenge != null
              ? '1v1 vs ${gameState.challenge!.challengerUid == currentUid ? (gameState.challenge!.opponentName ?? "Friend") : gameState.challenge!.challengerName}'
              : 'Pronounce & Compare',
          style: textTheme.titleMedium?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.tealContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${gameState.runningTotal} pts',
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.onTealContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Word ${gameState.currentIndex + 1} of $totalWords',
                    style: textTheme.labelLarge?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: gameState.retriesRemaining > 0
                          ? AppColors.orangeContainer
                          : AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      gameState.retriesRemaining > 0
                          ? 'Retries left: ${gameState.retriesRemaining}'
                          : 'No retries left',
                      key: const Key('pnc_retries_badge'),
                      style: textTheme.labelSmall?.copyWith(
                        color: gameState.retriesRemaining > 0
                            ? AppColors.onOrangeContainer
                            : AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: AppColors.surfaceVariant,
                  color: AppColors.accentTeal,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.05),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Live recording only',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      word.word,
                      key: const Key('pnc_target_word'),
                      textAlign: TextAlign.center,
                      style: textTheme.headlineMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          word.phonetic,
                          style: textTheme.titleSmall?.copyWith(
                            color: AppColors.tealText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          key: const Key('pnc_speak_word_button'),
                          onPressed: () => ref
                              .read(pronounceGameControllerProvider.notifier)
                              .speakCurrentWord(),
                          icon: const Icon(
                            Icons.volume_up_rounded,
                            color: AppColors.accentTeal,
                          ),
                          tooltip: 'Hear pronunciation',
                        ),
                      ],
                    ),
                    const Divider(height: 24, color: AppColors.border),
                    Text(
                      word.tip,
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '"${word.example}"',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.primary,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              if (gameState.errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  gameState.errorMessage!,
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: AppColors.error),
                ),
              ],
              const Spacer(),
              if (gameState.phase == PronounceGamePhase.scoring ||
                  gameState.phase == PronounceGamePhase.submitting)
                const Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: AppColors.accentTeal),
                      SizedBox(height: 10),
                      Text('Scoring your pronunciation...'),
                    ],
                  ),
                )
              else if (gameState.phase == PronounceGamePhase.wordFeedback)
                _WordFeedbackPanel(
                  bestScore: gameState.bestScoreForCurrentWord ?? 0,
                  lastScore: gameState.lastAttemptScore ?? 0,
                  heardTranscript: gameState.lastTranscript,
                  canRetry: gameState.canRetry,
                  isLastWord: gameState.currentIndex + 1 == totalWords,
                  onRetry: () => _handleMicTap(gameState),
                  onNext: () => ref
                      .read(pronounceGameControllerProvider.notifier)
                      .confirmAndAdvance(),
                )
              else
                Column(
                  children: [
                    if (gameState.phase == PronounceGamePhase.recording)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          gameState.liveTranscript.isEmpty
                              ? 'Listening... speak "${word.word}" clearly'
                              : '"${gameState.liveTranscript}"',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    GestureDetector(
                      key: const Key('pnc_mic_button'),
                      onTap: () => _handleMicTap(gameState),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 82,
                        height: 82,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color:
                              gameState.phase == PronounceGamePhase.recording
                              ? AppColors.error
                              : AppColors.accentTeal,
                          boxShadow: [
                            BoxShadow(
                              color:
                                  (gameState.phase ==
                                              PronounceGamePhase.recording
                                          ? AppColors.error
                                          : AppColors.accentTeal)
                                      .withValues(alpha: 0.35),
                              blurRadius:
                                  gameState.phase ==
                                      PronounceGamePhase.recording
                                  ? 24
                                  : 12,
                            ),
                          ],
                        ),
                        child: Icon(
                          gameState.phase == PronounceGamePhase.recording
                              ? Icons.stop_rounded
                              : Icons.mic_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      gameState.phase == PronounceGamePhase.recording
                          ? 'Tap stop when finished'
                          : 'Tap mic & say "${word.word}"',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WordFeedbackPanel extends StatelessWidget {
  const _WordFeedbackPanel({
    required this.bestScore,
    required this.lastScore,
    required this.heardTranscript,
    required this.canRetry,
    required this.isLastWord,
    required this.onRetry,
    required this.onNext,
  });

  final int bestScore;
  final int lastScore;
  final String heardTranscript;
  final bool canRetry;
  final bool isLastWord;
  final VoidCallback onRetry;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                key: const Key('pnc_word_score'),
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: bestScore >= 70
                      ? AppColors.tealContainer
                      : AppColors.orangeContainer,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$bestScore',
                  style: textTheme.titleLarge?.copyWith(
                    color: bestScore >= 70
                        ? AppColors.onTealContainer
                        : AppColors.onOrangeContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bestScore >= 85
                          ? 'Excellent clarity!'
                          : bestScore >= 65
                          ? 'Good effort!'
                          : 'Keep practicing!',
                      style: textTheme.titleSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      heardTranscript.isEmpty
                          ? 'No speech captured (Score: $lastScore/100)'
                          : 'Heard: "$heardTranscript" · Best kept: $bestScore/100',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('pnc_retry_button'),
                  onPressed: canRetry ? onRetry : null,
                  child: Text(canRetry ? 'Retry word' : 'Retry used'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: const Key('pnc_next_word_button'),
                  onPressed: onNext,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentTeal,
                    foregroundColor: AppColors.onAccentTeal,
                  ),
                  child: Text(isLastWord ? 'Finish round' : 'Next word'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundSummaryView extends StatelessWidget {
  const _RoundSummaryView({
    required this.state,
    required this.currentUid,
    required this.onDone,
  });

  final PronounceGameState state;
  final String currentUid;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final sub = state.submissionResult;
    final total = sub?.roundTotal ?? state.runningTotal;
    final avg = sub?.averageScore ?? (total / 10).round();
    final match = state.challenge;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: const Text('Round Complete'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.tealText],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.emoji_events_rounded,
                  size: 42,
                  color: AppColors.highlightOrange,
                ),
                const SizedBox(height: 8),
                Text(
                  '$total / 1,000 pts',
                  key: const Key('pnc_summary_total'),
                  style: textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Average accuracy: $avg / 100',
                  style: textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          if (match != null) ...[
            const SizedBox(height: 16),
            _ChallengeComparisonCard(match: match, currentUid: currentUid),
          ],
          const SizedBox(height: 20),
          Text(
            'Word Breakdown',
            style: textTheme.titleMedium?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < state.completedResults.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: AppColors.border),
                  ListTile(
                    dense: true,
                    title: Text(
                      state.completedResults[i].word,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      state.completedResults[i].transcript.isEmpty
                          ? 'No audio'
                          : 'Heard: "${state.completedResults[i].transcript}"',
                    ),
                    trailing: Text(
                      '${state.completedResults[i].score}/100',
                      style: textTheme.titleSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('pnc_summary_done_button'),
            onPressed: onDone,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
              padding: const EdgeInsets.symmetric(vertical: 15),
            ),
            child: const Text(
              'Back to Leaderboard',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChallengeComparisonCard extends StatelessWidget {
  const _ChallengeComparisonCard({
    required this.match,
    required this.currentUid,
  });

  final ChallengeMatch match;
  final String currentUid;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final iWon = match.isCompleted && match.winnerUid == currentUid;
    final isTie = match.isCompleted && match.winnerUid == 'tie';

    return Container(
      key: const Key('pnc_1v1_result_card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accentTeal),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            match.isCompleted
                ? (iWon
                    ? 'You won the 1v1 challenge!'
                    : isTie
                    ? 'Tie match!'
                    : '${match.challengerUid == currentUid ? (match.opponentName ?? "Opponent") : match.challengerName} won!')
                : 'Score submitted! Share code ${match.inviteCode}',
            textAlign: TextAlign.center,
            style: textTheme.titleMedium?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Text(match.challengerName, style: textTheme.labelMedium),
                    const SizedBox(height: 4),
                    Text(
                      '${match.challengerTotal} pts',
                      style: textTheme.titleLarge?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Text('VS', style: TextStyle(fontWeight: FontWeight.w700)),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      match.opponentName ?? 'Opponent',
                      style: textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      match.opponentSubmitted
                          ? '${match.opponentTotal} pts'
                          : 'Waiting...',
                      style: textTheme.titleLarge?.copyWith(
                        color: AppColors.tealText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!match.isCompleted) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => SharePlus.instance.share(
                ShareParams(
                  text:
                      'Beat my SpeakUp 1v1 score using invite code ${match.inviteCode}!',
                ),
              ),
              icon: const Icon(Icons.share_rounded, size: 18),
              label: const Text('Share invite code'),
            ),
          ],
        ],
      ),
    );
  }
}
