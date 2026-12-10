import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_colors.dart';
import 'notification_models.dart';
import 'notification_service_impl.dart';

/// Active [NotificationService] provider across the app.
final notificationServiceProvider = Provider<NotificationService>((ref) {
  return SpeakUpNotificationService();
});

/// Cached notification permission status refreshed after user prompts.
final notificationPermissionProvider =
    FutureProvider<NotificationPermissionOutcome>((ref) {
  return ref.watch(notificationServiceProvider).checkPermission();
});

/// Shows a clear explanation dialog before requesting OS notification access.
///
/// Mirrors the SpeakUp microphone permission flow: explains daily reminders,
/// evening streak alerts, and pending lesson nudges before showing the OS prompt,
/// and handles permanent denial by offering an "Open Settings" action.
Future<bool> ensureNotificationPermissionWithRationale(
  BuildContext context,
  NotificationService service, {
  WidgetRef? ref,
}) async {
  final current = await service.checkPermission();
  if (current == NotificationPermissionOutcome.granted) {
    return true;
  }

  if (!context.mounted) return false;

  if (current == NotificationPermissionOutcome.permanentlyDenied) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Enable notifications in Settings'),
        content: const Text(
          'Notifications are currently turned off in system settings. Enable notifications for SpeakUp to receive your daily practice reminder, streak alerts, and pending lesson nudges.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('open_notification_settings_button'),
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await service.openSettings();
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
    return false;
  }

  final shouldRequest = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: AppColors.tealContainer,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.notifications_active_rounded,
              size: 20,
              color: AppColors.tealText,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(child: Text('Stay on track with reminders')),
        ],
      ),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SpeakUp sends helpful study reminders so you build a steady speaking habit:',
          ),
          SizedBox(height: 10),
          _RationaleBullet(text: 'Daily practice reminder at your chosen time'),
          SizedBox(height: 6),
          _RationaleBullet(
            text: 'Evening "Your streak is in danger" check if today\'s plan is incomplete',
          ),
          SizedBox(height: 6),
          _RationaleBullet(
            text: '"Lesson pending" nudges so you can unlock the next unit',
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('decline_notification_explanation_button'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          key: const Key('allow_notification_explanation_button'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentTeal,
            foregroundColor: AppColors.onAccentTeal,
          ),
          child: const Text('Allow reminders'),
        ),
      ],
    ),
  );

  if (shouldRequest != true) return false;

  final outcome = await service.requestPermission();
  ref?.invalidate(notificationPermissionProvider);
  if (outcome != NotificationPermissionOutcome.granted && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Notification permission declined. Your reminder time was saved, and you can enable alerts anytime in Settings.',
          ),
        ),
      );
  }
  return outcome == NotificationPermissionOutcome.granted;
}

class _RationaleBullet extends StatelessWidget {
  const _RationaleBullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 3),
          child: Icon(
            Icons.check_circle_rounded,
            size: 16,
            color: AppColors.accentTeal,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
