import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/ai_chat_models.dart';
import '../ai_chat_controller.dart';

/// Opens the Stitch-matched AI Assistant chat bottom sheet.
Future<void> showAiAssistantChatSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppColors.primary.withValues(alpha: 0.40),
    builder: (_) => const AiAssistantChatSheet(),
  );
}

/// Modal bottom sheet for AI Speaking Coach & Mock Interview practice.
class AiAssistantChatSheet extends ConsumerStatefulWidget {
  const AiAssistantChatSheet({super.key});

  @override
  ConsumerState<AiAssistantChatSheet> createState() =>
      _AiAssistantChatSheetState();
}

class _AiAssistantChatSheetState extends ConsumerState<AiAssistantChatSheet> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendCurrentText() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final state = ref.read(aiChatControllerProvider);
    if (!state.isPremium && state.limitReached) {
      _showUpgradeDialog(context);
      return;
    }
    _textController.clear();
    await ref.read(aiChatControllerProvider.notifier).sendMessage(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showUpgradeDialog(BuildContext sheetContext) {
    showDialog<void>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Upgrade to SpeakUp Plus'),
        content: const Text(
          'Free accounts include 5 AI Assistant messages per day. Pay for SpeakUp Plus to unlock unlimited speaking coaching and mock interviews.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Not now'),
          ),
          FilledButton(
            key: const Key('ai_dialog_pay_upgrade_button'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              Navigator.of(sheetContext).pop();
              sheetContext.go(AppRoutes.profile);
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
            ),
            child: const Text('Go to Premium & Pay'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiChatControllerProvider);
    ref.listen<AiChatUiState>(aiChatControllerProvider, (prev, next) {
      if ((prev?.messages.length ?? 0) != next.messages.length ||
          (prev?.isSending ?? false) != next.isSending) {
        _scrollToBottom();
      }
      if (!(prev?.limitReached ?? false) &&
          next.limitReached &&
          (next.errorMessage?.isNotEmpty ?? false) &&
          mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showUpgradeDialog(context);
        });
      }
    });
    final controller = ref.read(aiChatControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: screenHeight * 0.85,
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Color(0x2E1F3A5F),
                blurRadius: 32,
                offset: Offset(0, -8),
              ),
            ],
          ),
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(
                                color: AppColors.tealContainer,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.smart_toy_outlined,
                                color: AppColors.tealText,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'AI Assistant',
                                  style: textTheme.titleMedium?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  state.mode.label,
                                  key: const Key('ai_chat_mode_subtitle'),
                                  style: textTheme.labelSmall?.copyWith(
                                    color: AppColors.tealText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Material(
                          color: AppColors.surfaceVariant,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const Key('ai_chat_close_button'),
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.of(context).pop(),
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(
                                Icons.close_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Coach / Mock Interview mode toggle
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceVariant,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _ModePill(
                              key: const Key('ai_mode_coach_tab'),
                              label: 'Speaking coach',
                              selected: state.mode == AiChatMode.coach,
                              onTap: () => controller.setMode(AiChatMode.coach),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: _ModePill(
                              key: const Key('ai_mode_interview_tab'),
                              label: 'Mock interview',
                              selected: state.mode == AiChatMode.mockInterview,
                              onTap: () {
                                controller.setMode(AiChatMode.mockInterview);
                                _scrollToBottom();
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              // Conversation Messages
              Expanded(
                child: ListView.separated(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(20),
                  itemCount:
                      state.messages.length + (state.isSending ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 16),
                  itemBuilder: (context, index) {
                    if (index >= state.messages.length) {
                      return const _TypingIndicatorBubble();
                    }
                    final message = state.messages[index];
                    return message.isUser
                        ? _UserMessageBubble(
                            message: message,
                            onRetry: message.isFailed && !state.isSending
                                ? () => controller.retryMessage(message.id)
                                : null,
                          )
                        : _AiMessageBubble(message: message);
                  },
                ),
              ),
              // Footer Input Bar & Quota Counter
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state.errorMessage != null || state.limitReached) ...[
                      Container(
                        key: const Key('ai_chat_error_banner'),
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.errorContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                state.errorMessage ??
                                    'Daily free limit reached (5/5). Pay for SpeakUp Plus for unlimited messages.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.onErrorContainer,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (state.limitReached) ...[
                              const SizedBox(width: 8),
                              FilledButton(
                                key: const Key('ai_limit_upgrade_button'),
                                onPressed: () => _showUpgradeDialog(context),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.accentTeal,
                                  foregroundColor: AppColors.onAccentTeal,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  minimumSize: Size.zero,
                                ),
                                child: const Text('Upgrade'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            padding: const EdgeInsets.only(left: 12, right: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    key: const Key('ai_chat_text_field'),
                                    controller: _textController,
                                    enabled: !state.isSending,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _sendCurrentText(),
                                    decoration: InputDecoration(
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      fillColor: Colors.transparent,
                                      hintText: state.mode ==
                                              AiChatMode.mockInterview
                                          ? 'Answer the interviewer...'
                                          : 'Ask about grammar or phrasing...',
                                      hintStyle: const TextStyle(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  key: const Key('ai_chat_mic_button'),
                                  tooltip: state.isListeningVoice
                                      ? 'Stop voice input'
                                      : 'Speak message',
                                  onPressed: state.isSending
                                      ? null
                                      : () => controller.toggleVoiceInput(
                                            onTranscriptUpdate: (recognized) {
                                              _textController.text = recognized;
                                              _textController.selection =
                                                  TextSelection.collapsed(
                                                offset: recognized.length,
                                              );
                                            },
                                          ),
                                  icon: Icon(
                                    state.isListeningVoice
                                        ? Icons.stop_circle_rounded
                                        : Icons.mic_rounded,
                                    color: state.isListeningVoice
                                        ? AppColors.error
                                        : AppColors.tealText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: state.isSending
                              ? AppColors.accentTeal.withValues(alpha: 0.5)
                              : AppColors.accentTeal,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            key: const Key('ai_chat_send_button'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: state.isSending ? null : _sendCurrentText,
                            child: const SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(
                                Icons.send_rounded,
                                color: AppColors.onAccentTeal,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (state.isPremium)
                      Text(
                        'Unlimited messages • SpeakUp Plus',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.tealText,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${state.remainingFreeMessages} free messages left today - ',
                            key: const Key('ai_chat_quota_text'),
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          GestureDetector(
                            key: const Key('ai_chat_upgrade_link'),
                            onTap: () => _showUpgradeDialog(context),
                            child: Text(
                              'Upgrade',
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.tealText,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: selected ? AppColors.primary : AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  const _UserMessageBubble({
    required this.message,
    this.onRetry,
  });

  final AiChatMessage message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: message.isFailed ? AppColors.error : AppColors.primary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(4),
                ),
              ),
              child: Text(
                message.rawText,
                style: textTheme.bodyLarge?.copyWith(
                  color: Colors.white,
                ),
              ),
            ),
            if (message.isFailed && onRetry != null) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                key: Key('ai_retry_${message.id}'),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Failed to send • Tap to Retry'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.error,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AiMessageBubble extends StatelessWidget {
  const _AiMessageBubble({required this.message});

  final AiChatMessage message;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(4),
          topRight: Radius.circular(16),
          bottomLeft: Radius.circular(16),
          bottomRight: Radius.circular(16),
        ),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.successContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  message.tag ?? 'Natural phrasing',
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.onSuccessContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(
                Icons.smart_toy_outlined,
                color: AppColors.tealText,
                size: 18,
              ),
            ],
          ),
          if (message.correctedSentence != null &&
              message.correctedSentence!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '"${message.correctedSentence!}"',
              style: textTheme.titleMedium?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (message.explanation != null &&
              message.explanation!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              message.explanation!,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (message.followUp != null && message.followUp!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                message.followUp!,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.onPrimaryContainer,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TypingIndicatorBubble extends StatelessWidget {
  const _TypingIndicatorBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accentTeal,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Thinking...',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
