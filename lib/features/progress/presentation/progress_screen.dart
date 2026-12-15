import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error_classifier.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/progress_models.dart';
import 'progress_controller.dart';
import 'widgets/progress_stat_cards_row.dart';
import 'widgets/score_trend_card.dart';
import 'widgets/skills_and_words_cards.dart';
import 'widgets/streak_badges_and_report_cards.dart';

/// Stitch-matched Progress dashboard displaying score trend chart, key stats,
/// skill breakdown, mispronounced words with TTS audio, streak calendar,
/// badges, and premium-gated PDF weekly report export.
class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  Future<void> _handleDownloadPdf(
    BuildContext context,
    WidgetRef ref, {
    required bool isPremium,
  }) async {
    final allowed = await ref
        .read(progressControllerProvider.notifier)
        .downloadAndSharePdf(isPremium: isPremium);

    if (!context.mounted) return;
    if (!allowed) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('pdf_upgrade_dialog'),
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Upgrade to SpeakUp Plus'),
          content: const Text(
            'Weekly PDF progress reports are available with SpeakUp Plus. Upgrade to export and share detailed reports with mentors or teachers.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentTeal,
                foregroundColor: AppColors.onAccentTeal,
              ),
              child: const Text('Learn more'),
            ),
          ],
        ),
      );
      return;
    }

    final exportError = ref.read(progressControllerProvider).exportError;
    if (exportError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(exportError)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiState = ref.watch(progressControllerProvider);
    final controller = ref.read(progressControllerProvider.notifier);
    final isPremium =
        ref.watch(authStateProvider).valueOrNull?.user.isPremium ?? false;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: uiState.report.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.accentTeal),
        ),
        error: (err, _) {
          final message = err is ClassifiedError
              ? err.userMessage
              : AppErrorClassifier.genericRetryMessage;
          return Center(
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
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: controller.load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        },
        data: (report) => RefreshIndicator(
          color: AppColors.accentTeal,
          onRefresh: controller.load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
            children: [
              // Header + Week / Month Toggle
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Your progress',
                      style: textTheme.headlineSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _RangeToggle(
                    selected: uiState.range,
                    onChanged: controller.setRange,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (report.weeklyTrend.isEmpty &&
                  report.skillAreas.isEmpty &&
                  report.speakingMinutesTotal == 0 &&
                  report.lessonsCompleted == 0) ...[
                Container(
                  key: const Key('progress_empty_banner'),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.tealContainer,
                    borderRadius: BorderRadius.circular(AppConstants.cardRadius),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No practice history yet',
                        style: textTheme.titleMedium?.copyWith(
                          color: AppColors.onTealContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Complete a speaking exercise or quiz to see your real score trends, skill breakdown, and mispronounced words.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.tealText,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => context.go(AppRoutes.speaking),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accentTeal,
                          foregroundColor: AppColors.onAccentTeal,
                        ),
                        child: const Text('Start Speaking Practice'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
              ScoreTrendCard(
                points: report.trendForRange(uiState.range),
                range: uiState.range,
              ),
              const SizedBox(height: 24),
              ProgressStatCardsRow(report: report),
              const SizedBox(height: 24),
              SkillsBreakdownCard(skills: report.skillAreas),
              const SizedBox(height: 24),
              MispronouncedWordsCard(
                words: report.mispronouncedWords,
                activeWord: uiState.speakingWord,
                onSpeakWord: controller.speakWord,
              ),
              const SizedBox(height: 24),
              StreakAndBadgesCard(
                days: report.calendarDays,
                badges: report.badges,
              ),
              const SizedBox(height: 24),
              WeeklyReportCard(
                nextWeekFocus: report.nextWeekFocus,
                isPremium: isPremium,
                isExporting: uiState.isExportingPdf,
                onDownloadTap: () => _handleDownloadPdf(
                  context,
                  ref,
                  isPremium: isPremium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RangeToggle extends StatelessWidget {
  const _RangeToggle({
    required this.selected,
    required this.onChanged,
  });

  final ProgressRange selected;
  final ValueChanged<ProgressRange> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RangePill(
            key: const Key('progress_tab_week'),
            label: 'Week',
            isSelected: selected == ProgressRange.week,
            onTap: () => onChanged(ProgressRange.week),
          ),
          const SizedBox(width: 4),
          _RangePill(
            key: const Key('progress_tab_month'),
            label: 'Month',
            isSelected: selected == ProgressRange.month,
            onTap: () => onChanged(ProgressRange.month),
          ),
        ],
      ),
    );
  }
}

class _RangePill extends StatelessWidget {
  const _RangePill({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: isSelected ? AppColors.primary : AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
