import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/app_utils.dart';

/// Top Home header displaying greeting, proficiency level pill, and streak chip.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.studentName,
    required this.level,
    required this.streak,
    required this.currentHour,
    this.dailyMinutes = 30,
  });

  final String studentName;
  final String level;
  final int streak;
  final int currentHour;
  final int dailyMinutes;

  String get _firstName {
    final trimmed = studentName.trim();
    if (trimmed.isEmpty) return 'Student';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  String get _displayLevel => level.trim().isEmpty ? 'Unplaced' : level;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final greeting = AppUtils.greetingForHour(currentHour);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$greeting, $_firstName',
                key: const Key('home_greeting_text'),
                style: textTheme.headlineSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Container(
                    key: const Key('home_level_badge'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.tealContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _displayLevel,
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.onTealContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    key: const Key('home_daily_goal_badge'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$dailyMinutes min/day',
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          key: const Key('home_streak_chip'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.orangeContainer,
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: AppColors.highlightOrange.withValues(alpha: 0.16),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.local_fire_department_rounded,
                size: 18,
                color: AppColors.onOrangeContainer,
              ),
              const SizedBox(width: 4),
              Text(
                '$streak day streak',
                style: textTheme.labelMedium?.copyWith(
                  color: AppColors.onOrangeContainer,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
