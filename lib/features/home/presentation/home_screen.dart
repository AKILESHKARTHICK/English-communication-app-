import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error_classifier.dart';
import '../../../core/notifications/notification_models.dart';
import '../../../core/notifications/notification_permission_dialog.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../test/data/mcq_repository_impl.dart';
import '../../test/domain/mcq_question.dart';
import '../../test/presentation/test_screen.dart';
import '../domain/home_dashboard_models.dart';
import 'home_controller.dart';
import 'widgets/ad_banner_slot.dart';
import 'widgets/home_header.dart';
import 'widgets/leaderboard_preview_card.dart';
import 'widgets/lessons_carousel.dart';
import 'widgets/todays_plan_card.dart';
import 'widgets/tough_challenge_card.dart';

/// Personalized Home / Learning dashboard matching the Stitch Home spec.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _openTaskOrLessonPractice(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required McqSection section,
    DailyPlanTask? task,
    LessonUnit? unit,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final textTheme = Theme.of(sheetContext).textTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: textTheme.titleLarge?.copyWith(color: AppColors.primary),
              ),
              const SizedBox(height: 6),
              Text(
                task != null
                    ? 'Focus: ${section.label} • ${task.minutes} min planned today'
                    : 'Current progress: ${unit?.progress ?? 0}% • Reach 50% to unlock the next unit',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('sheet_start_quiz_button'),
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    final questions = await ref
                        .read(mcqRepositoryProvider)
                        .loadQuickQuiz(section: section, limit: 5);
                    if (!context.mounted) return;
                    if (questions.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'No ${section.label.toLowerCase()} questions are available yet.',
                          ),
                        ),
                      );
                      return;
                    }
                    await context.push(
                      AppRoutes.quiz,
                      extra: McqQuizRouteArgs(
                        title: '$title Practice',
                        questions: questions,
                        passThresholdPercent: LessonUnit.quizPassPercentage,
                        onTestCompleted: (result) async {
                          final controller =
                              ref.read(homeDashboardProvider.notifier);
                          final completion =
                              await controller.completeLessonFromQuiz(
                            section: section,
                            scorePercentage: result.percentage,
                            task: task,
                            unit: unit,
                          );
                          if (!context.mounted) return;
                          if (!completion.passed) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Scored ${completion.scorePercentage}%. You need ${LessonUnit.quizPassPercentage}% to pass and unlock the next lesson — tap Retry to try again!',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    );
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Could not load quiz questions. Please retry.'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.assignment_rounded),
                label: const Text('Start 5-Question Quiz'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accentTeal,
                  foregroundColor: AppColors.onAccentTeal,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('sheet_complete_practice_button'),
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  final controller = ref.read(homeDashboardProvider.notifier);
                  if (task != null) {
                    await controller.completeTask(task);
                  } else if (unit != null) {
                    await controller.completeLessonProgress(
                      unitId: unit.id,
                      section: unit.section,
                    );
                  }
                },
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: const Text('Complete Practice Activity'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openChallengeDialog(
    BuildContext context,
    WidgetRef ref,
    DailyChallenge challenge,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text("Today's tough challenge"),
        content: Text(
          challenge.instruction.isNotEmpty
              ? '${challenge.prompt}\n\n${challenge.instruction}'
              : challenge.prompt,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await ref
                  .read(homeDashboardProvider.notifier)
                  .completeDailyChallenge();
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.highlightOrange,
              foregroundColor: const Color(0xFF2F1400),
            ),
            child: const Text('Mark completed'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull?.user;
    final dashboardAsync = ref.watch(homeDashboardProvider);
    final now = ref.watch(currentDateProvider)();

    return SafeArea(
      child: dashboardAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.accentTeal),
        ),
        error: (err, _) {
          final message = err is ClassifiedError
              ? err.userMessage
              : AppErrorClassifier.genericRetryMessage;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            children: [
              HomeHeader(
                studentName: user?.name ?? '',
                level: user?.level ?? 'Unplaced',
                streak: user?.streak ?? 0,
                currentHour: now.hour,
              ),
              const SizedBox(height: 24),
              Container(
                key: const Key('home_dashboard_error_card'),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppConstants.cardRadius),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 40,
                      color: AppColors.error,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () =>
                          ref.read(homeDashboardProvider.notifier).load(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
        data: (data) => RefreshIndicator(
          color: AppColors.accentTeal,
          onRefresh: () => ref.read(homeDashboardProvider.notifier).load(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            children: [
              HomeHeader(
                studentName: user?.name ?? '',
                level: user?.level ?? 'Unplaced',
                streak: data.streak,
                currentHour: now.hour,
                dailyMinutes: user?.dailyMinutes ?? 30,
              ),
              if (ref.watch(notificationPermissionProvider).valueOrNull ==
                  NotificationPermissionOutcome.denied) ...[
                const SizedBox(height: 16),
                _NotificationOptInBanner(
                  onEnableTap: () async {
                    final service = ref.read(notificationServiceProvider);
                    final granted =
                        await ensureNotificationPermissionWithRationale(
                          context,
                          service,
                          ref: ref,
                        );
                    if (granted && context.mounted) {
                      await ref
                          .read(homeDashboardProvider.notifier)
                          .syncNotificationsNow();
                    }
                  },
                ),
              ],
              const SizedBox(height: 24),
              TodaysPlanCard(
                plan: data.plan,
                onTaskTap: (task) => _openTaskOrLessonPractice(
                  context,
                  ref,
                  title: task.title,
                  section: task.section,
                  task: task,
                ),
                onContinueTap: () {
                  final nextTask = data.plan.nextPendingTask;
                  if (nextTask == null) return;
                  _openTaskOrLessonPractice(
                    context,
                    ref,
                    title: nextTask.title,
                    section: nextTask.section,
                    task: nextTask,
                  );
                },
              ),
              const SizedBox(height: 24),
              LessonsCarousel(
                lessons: data.lessons,
                onLessonTap: (unit) {
                  if (!unit.isUnlocked) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Complete at least 50% of the previous unit to unlock this lesson.',
                        ),
                      ),
                    );
                    return;
                  }
                  _openTaskOrLessonPractice(
                    context,
                    ref,
                    title: unit.title,
                    section: unit.section,
                    unit: unit,
                  );
                },
              ),
              const SizedBox(height: 24),
              ToughChallengeCard(
                challenge: data.challenge,
                onStartChallenge: () {
                  if (data.challenge != null) {
                    _openChallengeDialog(context, ref, data.challenge!);
                  }
                },
              ),
              const SizedBox(height: 24),
              LeaderboardPreviewCard(
                entries: data.leaderboard,
                userRank: data.userRank,
                onPlayNow: () => context.push(AppRoutes.pronounceCompare),
              ),
              if (!(user?.isPremium ?? false)) ...[
                const SizedBox(height: 20),
                AdBannerSlot(
                  onRemoveAdsTap: () => context.go(AppRoutes.profile),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationOptInBanner extends StatelessWidget {
  const _NotificationOptInBanner({required this.onEnableTap});

  final VoidCallback onEnableTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const Key('home_notification_optin_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.tealContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.accentTeal.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.notifications_active_rounded,
            color: AppColors.tealText,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Turn on study reminders',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.onTealContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Get daily practice nudges & evening streak protection.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.tealText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            key: const Key('home_enable_reminders_button'),
            onPressed: onEnableTap,
            style: TextButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Enable',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
