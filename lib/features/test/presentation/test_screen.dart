import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/server_clock.dart';
import '../../../shared/widgets/app_card.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../home/presentation/home_controller.dart';
import '../../progress/presentation/progress_controller.dart';
import '../data/mcq_repository_impl.dart';
import '../domain/mcq_question.dart';
import '../domain/mcq_test_result.dart';
import 'test_result_screen.dart';

/// Arguments passed to the root-level `/quiz` route.
class McqQuizRouteArgs {
  const McqQuizRouteArgs({
    required this.title,
    required this.questions,
    this.isPlacementTest = false,
    this.testId,
    this.testType,
    this.passThresholdPercent,
    this.onTestCompleted,
  });

  final String title;
  final List<McqQuestion> questions;
  final bool isPlacementTest;
  final String? testId;
  final String? testType;
  final int? passThresholdPercent;
  final void Function(McqTestResult result)? onTestCompleted;
}

/// Test hub tab.
///
/// Once the student completes the placement test (`testCompleted == true`),
/// this tab displays their placement result (total score, 5-section breakdown,
/// level, completion date, and Review answers) without ever launching or offering
/// a placement test retake.
class TestScreen extends ConsumerWidget {
  const TestScreen({super.key});

  Future<void> _launchSectionQuiz(
    BuildContext context,
    WidgetRef ref, {
    required McqSection section,
  }) async {
    try {
      final questions = await ref
          .read(mcqRepositoryProvider)
          .loadQuickQuiz(section: section, limit: 5);
      if (!context.mounted) return;
      if (questions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No ${section.label.toLowerCase()} questions are published yet.',
            ),
          ),
        );
        return;
      }
      await context.push(
        AppRoutes.quiz,
        extra: McqQuizRouteArgs(
          title: '${section.label} Quiz',
          questions: questions,
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load section quiz. Please retry.'),
        ),
      );
    }
  }

  void _openReviewAnswers(BuildContext context, McqTestResult result) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => TestResultScreen(
          result: result,
          primaryActionLabel: 'Done',
          onPrimaryAction: () async {
            Navigator.of(routeContext).maybePop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final user = ref.watch(authStateProvider).valueOrNull?.user;
    final hasCompletedPlacement = user?.hasCompletedPlacementTest ?? false;

    if (hasCompletedPlacement) {
      final placementAsync = ref.watch(latestPlacementResultProvider);
      final dailyResultAsync = ref.watch(dailyTestResultProvider);
      final dailyQuestionsAsync = ref.watch(dailyTestQuestionsProvider);
      final lessons = ref.watch(homeDashboardProvider).valueOrNull?.lessons;
      final hasLessons = lessons != null && lessons.isNotEmpty;
      final todayDateKey = ServerClock.formatIstDateKey(DateTime.now().toUtc());

      return SafeArea(
        child: placementAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.accentTeal),
          ),
          error: (_, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 40,
                    color: AppColors.error,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Something went wrong. Please try again.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(latestPlacementResultProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
          data: (placementResult) {
            final completedDate =
                user?.lastPlacementAt ?? placementResult?.completedAt;
            final dateText = completedDate == null
                ? 'Completed'
                : '${completedDate.year}-${completedDate.month.toString().padLeft(2, '0')}-${completedDate.day.toString().padLeft(2, '0')}';

            return ListView(
              padding: const EdgeInsets.all(AppConstants.screenPadding),
              children: [
                Text(
                  AppConstants.appName,
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.accentTeal,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: AppConstants.spacingXs),
                Text('Test', style: textTheme.headlineMedium),
                const SizedBox(height: AppConstants.spacingSm),
                Text(
                  'Your placement assessment summary and practice quizzes.',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: AppConstants.spacingLg),
                _PlacementSummaryCard(
                  result: placementResult,
                  fallbackLevel: user?.level ?? 'Unplaced',
                  dateText: dateText,
                  onReviewAnswers: placementResult == null
                      ? null
                      : () => _openReviewAnswers(context, placementResult),
                ),
                const SizedBox(height: AppConstants.spacingLg),
                _DailyAssessmentCard(
                  dateKey: todayDateKey,
                  dailyResultAsync: dailyResultAsync,
                  dailyQuestionsAsync: dailyQuestionsAsync,
                  onAnalyzeAnswers: (dailyResult) =>
                      _openReviewAnswers(context, dailyResult),
                  onRefreshQuestions: () {
                    ref.invalidate(dailyTestQuestionsProvider);
                    ref.invalidate(dailyTestResultProvider);
                  },
                  onStartDailyTest: (dailyQuestions) async {
                    await context.push(
                      AppRoutes.quiz,
                      extra: McqQuizRouteArgs(
                        title: 'Daily Test ($todayDateKey)',
                        testId: 'daily_$todayDateKey',
                        testType: 'daily_test',
                        questions: dailyQuestions,
                        isPlacementTest: false,
                        onTestCompleted: (_) {
                          ref.invalidate(dailyTestResultProvider);
                          ref.read(progressControllerProvider.notifier).load();
                        },
                      ),
                    );
                  },
                ),
                const SizedBox(height: AppConstants.spacingLg),
                Text('Practice Quizzes', style: textTheme.titleMedium),
                const SizedBox(height: AppConstants.spacingMd),
                if (!hasLessons)
                  AppCard(
                    key: const Key('practice_quizzes_upcoming_note'),
                    padding: const EdgeInsets.all(AppConstants.spacingLg),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.tealContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.menu_book_outlined,
                            color: AppColors.tealText,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'Practice quizzes will appear as lessons are added.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  _QuickQuizTile(
                    key: const Key('launch_grammar_quiz_card'),
                    title: 'Grammar Quiz',
                    subtitle: 'Up to 5 questions • Sentence structure & tenses',
                    icon: Icons.spellcheck_rounded,
                    accentColor: AppColors.accentTeal,
                    onTap: () => _launchSectionQuiz(
                      context,
                      ref,
                      section: McqSection.grammar,
                    ),
                  ),
                  const SizedBox(height: AppConstants.spacingMd),
                  _QuickQuizTile(
                    key: const Key('launch_vocabulary_quiz_card'),
                    title: 'Vocabulary Quiz',
                    subtitle: 'Up to 5 questions • Everyday words & idioms',
                    icon: Icons.menu_book_rounded,
                    accentColor: AppColors.highlightOrange,
                    onTap: () => _launchSectionQuiz(
                      context,
                      ref,
                      section: McqSection.vocabulary,
                    ),
                  ),
                  const SizedBox(height: AppConstants.spacingMd),
                  _QuickQuizTile(
                    key: const Key('launch_pronunciation_quiz_card'),
                    title: 'Pronunciation Quiz',
                    subtitle: 'Up to 5 questions • Sounds & syllable stress',
                    icon: Icons.record_voice_over_rounded,
                    accentColor: AppColors.primary,
                    onTap: () => _launchSectionQuiz(
                      context,
                      ref,
                      section: McqSection.pronunciation,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      );
    }

    final questionsAsync = ref.watch(placementQuestionsProvider);
    return SafeArea(
      child: questionsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.accentTeal),
        ),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 40,
                  color: AppColors.error,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Something went wrong. Please try again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(placementQuestionsProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (questions) {
          if (questions.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.assignment_outlined,
                      size: 44,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No questions published yet',
                      style: textTheme.titleMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Questions are being updated. Please try again later.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () =>
                          ref.invalidate(placementQuestionsProvider),
                      child: const Text('Refresh'),
                    ),
                  ],
                ),
              ),
            );
          }

          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: AppCard(
                padding: const EdgeInsets.all(AppConstants.spacingLg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.assignment_rounded,
                      size: 40,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Complete your placement assessment first',
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Practice quizzes will appear as lessons are added.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PlacementSummaryCard extends StatelessWidget {
  const _PlacementSummaryCard({
    required this.result,
    required this.fallbackLevel,
    required this.dateText,
    required this.onReviewAnswers,
  });

  final McqTestResult? result;
  final String fallbackLevel;
  final String dateText;
  final VoidCallback? onReviewAnswers;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final level = result?.level ?? fallbackLevel;
    final totalText = result == null
        ? '-- / 50'
        : '${result!.totalEarnedMarks} / ${result!.totalPossibleMarks}';
    final sectionsByKey = <McqSection, SectionScore>{
      if (result != null)
        for (final s in result!.sectionScores) s.section: s,
    };

    return AppCard(
      key: const Key('completed_placement_summary_card'),
      padding: const EdgeInsets.all(AppConstants.spacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Placement Test Result', style: textTheme.titleMedium),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.tealContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  level,
                  key: const Key('placement_summary_level'),
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.onTealContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Score: $totalText',
                key: const Key('placement_summary_total'),
                style: textTheme.titleSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                dateText,
                key: const Key('placement_summary_date'),
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 12),
          for (final section in McqSection.values) ...[
            Builder(
              builder: (context) {
                final s = sectionsByKey[section];
                final scoreLabel = s == null
                    ? '0/0'
                    : '${s.earnedMarks}/${s.totalMarks}';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(section.label, style: textTheme.bodyMedium),
                      Text(
                        scoreLabel,
                        key: Key('placement_summary_${section.key}'),
                        style: textTheme.labelMedium?.copyWith(
                          color: AppColors.tealText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('review_placement_answers_button'),
            onPressed: onReviewAnswers,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Review answers'),
          ),
        ],
      ),
    );
  }
}

class _QuickQuizTile extends StatelessWidget {
  const _QuickQuizTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accentColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(subtitle, style: textTheme.bodySmall),
              ],
            ),
          ),
          const Icon(
            Icons.play_arrow_rounded,
            color: AppColors.tealText,
          ),
        ],
      ),
    );
  }
}

