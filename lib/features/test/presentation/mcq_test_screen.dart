import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/app_utils.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../speaking/domain/speech_recognition_service.dart';
import '../../speaking/presentation/speaking_controller.dart';
import '../data/mcq_repository_impl.dart';
import '../domain/mcq_question.dart';
import '../domain/mcq_scorer.dart';
import '../domain/mcq_test_result.dart';
import 'test_result_screen.dart';

/// Reusable MCQ assessment runner matching the Stitch MCQ Test design.
///
/// Can be used for the 25-question Placement Test or any short lesson quiz
/// by passing a custom [questions] list. Hides bottom navigation because it
/// renders its own full-screen [Scaffold].
class McqTestScreen extends ConsumerStatefulWidget {
  const McqTestScreen({
    super.key,
    required this.questions,
    required this.title,
    this.isPlacementTest = false,
    this.testId,
    this.testType,
    this.questionDurationSeconds = 30,
    this.passThresholdPercent,
    this.initialIndex = 0,
    this.initialSelectedAnswers = const <int, int?>{},
    this.initialTimedOutIndices = const <int>{},
    this.onSaveProgress,
    this.onExit,
    this.onResultReady,
    this.onTestCompleted,
  });

  /// Questions presented in sequence.
  final List<McqQuestion> questions;

  /// Title shown in the result record and exit confirmation.
  final String title;

  /// When true, updates the student's placement level on completion.
  final bool isPlacementTest;

  /// Optional deterministic test ID (e.g. `daily_2026-12-11`).
  final String? testId;

  /// Optional canonical test type (`placement`, `daily_test`, or `quiz`).
  final String? testType;

  /// Seconds allowed per question before auto-advancing.
  final int questionDurationSeconds;

  /// Optional minimum percentage required to pass a lesson quiz (e.g., 60).
  final int? passThresholdPercent;

  /// Optional starting question index when resuming an in-progress test.
  final int initialIndex;

  /// Previously selected answers keyed by question index.
  final Map<int, int?> initialSelectedAnswers;

  /// Previously timed-out question indices.
  final Set<int> initialTimedOutIndices;

  /// Optional persistence hook invoked as answers change or before exiting.
  final Future<void> Function(
    int currentIndex,
    Map<int, int?> selectedAnswers,
    Set<int> timedOutIndices,
  )? onSaveProgress;

  /// Optional custom exit callback (e.g., sign-out or router pop).
  final VoidCallback? onExit;

  /// Optional callback invoked when evaluation completes instead of pushing
  /// [TestResultScreen] internally.
  final void Function(McqTestResult result)? onResultReady;

  /// Side-effect callback invoked upon test completion while still displaying
  /// [TestResultScreen] inside this widget.
  final void Function(McqTestResult result)? onTestCompleted;

  @override
  ConsumerState<McqTestScreen> createState() => _McqTestScreenState();
}

class _McqTestScreenState extends ConsumerState<McqTestScreen> {
  static const List<String> _optionLetters = ['A', 'B', 'C', 'D'];
  static const int _maxListeningReplays = 2;

  int _currentIndex = 0;
  final Map<int, int?> _selectedAnswers = <int, int?>{};
  final Set<int> _timedOutIndices = <int>{};
  final Set<int> _autoPlayedListeningIndices = <int>{};
  final Map<int, int> _replaysUsedByQuestion = <int, int>{};

  late int _secondsRemaining;
  Timer? _countdownTimer;
  bool _isSubmitting = false;
  bool _hasSubmitted = false;
  McqTestResult? _completedResult;

