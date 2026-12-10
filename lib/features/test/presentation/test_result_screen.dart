import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../domain/mcq_scorer.dart';
import '../domain/mcq_test_result.dart';

/// Stitch-matched Test Result screen showing score out of 50 (or total),
/// level badge, section-wise marks, expandable answer explanations, and CTA.
class TestResultScreen extends StatefulWidget {
  const TestResultScreen({
    super.key,
    required this.result,
    required this.onPrimaryAction,
    this.primaryActionLabel,
    this.passThresholdPercent,
    this.onRetry,
  });

  final McqTestResult result;
  final Future<void> Function() onPrimaryAction;
  final String? primaryActionLabel;
  final int? passThresholdPercent;
  final VoidCallback? onRetry;

  @override
  State<TestResultScreen> createState() => _TestResultScreenState();
}

class _TestResultScreenState extends State<TestResultScreen> {
  static const List<String> _letters = ['A', 'B', 'C', 'D'];
  bool _showReview = true;
  bool _isFinishing = false;

  Future<void> _handlePrimaryTap() async {
    if (_isFinishing) return;
    setState(() => _isFinishing = true);
    try {
      await widget.onPrimaryAction();
    } finally {
      if (mounted) {
        setState(() => _isFinishing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final textTheme = Theme.of(context).textTheme;
    final threshold = widget.passThresholdPercent;
    final failedPassGate = threshold != null && result.percentage < threshold;
    final ctaLabel = widget.primaryActionLabel ??
        (result.isPlacementTest
            ? 'Start my learning plan'
            : (failedPassGate ? 'Back to Home' : 'Done'));

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header: "Test results" + Level Badge
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Test results',
                        style: textTheme.headlineSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      _LevelBadge(level: result.level),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Circular Score Ring Card
                  _ElevatedCard(
                    child: Column(
                      children: [
                        SizedBox(
                          width: 144,
                          height: 144,
                          child: CustomPaint(
                            painter: _ScoreRingPainter(
                              progress: result.progressRatio,
                            ),
                            child: Center(
                              child: Text(
                                '${result.totalEarnedMarks} / ${result.totalPossibleMarks}',
                                key: const Key('result_total_score'),
                                style: textTheme.headlineSmall?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          McqScorer.headlineForLevel(result.level),
                          style: textTheme.titleLarge?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          result.isPlacementTest
                              ? 'You placed at the ${result.level} level. Your learning plan is ready.'
                              : 'You scored ${result.totalEarnedMarks} out of ${result.totalPossibleMarks} (${result.percentage}%).',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyLarge?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (threshold != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            key: const Key('quiz_pass_gate_banner'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: failedPassGate
                                  ? AppColors.errorContainer
                                  : AppColors.successContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              failedPassGate
                                  ? 'Need $threshold% or higher to complete this lesson and unlock the next one. Review answers below and retry!'
                                  : 'Passed ($threshold%+ required)! Lesson marked completed.',
                              textAlign: TextAlign.center,
                              style: textTheme.bodySmall?.copyWith(
                                color: failedPassGate
                                    ? AppColors.onErrorContainer
                                    : AppColors.onSuccessContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Section-wise Marks Breakdown
                  Text(
                    'Section breakdown',
                    style: textTheme.titleLarge?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ElevatedCard(
                    child: Column(
                      children: [
                        for (var i = 0;
                            i < result.sectionScores.length;
                            i++) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                result.sectionScores[i].section.label,
                                style: textTheme.bodyLarge?.copyWith(
                                  color: AppColors.primary,
                                ),
                              ),
                              Text(
                                '${result.sectionScores[i].earnedMarks}/${result.sectionScores[i].totalMarks}',
                                key: Key(
                                  'section_score_${result.sectionScores[i].section.key}',
                                ),
                                style: textTheme.labelLarge?.copyWith(
                                  color: AppColors.tealText,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (i < result.sectionScores.length - 1) ...[
                            const SizedBox(height: 12),
                            const Divider(height: 1, color: AppColors.border),
                            const SizedBox(height: 12),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Answer Key + Review Answers Toggle
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Answer key',
                        style: textTheme.titleLarge?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextButton(
                        key: const Key('toggle_review_answers_button'),
                        onPressed: () =>
                            setState(() => _showReview = !_showReview),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.tealText,
                        ),
                        child: Text(
                          _showReview ? 'Hide answers' : 'Review answers',
                          style: textTheme.labelMedium?.copyWith(
                            color: AppColors.tealText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_showReview) ...[
                    const SizedBox(height: 8),
                    for (var i = 0; i < result.attempts.length; i++) ...[
                      _AnswerReviewCard(
                        index: i,
                        attempt: result.attempts[i],
                        letters: _letters,
                      ),
                      if (i < result.attempts.length - 1)
                        const SizedBox(height: 12),
                    ],
                  ],
                  const SizedBox(height: 24),
                  if (failedPassGate && widget.onRetry != null) ...[
                    FilledButton.icon(
                      key: const Key('retry_quiz_button'),
                      onPressed: widget.onRetry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry Quiz'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.highlightOrange,
                        foregroundColor: const Color(0xFF2F1400),
                        padding: const EdgeInsets.symmetric(
                          vertical: 16,
                          horizontal: 24,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // Start My Learning Plan Button
                  FilledButton(
                    key: const Key('start_learning_plan_button'),
                    onPressed: _isFinishing ? null : _handlePrimaryTap,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentTeal,
                      foregroundColor: AppColors.onAccentTeal,
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 24,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isFinishing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.onAccentTeal,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                ctaLabel,
                                style: textTheme.labelLarge?.copyWith(
                                  color: AppColors.onAccentTeal,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(Icons.arrow_forward_rounded, size: 20),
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

class _LevelBadge extends StatelessWidget {
  const _LevelBadge({required this.level});

  final String level;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (level) {
      'Expert' => (AppColors.successContainer, AppColors.onSuccessContainer),
      'Advanced' => (AppColors.tealContainer, AppColors.onTealContainer),
      'Intermediate' => (AppColors.orangeContainer, AppColors.onOrangeContainer),
      _ => (AppColors.surfaceVariant, AppColors.primary),
    };

    return Container(
      key: const Key('result_level_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        level,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _ElevatedCard extends StatelessWidget {
  const _ElevatedCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.cardRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _AnswerReviewCard extends StatelessWidget {
  const _AnswerReviewCard({
    required this.index,
    required this.attempt,
    required this.letters,
  });

  final int index;
  final QuestionAttempt attempt;
  final List<String> letters;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final q = attempt.question;
    final correctLetter = q.correctIndex < letters.length
        ? letters[q.correctIndex]
        : '${q.correctIndex + 1}';
    final correctOption = q.options[q.correctIndex];

    final statusBg =
        attempt.isCorrect ? AppColors.successContainer : AppColors.errorContainer;
    final statusFg = attempt.isCorrect
        ? AppColors.onSuccessContainer
        : AppColors.onErrorContainer;

    final String statusText;
    if (attempt.isCorrect) {
      statusText = 'Correct: $correctLetter. $correctOption';
    } else if (attempt.timedOut && attempt.selectedIndex == null) {
      statusText = 'Timed out • Correct: $correctLetter. $correctOption';
    } else {
      statusText = 'Correct: $correctLetter. $correctOption';
    }

    return _ElevatedCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Question ${index + 1}',
                style: textTheme.labelMedium?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          attempt.isCorrect
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          size: 14,
                          color: statusFg,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            statusText,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: statusFg,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            q.question,
            style: textTheme.titleSmall?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (!attempt.isCorrect && attempt.selectedIndex != null) ...[
            const SizedBox(height: 4),
            Text(
              'Your answer: ${letters[attempt.selectedIndex!]}. ${q.options[attempt.selectedIndex!]}',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            q.explanation,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreRingPainter extends CustomPainter {
  const _ScoreRingPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 9.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AppColors.surfaceVariant
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = AppColors.accentTeal
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScoreRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
