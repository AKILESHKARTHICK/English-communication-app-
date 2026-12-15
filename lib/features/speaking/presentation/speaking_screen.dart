import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/app_utils.dart';
import '../data/speech_services.dart';
import '../domain/speech_recognition_service.dart';
import 'speaking_controller.dart';
import 'widgets/ai_assistant_chat_sheet.dart';
import 'widgets/live_waveform.dart';
import 'widgets/speaking_result_view.dart';

/// Speaking Practice tab screen matching Stitch Speaking Practice & Result specs.
class SpeakingScreen extends ConsumerWidget {
  const SpeakingScreen({super.key});

  Future<void> _handleMicTap(
    BuildContext context,
    WidgetRef ref,
    SpeakingUiState state,
  ) async {
    final controller = ref.read(speakingControllerProvider.notifier);

    if (state.phase == SpeakingPhase.recording) {
      await controller.stopAndScore();
      return;
    }

    final currentPermission = await controller.checkMicPermission();
    if (currentPermission == MicPermissionOutcome.granted) {
      await controller.startRecording();
      return;
    }

    if (!context.mounted) return;
    if (currentPermission == MicPermissionOutcome.permanentlyDenied) {
      await _showPermanentlyDeniedDialog(context, controller);
      return;
    }

    // Show clear explanation before triggering the OS permission prompt.
    final shouldRequest = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Microphone access needed'),
        content: const Text(
          'SpeakUp uses your microphone for on-device speech recognition so it can transcribe your speaking practice and score your pronunciation and fluency.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            key: const Key('allow_mic_explanation_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
            ),
            child: const Text('Allow microphone'),
          ),
        ],
      ),
    );

    if (shouldRequest != true) return;
    final requested = await controller.requestMicPermission();
    if (requested == MicPermissionOutcome.granted) {
      await controller.startRecording();
    }
  }

  Future<void> _showPermanentlyDeniedDialog(
    BuildContext context,
    SpeakingController controller,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Enable microphone in Settings'),
        content: const Text(
          'Microphone permission was denied permanently. Open your device settings and enable Microphone access for SpeakUp to record your speech.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await controller.openAppSettingsPage();
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  Future<void> _openExpectedSentenceDialog(
    BuildContext context,
    SpeakingController controller,
    String? initialValue,
  ) async {
    final updated = await showDialog<String?>(
      context: context,
      builder: (_) => _ExpectedSentenceDialog(initialValue: initialValue ?? ''),
    );
    if (updated != null) {
      controller.setExpectedSentence(updated);
    }
  }

  void _openAiAssistant(BuildContext context) {
    showAiAssistantChatSheet(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(speakingControllerProvider);
    final controller = ref.read(speakingControllerProvider.notifier);

    if (state.phase == SpeakingPhase.result && state.result != null) {
      return SpeakingResultView(
        result: state.result!,
        isPlayingTts: state.isPlayingTts,
        onPlayPronunciation: controller.speakCorrectPronunciation,
        onTryAgain: controller.resetPractice,
        onAiAssistantTap: () => _openAiAssistant(context),
      );
    }

    final textTheme = Theme.of(context).textTheme;
    final topic = state.currentTopic;
    final isRecording = state.phase == SpeakingPhase.recording;
    final isScoring = state.phase == SpeakingPhase.scoring;
    final hasPracticeTarget =
        topic != null || state.activeExpectedSentence != null;
    final canTapMic = !isScoring && (isRecording || hasPracticeTarget);
    final displaySeconds = isRecording
        ? state.elapsedSeconds
        : (topic?.targetSeconds ?? 90);

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 40).clamp(0, double.infinity),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            // Top Header: Title + Timer
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Speaking practice',
                  style: textTheme.headlineSmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Container(
                  key: const Key('speaking_timer_chip'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.timer_outlined,
                        size: 18,
                        color: AppColors.onPrimaryContainer,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        AppUtils.formatDurationSeconds(displaySeconds),
                        style: textTheme.titleSmall?.copyWith(
                          color: AppColors.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Topic Card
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.tealContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                "Today's topic",
                                style: textTheme.labelMedium?.copyWith(
                                  color: AppColors.onTealContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (topic != null)
                              Container(
                                key: const Key('speaking_topic_match_badge'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryContainer,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${topic.level} • ${state.locale.bcp47}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: AppColors.onPrimaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        key: const Key('new_topic_button'),
                        onPressed:
                            (isRecording || isScoring) ? null : controller.nextTopic,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('New topic'),
                        style: TextButton.styleFrom(
                          backgroundColor: AppColors.surfaceVariant,
                          foregroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (state.isLoadingTopics)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.accentTeal,
                        ),
                      ),
                    )
                  else if (state.topicsError != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.topicsError!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.error,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: controller.loadTopics,
                          child: const Text('Retry'),
                        ),
                      ],
                    )
                  else if (topic == null)
                    Text(
                      'Speaking topics are being updated. Please check back soon.',
                      key: const Key('speaking_topic_title'),
                      style: textTheme.bodyLarge?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    )
                  else
                    Text(
                      topic.title,
                      key: const Key('speaking_topic_title'),
                      style: textTheme.titleLarge?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  const SizedBox(height: 12),
                  // Locale selector (en-IN default, option en-US / en-GB) + custom expected sentence
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final loc in SpeechLocaleOption.values)
                        ChoiceChip(
                          key: Key('locale_chip_${loc.name}'),
                          label: Text(loc.bcp47),
                          selected: state.locale == loc,
                          onSelected: (isRecording || isScoring)
                              ? null
                              : (_) => controller.setLocale(loc),
                        ),
                      ActionChip(
                        key: const Key('set_expected_sentence_button'),
                        avatar: const Icon(Icons.edit_note_rounded, size: 16),
                        label: Text(
                          state.activeExpectedSentence != null
                              ? 'Edit target sentence'
                              : 'Practice exact sentence',
                        ),
                        onPressed: (isRecording || isScoring)
                            ? null
                            : () => _openExpectedSentenceDialog(
                                  context,
                                  controller,
                                  state.customExpectedSentence,
                                ),
                      ),
                    ],
                  ),
                  if (state.activeExpectedSentence != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        'Read aloud: "${state.activeExpectedSentence!}"',
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (state.permissionOutcome == MicPermissionOutcome.denied ||
                state.permissionOutcome ==
                    MicPermissionOutcome.permanentlyDenied) ...[
              const SizedBox(height: 14),
              _PermissionDeniedBanner(
                isPermanent: state.permissionOutcome ==
                    MicPermissionOutcome.permanentlyDenied,
                onActionTap: () => _handleMicTap(context, ref, state),
              ),
            ] else if (state.errorMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                key: const Key('speaking_error_banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.onErrorContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      key: const Key('speaking_error_retry_button'),
                      onPressed: isScoring
                          ? null
                          : () => _handleMicTap(context, ref, state),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.onErrorContainer,
                      ),
                      child: const Text(
                        'Retry',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Spacer(),
            // Center Waveform + Live Transcript + Controls Row
            LiveWaveform(
              isRecording: isRecording,
              soundLevel: state.soundLevel,
            ),
            if (isRecording && state.liveTranscript.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  state.liveTranscript,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _SecondaryControlButton(
                  key: const Key('speaking_stop_button'),
                  icon: Icons.stop_rounded,
                  label: 'Stop',
                  enabled: isRecording && !isScoring,
                  onTap: controller.stopAndScore,
                ),
                const SizedBox(width: 24),
                Opacity(
                  opacity: canTapMic ? 1.0 : 0.45,
                  child: Material(
                    color: isRecording ? AppColors.error : AppColors.accentTeal,
                    shape: const CircleBorder(),
                    elevation: 0,
                    child: InkWell(
                      key: const Key('speaking_mic_button'),
                      customBorder: const CircleBorder(),
                      onTap: canTapMic
                          ? () => _handleMicTap(context, ref, state)
                          : null,
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (isRecording
                                      ? AppColors.error
                                      : AppColors.accentTeal)
                                  .withValues(
                                alpha: canTapMic ? 0.35 : 0.12,
                              ),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: isScoring
                            ? const Center(
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                isRecording
                                    ? Icons.stop_rounded
                                    : Icons.mic_rounded,
                                size: 40,
                                color: isRecording
                                    ? Colors.white
                                    : AppColors.onAccentTeal,
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                _SecondaryControlButton(
                  key: const Key('speaking_retry_button'),
                  icon: Icons.replay_rounded,
                  label: 'Retry',
                  enabled: !isScoring &&
                      (isRecording || state.liveTranscript.isNotEmpty),
                  onTap: controller.resetPractice,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              isScoring
                  ? 'Scoring your speaking...'
                  : isRecording
                      ? 'Listening... tap mic or Stop to finish'
                      : hasPracticeTarget
                          ? 'Tap to record'
                          : 'Enter a target sentence above or wait for topics to load.',
              key: const Key('speaking_mic_status_text'),
              textAlign: TextAlign.center,
              style: textTheme.bodyLarge?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            const Spacer(),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: () => _openAiAssistant(context),
                icon: const Icon(Icons.smart_toy_outlined, size: 18),
                label: const Text('AI Assistant'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
          ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryControlButton extends StatelessWidget {
  const _SecondaryControlButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Material(
            color: AppColors.surface,
            shape: const CircleBorder(
              side: BorderSide(color: AppColors.border),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? onTap : null,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Icon(icon, color: AppColors.primary, size: 22),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _PermissionDeniedBanner extends StatelessWidget {
  const _PermissionDeniedBanner({
    required this.isPermanent,
    required this.onActionTap,
  });

  final bool isPermanent;
  final VoidCallback onActionTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const Key('mic_permission_denied_banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.orangeContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.highlightOrange),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.mic_off_rounded,
            color: AppColors.onOrangeContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isPermanent
                  ? 'Microphone access is disabled. Open Settings to allow SpeakUp.'
                  : 'Microphone permission was denied. Tap Allow to try again.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.onOrangeContainer,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onActionTap,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.onOrangeContainer,
            ),
            child: Text(isPermanent ? 'Settings' : 'Allow'),
          ),
        ],
      ),
    );
  }
}

class _ExpectedSentenceDialog extends StatefulWidget {
  const _ExpectedSentenceDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_ExpectedSentenceDialog> createState() =>
      _ExpectedSentenceDialogState();
}

class _ExpectedSentenceDialogState extends State<_ExpectedSentenceDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Expected sentence to practice'),
      content: TextField(
        key: const Key('expected_sentence_text_field'),
        controller: _controller,
        maxLines: 3,
        decoration: const InputDecoration(
          hintText: 'Enter an exact sentence to compare your speech against',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(''),
          child: const Text('Clear'),
        ),
        FilledButton(
          key: const Key('save_expected_sentence_button'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