  @override
  void initState() {
    super.initState();
    if (widget.questions.isNotEmpty) {
      _currentIndex =
          widget.initialIndex.clamp(0, widget.questions.length - 1);
      _selectedAnswers.addAll(widget.initialSelectedAnswers);
      _timedOutIndices.addAll(widget.initialTimedOutIndices);
    }
    _secondsRemaining = widget.questionDurationSeconds;
    if (widget.questions.isNotEmpty) {
      _startQuestionTimer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _autoPlayListeningIfNeeded();
        }
      });
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    unawaited(_stopListeningAudio());
    super.dispose();
  }

  Future<void> _stopListeningAudio() async {
    try {
      await ref.read(pronunciationTtsClientProvider).stop();
    } catch (_) {}
  }

  Future<void> _speakListeningAudio(String audioText) async {
    if (audioText.trim().isEmpty) return;
    try {
      await ref.read(pronunciationTtsClientProvider).speak(
            audioText.trim(),
            locale: SpeechLocaleOption.enIn,
          );
    } catch (_) {}
  }

  void _autoPlayListeningIfNeeded() {
    if (_completedResult != null || _currentIndex >= widget.questions.length) {
      return;
    }
    final current = widget.questions[_currentIndex];
    final spoken = (current.audioText ?? '').trim();
    if (current.section == McqSection.listening &&
        spoken.isNotEmpty &&
        _autoPlayedListeningIndices.add(_currentIndex)) {
      unawaited(_speakListeningAudio(spoken));
    }
  }

  void _replayListeningAudio(McqQuestion question) {
    final spoken = (question.audioText ?? '').trim();
    if (spoken.isEmpty) return;
    final used = _replaysUsedByQuestion[_currentIndex] ?? 0;
    if (used >= _maxListeningReplays) return;
    setState(() {
      _replaysUsedByQuestion[_currentIndex] = used + 1;
    });
    unawaited(_speakListeningAudio(spoken));
  }

  void _startQuestionTimer() {
    _countdownTimer?.cancel();
    setState(() {
      _secondsRemaining = widget.questionDurationSeconds;
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        _handleTimeout();
      } else {
        setState(() {
          _secondsRemaining -= 1;
        });
      }
    });
  }

  void _handleTimeout() {
    if (_isSubmitting || _completedResult != null) return;
    _timedOutIndices.add(_currentIndex);
    _advanceOrSubmit();
  }

  void _persistProgressBestEffort() {
    final cb = widget.onSaveProgress;
    if (cb == null) return;
    unawaited(
      cb(
        _currentIndex,
        Map<int, int?>.from(_selectedAnswers),
        Set<int>.from(_timedOutIndices),
      ),
    );
  }

  void _selectOption(int optionIndex) {
    if (_isSubmitting) return;
    setState(() {
      _selectedAnswers[_currentIndex] = optionIndex;
    });
    _persistProgressBestEffort();
  }

  Future<void> _advanceOrSubmit() async {
    unawaited(_stopListeningAudio());
    if (_currentIndex < widget.questions.length - 1) {
      setState(() {
        _currentIndex += 1;
      });
      _persistProgressBestEffort();
      _startQuestionTimer();
      _autoPlayListeningIfNeeded();
      return;
    }

    await _submitTest();
  }

  Future<void> _submitTest() async {
    if (_isSubmitting || _hasSubmitted || _completedResult != null) return;
    _hasSubmitted = true;
    _countdownTimer?.cancel();
    unawaited(_stopListeningAudio());
    setState(() => _isSubmitting = true);

    final result = McqScorer.evaluate(
      questions: widget.questions,
      selectedAnswers: _selectedAnswers,
      timedOutIndices: _timedOutIndices,
      title: widget.title,
      isPlacementTest: widget.isPlacementTest,
      testId: widget.testId,
      testType: widget.testType,
    );

    final uid = ref.read(authStateProvider).valueOrNull?.user.uid ?? '';
    try {
      await ref.read(mcqRepositoryProvider).saveTestResult(
            uid: uid,
            result: result,
          );
    } catch (_) {
      // Allow viewing results even if Firestore persistence fails temporarily.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Result calculated, but cloud sync could not complete right now.',
            ),
          ),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _completedResult = result;
    });

    widget.onTestCompleted?.call(result);
    widget.onResultReady?.call(result);
  }

  Future<void> _confirmExit() async {
    final supportsResume = widget.onSaveProgress != null;
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(supportsResume ? 'Save & Exit ${widget.title}?' : 'Exit ${widget.title}?'),
        content: Text(
          supportsResume
              ? 'Your progress at Question ${_currentIndex + 1} will be saved so you can resume from the same question when you return.'
              : 'Your current answers will not be saved if you exit now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor:
                  supportsResume ? AppColors.accentTeal : AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: Text(supportsResume ? 'Save & Exit' : 'Exit'),
          ),
        ],
      ),
    );

    if (shouldExit == true && mounted) {
      _countdownTimer?.cancel();
      if (supportsResume) {
        try {
          await widget.onSaveProgress!(
            _currentIndex,
            Map<int, int?>.from(_selectedAnswers),
            Set<int>.from(_timedOutIndices),
          );
        } catch (_) {}
      }
      if (!mounted) return;
      unawaited(_stopListeningAudio());
      if (widget.onExit != null) {
        widget.onExit!();
      } else {
        Navigator.of(context).maybePop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.questions.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text(widget.title)),
        body: const Center(
          child: Text('No questions available for this quiz.'),
        ),
      );
    }

    if (_completedResult != null && widget.onResultReady == null) {
      return TestResultScreen(
        result: _completedResult!,
        passThresholdPercent: widget.passThresholdPercent,
        onRetry: () {
          setState(() {
            _currentIndex = 0;
            _selectedAnswers.clear();
            _timedOutIndices.clear();
            _autoPlayedListeningIndices.clear();
            _replaysUsedByQuestion.clear();
            _completedResult = null;
          });
          _startQuestionTimer();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _autoPlayListeningIfNeeded();
            }
          });
        },
        onPrimaryAction: () async {
          if (widget.isPlacementTest) {
            final router = GoRouter.maybeOf(context);
            final uid = ref.read(authStateProvider).valueOrNull?.user.uid ?? '';
            await ref
                .read(authControllerProvider.notifier)
                .completePlacementTest(
                  uid: uid,
                  level: _completedResult!.level,
                );
            ref.invalidate(latestPlacementResultProvider);
            ref.invalidate(lastPlacementDateProvider);
            if (mounted) {
              router?.go(AppRoutes.home);
            }
          } else if (mounted) {
            Navigator.of(context).maybePop();
          }
        },
      );
    }

    final question = widget.questions[_currentIndex];
    final total = widget.questions.length;
    final selectedIndex = _selectedAnswers[_currentIndex];
    final isLastQuestion = _currentIndex == total - 1;
    final progressValue = (_currentIndex + 1) / total;
    final textTheme = Theme.of(context).textTheme;
    final isUrgent = _secondsRemaining <= 5;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Bar: Question X of Y, 30s Timer Pill, Close Icon
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Question ${_currentIndex + 1} of $total',
                        key: const Key('mcq_progress_label'),
                        style: textTheme.labelLarge?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            key: const Key('mcq_timer_chip'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isUrgent
                                  ? AppColors.errorContainer
                                  : AppColors.orangeContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.timer_outlined,
                                  size: 16,
                                  color: isUrgent
                                      ? AppColors.onErrorContainer
                                      : AppColors.onOrangeContainer,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  AppUtils.formatDurationSeconds(
                                    _secondsRemaining,
                                  ),
                                  style: textTheme.labelMedium?.copyWith(
                                    color: isUrgent
                                        ? AppColors.onErrorContainer
                                        : AppColors.onOrangeContainer,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Material(
                            color: AppColors.surface,
                            shape: const CircleBorder(
                              side: BorderSide(color: AppColors.border),
                            ),
                            child: InkWell(
                              key: const Key('mcq_close_button'),
                              customBorder: const CircleBorder(),
                              onTap: _isSubmitting ? null : _confirmExit,
                              child: const SizedBox(
                                width: 40,
                                height: 40,
                                child: Icon(
                                  Icons.close_rounded,
                                  color: AppColors.primary,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Linear Progress Bar
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: progressValue,
                      minHeight: 10,
                      backgroundColor: AppColors.surfaceVariant,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.accentTeal,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Center Question Card + 4 Options
                  Expanded(
                    child: SingleChildScrollView(
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius:
                              BorderRadius.circular(AppConstants.cardRadius),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.06),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    question.section.promptHint,
                                    style: textTheme.labelMedium?.copyWith(
                                      color: AppColors.tealText,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceVariant,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    question.section.label,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (question.section == McqSection.listening &&
                                (question.audioText?.trim().isNotEmpty ??
                                    false)) ...[
                              _ListeningAudioCard(
                                replaysRemaining: (_maxListeningReplays -
                                        (_replaysUsedByQuestion[_currentIndex] ??
                                            0))
                                    .clamp(0, _maxListeningReplays),
                                maxReplays: _maxListeningReplays,
                                onPlayReplay: () =>
                                    _replayListeningAudio(question),
                              ),
                              const SizedBox(height: 16),
                            ],
                            Text(
                              question.section == McqSection.listening &&
                                      (question.audioText?.trim().isNotEmpty ??
                                          false) &&
                                      question.question.trim() ==
                                          question.audioText!.trim()
                                  ? 'Listen carefully and choose the best answer.'
                                  : question.question,
                              key: const Key('mcq_question_text'),
                              style: textTheme.titleLarge?.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 24),
                            for (var i = 0; i < question.options.length; i++) ...[
                              _OptionTile(
                                key: Key('mcq_option_$i'),
                                letter: i < _optionLetters.length
                                    ? _optionLetters[i]
                                    : '${i + 1}',
                                text: question.options[i],
                                isSelected: selectedIndex == i,
                                onTap: _isSubmitting
                                    ? null
                                    : () => _selectOption(i),
                              ),
                              if (i < question.options.length - 1)
                                const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Bottom Next / Submit Button (Primary Navy)
                  ElevatedButton(
                    key: const Key('mcq_next_submit_button'),
                    onPressed: (_isSubmitting || selectedIndex == null)
                        ? null
                        : _advanceOrSubmit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          AppColors.primary.withValues(alpha: 0.35),
                      disabledForegroundColor:
                          Colors.white.withValues(alpha: 0.8),
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 24,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                isLastQuestion ? 'Submit' : 'Next',
                                style: textTheme.labelLarge?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                isLastQuestion
                                    ? Icons.check_rounded
                                    : Icons.arrow_forward_rounded,
                                size: 20,
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    super.key,
    required this.letter,
    required this.text,
    required this.isSelected,
    required this.onTap,
  });

  final String letter;
  final String text;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.tealContainer : AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.accentTeal : AppColors.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accentTeal
                    : AppColors.surfaceVariant,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                letter,
                style: textTheme.labelMedium?.copyWith(
                  color: isSelected
                      ? AppColors.onAccentTeal
                      : AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: textTheme.bodyLarge?.copyWith(
                  color: isSelected
                      ? AppColors.onTealContainer
                      : AppColors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (isSelected) ...[
              const SizedBox(width: 8),
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.tealText,
                size: 22,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ListeningAudioCard extends StatelessWidget {
  const _ListeningAudioCard({
    required this.replaysRemaining,
    required this.maxReplays,
    required this.onPlayReplay,
  });

  final int replaysRemaining;
  final int maxReplays;
  final VoidCallback onPlayReplay;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final canReplay = replaysRemaining > 0;

    return Container(
      key: const Key('listening_audio_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.tealContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.accentTeal.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColors.accentTeal,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.volume_up_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Listening audio',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.onTealContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  canReplay
                      ? 'Plays automatically ($replaysRemaining/$maxReplays replays left)'
                      : 'Replay limit reached (0/$maxReplays left)',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.onTealContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const Key('listening_play_replay_button'),
            onPressed: canReplay ? onPlayReplay : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: Text(canReplay ? 'Replay ($replaysRemaining)' : 'Maxed'),
          ),
        ],
      ),
    );
  }
}
