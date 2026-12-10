import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/home_dashboard_models.dart';

/// Highlight-orange daily challenge card matching the Stitch Home design.
class ToughChallengeCard extends StatelessWidget {
  const ToughChallengeCard({
    super.key,
    required this.challenge,
    required this.onStartChallenge,
  });

  final DailyChallenge? challenge;
  final VoidCallback onStartChallenge;

  static const Color _espresso = Color(0xFF2F1400);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Today's tough challenge",
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        if (challenge == null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppConstants.cardRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              'No daily challenge scheduled for today.',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.orangeContainer,
              borderRadius: BorderRadius.circular(AppConstants.cardRadius),
              border: Border.all(color: AppColors.highlightOrange),
              boxShadow: [
                BoxShadow(
                  color: AppColors.highlightOrange.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.highlightOrange,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.bolt_rounded,
                        color: _espresso,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        challenge!.prompt,
                        style: textTheme.bodyLarge?.copyWith(
                          color: AppColors.onOrangeContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('start_challenge_button'),
                  onPressed: challenge!.isCompleted ? null : onStartChallenge,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.highlightOrange,
                    foregroundColor: _espresso,
                    disabledBackgroundColor: AppColors.successContainer,
                    disabledForegroundColor: AppColors.onSuccessContainer,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    challenge!.isCompleted
                        ? 'Challenge completed'
                        : 'Start challenge',
                    style: textTheme.labelLarge?.copyWith(
                      color: challenge!.isCompleted
                          ? AppColors.onSuccessContainer
                          : _espresso,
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
