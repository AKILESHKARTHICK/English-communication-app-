import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/widgets/app_card.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/mcq_repository_impl.dart';
import '../domain/mcq_question.dart';
import '../domain/mcq_repository.dart';
import '../domain/mcq_test_result.dart';

/// Arguments passed to the root-level `/quiz` route.
class McqQuizRouteArgs {
  const McqQuizRouteArgs({
    required this.title,
    required this.questions,
    this.isPlacementTest = false,
    this.passThresholdPercent,
    this.onTestCompleted,
  });

  final String title;
  final List<McqQuestion> questions;
  final bool isPlacementTest;
  final int? passThresholdPercent;
  final void Function(McqTestResult result)? onTestCompleted;
}

/// Test hub tab allowing students to launch the 25-question assessment or
/// short section-specific grammar/vocabulary quizzes.
class TestScreen extends ConsumerWidget {
  const TestScreen({super.key});

  Future<void> _launchFullAssessment(
    BuildContext context,
    WidgetRef ref, {
    required DateTime? lastPlacementDate,
  }) async {
    final remainingDays = PlacementCooldown.remainingDays(lastPlacementDate);
    if (remainingDays > 0 && lastPlacementDate != null) {
      final unlockDate = lastPlacementDate.add(
        const Duration(days: PlacementCooldown.cooldownDays),
      );
      final dateLabel =
          '${unlockDate.year}-${unlockDate.month.toString().padLeft(2, '0')}-${unlockDate.day.toString().padLeft(2, '0')}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Placement test retake unlocks in $remainingDays days ($dateLabel).',
          ),
        ),
      );
      return;
    }

    try {
      final questions =
          await ref.read(mcqRepositoryProvider).loadPlacementQuestions();
      if (!context.mounted) return;
      if (questions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No assessment questions are published yet. Import questions via /tools to begin.',
            ),
          ),
        );
        return;
      }
      final uid = ref.read(authStateProvider).valueOrNull?.user.uid ?? '';
      await context.push(
        AppRoutes.quiz,
        extra: McqQuizRouteArgs(
          title: 'English Assessment',
          questions: questions,
          isPlacementTest: true,
          onTestCompleted: (result) async {
            if (uid.isNotEmpty) {
              await ref
                  .read(authControllerProvider.notifier)
                  .completePlacementTest(
                    uid: uid,
                    level: result.level,
                  );
            }
            ref.invalidate(lastPlacementDateProvider);
          },
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load assessment questions. Please retry.'),
        ),
      );
    }
  }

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final questionsAsync = ref.watch(placementQuestionsProvider);
    final lastPlacementAsync = ref.watch(lastPlacementDateProvider);
    final lastPlacementDate = lastPlacementAsync.valueOrNull;
    final remainingCooldownDays =
        PlacementCooldown.remainingDays(lastPlacementDate);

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
                  'Could not load assessment questions. Check your connection and try again.',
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
                      Icons.quiz_outlined,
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
                      'Import MCQ questions into the database via /tools to enable assessments and section quizzes.',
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
                'Check your level or take a quick 5-question skill quiz.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: AppConstants.spacingLg),
              AppCard(
                key: const Key('launch_full_assessment_card'),
                padding: const EdgeInsets.all(AppConstants.spacingLg),
                onTap: () => _launchFullAssessment(
                  context,
                  ref,
                  lastPlacementDate: lastPlacementDate,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        remainingCooldownDays > 0
                            ? Icons.lock_clock_rounded
                            : Icons.quiz_rounded,
                        color: AppColors.primary,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: AppConstants.spacingMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Full Placement Assessment',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            remainingCooldownDays > 0
                                ? 'Retake available in $remainingCooldownDays days (30-day rule)'
                                : '${questions.length} questions • 30s per question',
                            style: textTheme.bodyMedium?.copyWith(
                              color: remainingCooldownDays > 0
                                  ? AppColors.highlightOrange
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      remainingCooldownDays > 0
                          ? Icons.schedule_rounded
                          : Icons.arrow_forward_ios_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppConstants.spacingLg),
              Text('Quick Lesson Quizzes', style: textTheme.titleMedium),
              const SizedBox(height: AppConstants.spacingMd),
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
          );
        },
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
