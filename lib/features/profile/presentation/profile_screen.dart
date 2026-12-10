import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/notifications/notification_permission_dialog.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../home/presentation/widgets/ad_banner_slot.dart';
import 'profile_controller.dart';
import 'widgets/premium_plan_card.dart';
import 'widgets/profile_dialogs.dart';
import 'widgets/profile_header_card.dart';

/// Profile, settings, RevenueCat Premium, AdMob banner, and account management.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _premiumKey = GlobalKey();
  String? _initializedUid;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authStateProvider).valueOrNull;
    final user = session?.user;
    final profileState = ref.watch(profileControllerProvider);

    ref.listen<ProfileUiState>(profileControllerProvider, (prev, next) {
      if (!mounted) return;
      if (next.statusMessage != null &&
          next.statusMessage != prev?.statusMessage) {
        _showSnackBar(next.statusMessage!);
        ref.read(profileControllerProvider.notifier).clearMessages();
      } else if (next.errorMessage != null &&
          next.errorMessage != prev?.errorMessage) {
        _showSnackBar(next.errorMessage!, isError: true);
        ref.read(profileControllerProvider.notifier).clearMessages();
      }
    });

    if (user == null) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_initializedUid != user.uid) {
      _initializedUid = user.uid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(profileControllerProvider.notifier).initializeForUser(user);
        }
      });
    }

    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        title: Text(
          'Profile',
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: AppColors.border),
        ),
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          ProfileHeaderCard(
            user: user,
            isUploadingPhoto: profileState.isUploadingPhoto,
            onEditPhotoTap: () => ref
                .read(profileControllerProvider.notifier)
                .uploadProfilePhoto(user),
          ),
          const SizedBox(height: 24),
          Container(
            key: _premiumKey,
            child: PremiumPlanCard(
              isPremium: user.isPremium,
              plans: profileState.plans,
              selectedPlanId: profileState.selectedPlanId,
              isLoadingPlans: profileState.isLoadingPlans,
              plansError: profileState.plansError,
              isBusy: profileState.isBusy,
              onRetryPlans: () => ref
                  .read(profileControllerProvider.notifier)
                  .loadPlansAndEntitlement(user),
              onSelectPlan: (planId) => ref
                  .read(profileControllerProvider.notifier)
                  .selectPlan(planId),
              onUpgradeTap: () => _confirmAndPay(user, profileState),
              onRestoreTap: () => ref
                  .read(profileControllerProvider.notifier)
                  .restorePurchases(user),
            ),
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Settings',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ),
          _SettingsCard(
            children: [
              _SettingsRow(
                key: const Key('settings_edit_details'),
                icon: Icons.person_outline_rounded,
                title: 'Edit details',
                onTap: () => _handleEditDetails(user),
              ),
              _SettingsRow(
                key: const Key('settings_change_password'),
                icon: Icons.lock_outline_rounded,
                title: 'Change password',
                onTap: _handleChangePassword,
              ),
              _SettingsRow(
                key: const Key('settings_notification_time'),
                icon: Icons.notifications_none_rounded,
                title: 'Notification time',
                trailingText: _formatTimeOfDay(
                  context,
                  user.notificationHour,
                  user.notificationMinute,
                ),
                onTap: () => _handleNotificationTime(user),
              ),
              _SettingsRow(
                key: const Key('settings_language'),
                icon: Icons.translate_rounded,
                title: 'Language',
                trailingText: user.nativeLanguage,
                onTap: () => _handleLanguage(user),
              ),
              _SettingsRow(
                key: const Key('settings_daily_goal'),
                icon: Icons.flag_outlined,
                title: 'Daily goal',
                trailingText: '${user.dailyMinutes} min',
                onTap: () => _handleDailyGoal(user),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsCard(
            children: [
              _SettingsRow(
                key: const Key('legal_privacy_policy'),
                icon: Icons.shield_outlined,
                title: 'Privacy policy',
                onTap: () => _showLegalSheet(
                  title: 'Privacy policy',
                  body:
                      'SpeakUp collects your profile details, placement test scores, speaking transcripts, and progress metrics strictly to personalize your English learning plan.\n\n'
                      '• Free accounts show non-personalized, child-safe ads (G-rated content only).\n'
                      '• You can permanently delete your account and all stored Firestore/Storage data anytime from this screen.',
                ),
              ),
              _SettingsRow(
                key: const Key('legal_terms'),
                icon: Icons.description_outlined,
                title: 'Terms',
                onTap: () => _showLegalSheet(
                  title: 'Terms of service',
                  body:
                      'SpeakUp provides student communication exercises, pronunciation feedback, and AI-assisted speaking prompts.\n\n'
                      'Subscriptions are billed through Google Play and can be managed or cancelled anytime from your Play Store account settings. Restore purchases syncs your entitlement across devices.',
                ),
              ),
              _SettingsRow(
                key: const Key('legal_support'),
                icon: Icons.help_outline_rounded,
                title: 'Support and feedback',
                onTap: _showSupportSheet,
              ),
            ],
          ),
          if (!user.isPremium) ...[
            const SizedBox(height: 20),
            AdBannerSlot(onRemoveAdsTap: _scrollToPremium),
          ],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const Key('profile_sign_out_button'),
            onPressed: profileState.isBusy
                ? null
                : () => ref.read(authControllerProvider.notifier).signOut(),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary, width: 1.5),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.logout_rounded, size: 20),
            label: const Text(
              'Logout',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              key: const Key('delete_account_button'),
              onPressed: profileState.isBusy ? null : _handleDeleteAccount,
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              child: const Text(
                'Delete account',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _scrollToPremium() {
    final targetContext = _premiumKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _confirmAndPay(
    SpeakUpUser user,
    ProfileUiState profileState,
  ) async {
    final plan = profileState.selectedPlan;
    if (plan == null) return;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Confirm Payment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SpeakUp Plus (${plan.durationLabel})',
              style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Amount due: ${plan.priceLabel} (INR)',
              style: Theme.of(dialogContext).textTheme.bodyLarge?.copyWith(
                    color: AppColors.tealText,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 10),
            const Text(
              'You will be asked to complete payment via UPI, Card, or Netbanking through Razorpay Checkout. SpeakUp Plus activates once payment is verified.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_pay_now_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
            ),
            child: Text('Pay ${plan.priceLabel} now'),
          ),
        ],
      ),
    );

    if (proceed == true && mounted) {
      await ref
          .read(profileControllerProvider.notifier)
          .purchaseSelectedPlan(user);
    }
  }

  Future<void> _handleEditDetails(SpeakUpUser user) async {
    final edited = await showEditDetailsDialog(context, user);
    if (edited == null || !mounted) return;
    await ref.read(profileControllerProvider.notifier).updateDetails(
      user,
      name: edited.name,
      age: edited.age,
      college: edited.college,
      goal: edited.goal,
    );
  }

  Future<void> _handleChangePassword() async {
    final newPassword = await showChangePasswordDialog(context);
    if (newPassword == null || !mounted) return;
    await ref
        .read(profileControllerProvider.notifier)
        .changePassword(newPassword);
  }

  Future<void> _handleNotificationTime(SpeakUpUser user) async {
    final notificationService = ref.read(notificationServiceProvider);
    final granted = await ensureNotificationPermissionWithRationale(
      context,
      notificationService,
      ref: ref,
    );
    if (!granted || !mounted) return;

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: user.notificationHour,
        minute: user.notificationMinute,
      ),
    );
    if (picked == null || !mounted) return;
    await ref
        .read(profileControllerProvider.notifier)
        .updateNotificationTime(user, hour: picked.hour, minute: picked.minute);
  }

  Future<void> _handleLanguage(SpeakUpUser user) async {
    final selected = await showLanguagePickerDialog(
      context,
      user.nativeLanguage,
    );
    if (selected == null || selected == user.nativeLanguage || !mounted) return;
    await ref
        .read(profileControllerProvider.notifier)
        .updateLanguage(user, selected);
  }

  Future<void> _handleDailyGoal(SpeakUpUser user) async {
    final selected = await showDailyGoalDialog(context, user.dailyMinutes);
    if (selected == null || selected == user.dailyMinutes || !mounted) return;
    await ref
        .read(profileControllerProvider.notifier)
        .updateDailyGoal(user, selected);
  }

  Future<void> _handleDeleteAccount() async {
    final confirmed = await showDeleteAccountConfirmDialog(context);
    if (!confirmed || !mounted) return;
    await ref.read(profileControllerProvider.notifier).deleteAccount();
  }

  Future<void> _showLegalSheet({
    required String title,
    required String body,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                body,
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSupportSheet() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Support and feedback',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Need help with subscriptions, audio scoring, or account recovery? Reach out to our student support desk.',
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  final uri = Uri(
                    scheme: 'mailto',
                    path: 'support@speakup.app',
                    queryParameters: const {'subject': 'SpeakUp Student Support'},
                  );
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri);
                  } else if (mounted) {
                    _showSnackBar('Email support@speakup.app for assistance.');
                  }
                },
                icon: const Icon(Icons.mail_outline_rounded),
                label: const Text('Email support@speakup.app'),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatTimeOfDay(BuildContext context, int hour, int minute) {
    final localizations = MaterialLocalizations.of(context);
    return localizations.formatTimeOfDay(
      TimeOfDay(hour: hour, minute: minute),
    );
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.error : AppColors.primary,
        ),
      );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 1,
                thickness: 1,
                indent: 52,
                color: AppColors.border,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailingText,
  });

  final IconData icon;
  final String title;
  final String? trailingText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Icon(icon, size: 22, color: AppColors.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: AppColors.primary,
                ),
              ),
            ),
            if (trailingText != null) ...[
              Text(
                trailingText!,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
            ],
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
