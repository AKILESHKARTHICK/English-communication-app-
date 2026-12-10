import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../test/domain/mcq_question.dart';
import '../../domain/home_dashboard_models.dart';

/// Horizontal carousel of sequential lesson unit cards with unlocked/locked
/// states and progress bars.
class LessonsCarousel extends StatelessWidget {
  const LessonsCarousel({
    super.key,
    required this.lessons,
    required this.onLessonTap,
  });

  final List<LessonUnit> lessons;
  final ValueChanged<LessonUnit> onLessonTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your lessons',
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        if (lessons.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppConstants.cardRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              'No lessons published yet. Import your real lessons catalog (`id, title, section, level, order_index, unlock_threshold`) via /tools to get started.',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          )
        else
          SizedBox(
            height: 162,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: lessons.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final unit = lessons[index];
                return _LessonUnitCard(
                  key: Key('lesson_card_${unit.id}'),
                  unit: unit,
                  onTap: () => onLessonTap(unit),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _LessonUnitCard extends StatelessWidget {
  const _LessonUnitCard({
    super.key,
    required this.unit,
    required this.onTap,
  });

  final LessonUnit unit;
  final VoidCallback onTap;

  (IconData, Color, Color) _styleForSection(McqSection section) {
    switch (section) {
      case McqSection.pronunciation:
        return (
          Icons.record_voice_over_rounded,
          AppColors.tealContainer,
          AppColors.tealText,
        );
      case McqSection.grammar:
        return (
          Icons.edit_note_rounded,
          AppColors.primaryContainer,
          AppColors.primary,
        );
      case McqSection.vocabulary:
        return (
          Icons.menu_book_rounded,
          AppColors.orangeContainer,
          AppColors.onOrangeContainer,
        );
      case McqSection.listening:
        return (
          Icons.headphones_rounded,
          AppColors.primaryContainer,
          AppColors.primary,
        );
      case McqSection.speaking:
        return (
          Icons.mic_rounded,
          AppColors.tealContainer,
          AppColors.tealText,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (icon, iconBg, iconFg) = _styleForSection(unit.section);
    final isLocked = !unit.isUnlocked;

    return Opacity(
      opacity: isLocked ? 0.75 : 1.0,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.cardRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppConstants.cardRadius),
          child: Container(
            width: 170,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isLocked ? AppColors.surfaceVariant : iconBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        icon,
                        size: 22,
                        color: isLocked ? AppColors.textSecondary : iconFg,
                      ),
                    ),
                    if (isLocked)
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: AppColors.textSecondary,
                      )
                    else
                      Flexible(
                        child: Text(
                          unit.isCompleted ? 'Completed' : 'Unlocked',
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: unit.isCompleted
                                ? AppColors.success
                                : AppColors.tealText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unit.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        color: isLocked
                            ? AppColors.textSecondary
                            : AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: isLocked ? 0 : (unit.progress / 100.0),
                        minHeight: 8,
                        backgroundColor: AppColors.surfaceVariant,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isLocked ? AppColors.border : AppColors.accentTeal,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isLocked ? 'Locked' : '${unit.progress}% complete',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