class _DailyAssessmentCard extends StatelessWidget {
  const _DailyAssessmentCard({
    required this.dateKey,
    required this.dailyResultAsync,
    required this.dailyQuestionsAsync,
    required this.onStartDailyTest,
    required this.onAnalyzeAnswers,
    required this.onRefreshQuestions,
  });

  final String dateKey;
  final AsyncValue<McqTestResult?> dailyResultAsync;
  final AsyncValue<List<McqQuestion>> dailyQuestionsAsync;
  final Future<void> Function(List<McqQuestion> questions) onStartDailyTest;
  final ValueChanged<McqTestResult> onAnalyzeAnswers;
  final VoidCallback onRefreshQuestions;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dailyResult = dailyResultAsync.valueOrNull;

    return AppCard(
      key: const Key('daily_test_card'),
      padding: const EdgeInsets.all(AppConstants.spacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Daily 50-Question Test',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Updated daily ($dateKey) • 50 marks across 5 sections',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: dailyResult != null
                      ? AppColors.successContainer
                      : AppColors.orangeContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  dailyResult != null ? dailyResult.level : '50 Qs',
                  style: textTheme.labelMedium?.copyWith(
                    color: dailyResult != null
                        ? AppColors.onSuccessContainer
                        : AppColors.onOrangeContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (dailyResult != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Today Score: ${dailyResult.totalEarnedMarks} / ${dailyResult.totalPossibleMarks}',
                  key: const Key('daily_test_score_text'),
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${dailyResult.percentage}% accuracy',
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.tealText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('analyze_daily_answers_button'),
              onPressed: () => onAnalyzeAnswers(dailyResult),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentTeal,
                foregroundColor: AppColors.onAccentTeal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.analytics_outlined, size: 18),
              label: const Text('Analyze Answers'),
            ),
          ] else
            dailyQuestionsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.accentTeal),
                ),
              ),
              error: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Something went wrong loading today\'s questions. Please try again.',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: onRefreshQuestions,
                    child: const Text('Retry'),
                  ),
                ],
              ),
              data: (questions) {
                if (questions.isEmpty) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Today\'s 50 daily questions are being prepared. Check back soon or tap Refresh.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: onRefreshQuestions,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Refresh'),
                      ),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${questions.length} questions ready: Pronunciation (15), Speaking (10), Grammar (10), Vocabulary (5), Listening (10).',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('start_daily_test_button'),
                      onPressed: () => onStartDailyTest(questions),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accentTeal,
                        foregroundColor: AppColors.onAccentTeal,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text('Start Daily ${questions.length}-Question Test'),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
