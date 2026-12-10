import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/home_dashboard_models.dart';

/// Today's 30-minute personalized plan card with circular progress ring,
/// interactive 4-item checklist, and primary Continue action.
class TodaysPlanCard extends StatelessWidget {
  const TodaysPlanCard({
    super.key,
    required this.plan,
    required this.onTaskTap,
    required this.onContinueTap,
  });

  final DailyPlan plan;
  final ValueChanged<DailyPlanTask> onTaskTap;
  final VoidCallback onContinueTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final nextPending = plan.nextPendingTask;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Today's plan (${plan.totalMinutes} min)",
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        if (plan.tasks.isEmpty)
          Container(
            key: const Key('daily_plan_empty_state'),
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppConstants.cardRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              'No uncompleted lessons are published yet to build your daily plan. Import lessons (`id, title, section, level, order_index, unlock_threshold`) via /tools to generate your personalized plan.',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          )
        else
          Container(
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: CustomPaint(
                      painter: _PlanRingPainter(progress: plan.progressRatio),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${plan.progressPercent}%',
                            key: const Key('daily_plan_percent'),
                            style: textTheme.titleMedium?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            'done',
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      children: [
                        for (var i = 0; i < plan.tasks.length; i++) ...[
                          _PlanTaskRow(
                            key: Key('plan_task_${plan.tasks[i].id}'),
                            task: plan.tasks[i],
                            isNextActive: nextPending?.id == plan.tasks[i].id,
                            onTap: () => onTaskTap(plan.tasks[i]),
                          ),
                          if (i < plan.tasks.length - 1)
                            const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                key: const Key('daily_plan_continue_button'),
                onPressed: plan.isFullyCompleted ? null : onContinueTap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.successContainer,
                  disabledForegroundColor: AppColors.onSuccessContainer,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  plan.isFullyCompleted ? 'Completed for today' : 'Continue',
                  style: textTheme.labelLarge?.copyWith(
                    color: plan.isFullyCompleted
                        ? AppColors.onSuccessContainer
                        : Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlanTaskRow extends StatelessWidget {
  const _PlanTaskRow({
    super.key,
    required this.task,
    required this.isNextActive,
    required this.onTap,
  });

  final DailyPlanTask task;
  final bool isNextActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: task.isCompleted ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(
              task.isCompleted
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: task.isCompleted
                  ? AppColors.success
                  : (isNextActive ? AppColors.accentTeal : AppColors.border),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                task.title,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  color: task.isCompleted
                      ? AppColors.textSecondary
                      : (isNextActive
                          ? AppColors.primary
                          : AppColors.textPrimary),
                  decoration:
                      task.isCompleted ? TextDecoration.lineThrough : null,
                  fontWeight:
                      isNextActive ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: task.isCompleted
                  ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
                  : EdgeInsets.zero,
              decoration: task.isCompleted
                  ? BoxDecoration(
                      color: AppColors.successContainer,
                      borderRadius: BorderRadius.circular(999),
                    )
                  : null,
              child: Text(
                '${task.minutes} min',
                style: textTheme.labelMedium?.copyWith(
                  color: task.isCompleted
                      ? AppColors.onSuccessContainer
                      : AppColors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanRingPainter extends CustomPainter {
  const _PlanRingPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 8.0;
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
  bool shouldRepaint(covariant _PlanRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
