import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/progress_models.dart';

/// 3-column key statistics row: Speaking time, Lessons done, Current streak.
class ProgressStatCardsRow extends StatelessWidget {
  const ProgressStatCardsRow({
    super.key,
    required this.report,
  });

  final ProgressReportData report;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _StatCard(
              key: const Key('stat_speaking_time'),
              label: 'Speaking time',
              value: report.formattedSpeakingTime,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _StatCard(
              key: const Key('stat_lessons_done'),
              label: 'Lessons done',
              value: '${report.lessonsCompleted}',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _StatCard(
              key: const Key('stat_current_streak'),
              label: 'Current streak',
              value: '${report.currentStreakDays} days',
              isHighlighted: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    super.key,
    required this.label,
    required this.value,
    this.isHighlighted = false,
  });

  final String label;
  final String value;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isHighlighted ? AppColors.orangeContainer : AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.cardRadius),
        boxShadow: [
          BoxShadow(
            color: (isHighlighted
                    ? AppColors.highlightOrange
                    : AppColors.primary)
                .withValues(alpha: isHighlighted ? 0.16 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: isHighlighted
                  ? AppColors.onOrangeContainer
                  : AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: textTheme.titleMedium?.copyWith(
              color: isHighlighted
                  ? AppColors.onOrangeContainer
                  : AppColors.primary,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
