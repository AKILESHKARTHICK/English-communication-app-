import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/app_utils.dart';
import '../../domain/speaking_topic.dart';
import '../../domain/speech_answer_evaluator.dart';

/// Stitch-matched Speaking Result view showing overall score, 5 score bars,
/// filler/pause counts, highlighted transcript, TTS pronunciation button, and
/// "Try again".
class SpeakingResultView extends StatelessWidget {
  const SpeakingResultView({
    super.key,
    required this.result,
    required this.isPlayingTts,
    required this.onPlayPronunciation,
    required this.onTryAgain,
    required this.onAiAssistantTap,
  });

  final SpeechAssessmentResult result;
  final bool isPlayingTts;
  final VoidCallback onPlayPronunciation;
  final VoidCallback onTryAgain;
  final VoidCallback onAiAssistantTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final flaggedSummary = result.flaggedWords.isNotEmpty
        ? result.flaggedWords.join(' · ')
        : 'Tap speaker to hear clear pacing';

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          // Top Header: Title + Completed Time Chip
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Speaking practice',
                style: textTheme.headlineSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.tealContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 16,
                      color: AppColors.onTealContainer,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      AppUtils.formatDurationSeconds(result.durationSeconds),
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.onTealContainer,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Overall Score + 5 Score Bars Card
          _CardContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Overall score',
                          style: textTheme.labelMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${result.overallScore} / 100',
                          key: const Key('speaking_overall_score'),
                          style: textTheme.headlineMedium?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.successContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        result.badgeLabel,
                        style: textTheme.labelMedium?.copyWith(
                          color: AppColors.onSuccessContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _ScoreBarRow(
                  label: 'Pronunciation',
                  score: result.pronunciationScore,
                  color: AppColors.accentTeal,
                ),
                const SizedBox(height: 12),
                _ScoreBarRow(
                  label: 'Fluency',
                  score: result.fluencyScore,
                  color: AppColors.accentTeal,
                ),
                const SizedBox(height: 12),
                _ScoreBarRow(
                  label: 'Grammar',
                  score: result.grammarScore,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 12),
                _ScoreBarRow(
                  label: 'Vocabulary',
                  score: result.vocabularyScore,
                  color: AppColors.accentTeal,
                ),
                const SizedBox(height: 12),
                _ScoreBarRow(
                  label: 'Confidence',
                  score: result.confidenceScore,
                  color: AppColors.highlightOrange,
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Filler words: ${result.fillerWordCount}, Pauses: ${result.pauseCount}',
                      key: const Key('speaking_filler_pause_summary'),
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '${result.wordsPerMinute.round()} WPM',
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (result.expectedText != null &&
              result.expectedText!.isNotEmpty &&
              result.perWordResults.isNotEmpty) ...[
            Text(
              'Expected vs. heard (${result.accuracyPercentage ?? result.pronunciationScore}% match)',
              style: textTheme.titleLarge?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            _CardContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    key: const Key('expected_word_diff_wrap'),
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final word in result.perWordResults)
                        _WordDiffChip(word: word),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'What the app heard:',
                    style: textTheme.labelMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    result.transcript,
                    key: const Key('what_app_heard_text'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
          // Transcript with Highlighted Errors + TTS Pronunciation Helper
          Text(
            'Your transcript',
            style: textTheme.titleLarge?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          _CardContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  key: const Key('speaking_transcript_rich_text'),
                  TextSpan(
                    style: textTheme.bodyLarge?.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.65,
                    ),
                    children: [
                      for (var i = 0; i < result.tokens.length; i++) ...[
                        if (result.tokens[i].isMispronounced)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.errorContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                result.tokens[i].rawText,
                                style: textTheme.bodyLarge?.copyWith(
                                  color: AppColors.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                        else
                          TextSpan(text: result.tokens[i].rawText),
                        if (i < result.tokens.length - 1)
                          const TextSpan(text: ' '),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hear correct pronunciation',
                              style: textTheme.labelMedium?.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              flaggedSummary,
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Material(
                        color: AppColors.tealContainer,
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const Key('speaking_tts_button'),
                          customBorder: const CircleBorder(),
                          onTap: isPlayingTts ? null : onPlayPronunciation,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              isPlayingTts
                                  ? Icons.graphic_eq_rounded
                                  : Icons.volume_up_rounded,
                              color: AppColors.tealText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                  const SizedBox(height: 16),
                ElevatedButton.icon(
                  key: const Key('speaking_try_again_button'),
                  onPressed: onTryAgain,
                  icon: const Icon(Icons.replay_rounded, size: 20),
                  label: Text(
                    'Try again',
                    style: textTheme.labelLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Note: On-device speech recognition evaluates recognized words, speed, and pauses—not phoneme-level pronunciation acoustics.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: onAiAssistantTap,
              icon: const Icon(Icons.smart_toy_outlined, size: 18),
              label: const Text('AI Assistant'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreBarRow extends StatelessWidget {
  const _ScoreBarRow({
    required this.label,
    required this.score,
    required this.color,
  });

  final String label;
  final int score;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.primary,
              ),
            ),
            Text(
              '$score%',
              style: textTheme.labelMedium?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: (score / 100.0).clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: AppColors.surfaceVariant,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _CardContainer extends StatelessWidget {
  const _CardContainer({required this.child});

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

class _WordDiffChip extends StatelessWidget {
  const _WordDiffChip({required this.word});

  final WordAlignmentResult word;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = switch (word.status) {
      WordAlignmentStatus.correct => (
          AppColors.successContainer,
          AppColors.onSuccessContainer,
          word.expectedWord ?? '',
        ),
      WordAlignmentStatus.wrong => (
          AppColors.errorContainer,
          AppColors.onErrorContainer,
          '${word.expectedWord ?? ''} (heard: ${word.heardWord ?? ''})',
        ),
      WordAlignmentStatus.missing => (
          AppColors.orangeContainer,
          AppColors.onOrangeContainer,
          'Missing: ${word.expectedWord ?? ''}',
        ),
      WordAlignmentStatus.extra => (
          AppColors.surfaceVariant,
          AppColors.textSecondary,
          '+${word.heardWord ?? ''}',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: fg,
              fontWeight: word.status == WordAlignmentStatus.correct
                  ? FontWeight.w500
                  : FontWeight.w700,
            ),
      ),
    );
  }
}
