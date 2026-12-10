import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/progress_models.dart';

/// Strengths and weak areas breakdown bars matching Stitch Progress.
class SkillsBreakdownCard extends StatelessWidget {
  const SkillsBreakdownCard({
    super.key,
    required this.skills,
  });

  final List<SkillAreaMetric> skills;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Strengths and weak areas',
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
          child: skills.isEmpty
              ? Text(
                  'No skill breakdown yet. Complete a speaking practice or quiz to measure your skills.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < skills.length; i++) ...[
                      _SkillRow(skill: skills[i]),
                      if (i < skills.length - 1) const SizedBox(height: 16),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow({required this.skill});

  final SkillAreaMetric skill;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isFocus = skill.isFocusArea;
    final barColor =
        isFocus ? AppColors.highlightOrange : AppColors.accentTeal;
    final statusColor =
        isFocus ? AppColors.onOrangeContainer : AppColors.tealText;
    final statusText = isFocus ? '${skill.percent}% · Focus' : '${skill.percent}%';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              skill.label,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.primary,
              ),
            ),
            Text(
              statusText,
              style: textTheme.labelMedium?.copyWith(
                color: statusColor,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: (skill.percent / 100.0).clamp(0.0, 1.0),
            minHeight: 10,
            backgroundColor: AppColors.surfaceVariant,
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }
}

/// List of the 5 most mispronounced words with per-word TTS audio playback.
class MispronouncedWordsCard extends StatelessWidget {
  const MispronouncedWordsCard({
    super.key,
    required this.words,
    required this.activeWord,
    required this.onSpeakWord,
  });

  final List<String> words;
  final String? activeWord;
  final ValueChanged<String> onSpeakWord;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Most mispronounced words',
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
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
          child: words.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'No mispronounced words flagged yet.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < words.length; i++) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        words[i],
                        style: textTheme.bodyLarge?.copyWith(
                          color: AppColors.primary,
                        ),
                      ),
                      Material(
                        color: AppColors.tealContainer,
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: Key('mispronounced_audio_${words[i]}'),
                          customBorder: const CircleBorder(),
                          onTap: () => onSpeakWord(words[i]),
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: Icon(
                              activeWord == words[i]
                                  ? Icons.graphic_eq_rounded
                                  : Icons.volume_up_rounded,
                              size: 18,
                              color: AppColors.tealText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < words.length - 1) const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
