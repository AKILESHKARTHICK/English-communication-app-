import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/progress_models.dart';

/// 14-day streak calendar grid + earned/locked badges row.
class StreakAndBadgesCard extends StatelessWidget {
  const StreakAndBadgesCard({
    super.key,
    required this.days,
    required this.badges,
  });

  final List<StreakCalendarDay> days;
  final List<ProgressBadge> badges;

  static const List<String> _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const Color _espresso = Color(0xFF2F1400);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Streak & badges',
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Weekday Header
              Row(
                children: [
                  for (var i = 0; i < _weekdays.length; i++)
                    Expanded(
                      child: Center(
                        child: Text(
                          _weekdays[i],
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              // 14-day grid (2 rows of 7)
              for (var row = 0; row < 2; row++) ...[
                Row(
                  children: [
                    for (var col = 0; col < 7; col++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: _DayCircle(
                            day: days[row * 7 + col],
                          ),
                        ),
                      ),
                  ],
                ),
                if (row == 0) const SizedBox(height: 4),
              ],
              const SizedBox(height: 16),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: badges.map((badge) {
                  return Container(
                    key: Key('badge_${badge.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: badge.isEarned
                          ? AppColors.orangeContainer
                          : AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          badge.id == 'streak_7'
                              ? Icons.local_fire_department_rounded
                              : Icons.emoji_events_outlined,
                          size: 16,
                          color: badge.isEarned
                              ? AppColors.onOrangeContainer
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          badge.label,
                          style: textTheme.labelMedium?.copyWith(
                            color: badge.isEarned
                                ? AppColors.onOrangeContainer
                                : AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DayCircle extends StatelessWidget {
  const _DayCircle({required this.day});

  final StreakCalendarDay day;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: 32,
      decoration: BoxDecoration(
        color:
            day.isActive ? AppColors.highlightOrange : AppColors.surfaceVariant,
        shape: BoxShape.circle,
        border: day.isToday
            ? Border.all(color: AppColors.primary, width: 2)
            : null,
      ),
      alignment: Alignment.center,
      child: Text(
        '${day.dayNumber}',
        style: textTheme.labelSmall?.copyWith(
          color: day.isActive
              ? StreakAndBadgesCard._espresso
              : AppColors.textSecondary,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Weekly report card with "Next week focus" and premium-gated PDF download.
class WeeklyReportCard extends StatelessWidget {
  const WeeklyReportCard({
    super.key,
    required this.nextWeekFocus,
    required this.isPremium,
    required this.isExporting,
    required this.onDownloadTap,
  });

  final String nextWeekFocus;
  final bool isPremium;
  final bool isExporting;
  final VoidCallback onDownloadTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Weekly report',
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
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
              Text(
                'Next week focus',
                style: textTheme.labelMedium?.copyWith(
                  color: AppColors.tealText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                nextWeekFocus,
                key: const Key('next_week_focus_text'),
                style: textTheme.bodyLarge?.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                key: const Key('download_pdf_report_button'),
                onPressed: isExporting ? null : onDownloadTap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: isExporting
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
                          Icon(
                            isPremium
                                ? Icons.picture_as_pdf_rounded
                                : Icons.workspace_premium_rounded,
                            size: 20,
                            color: AppColors.highlightOrange,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Download PDF report',
                            style: textTheme.labelLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
