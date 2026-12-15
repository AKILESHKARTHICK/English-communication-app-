import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import 'auth_controller.dart';
import 'widgets/speakup_brand_header.dart';

/// Email verification gate shown after signup (or unverified sign-in) until
/// the user confirms their email address via confirmation link.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final authUi = ref.read(authControllerProvider);
      if (authUi.isLoading) return;
      final session = ref.read(authStateProvider).valueOrNull;
      final email = (authUi.pendingVerificationEmail ??
              session?.user.emailOrPhone ??
              '')
          .trim();
      if (email.isNotEmpty) {
        ref
            .read(authControllerProvider.notifier)
            .checkEmailVerified(email: email, silent: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authUi = ref.watch(authControllerProvider);
    final session = ref.watch(authStateProvider).valueOrNull;
    final email = (authUi.pendingVerificationEmail ??
            session?.user.emailOrPhone ??
            '')
        .trim();
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SpeakUpBrandHeader(),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius:
                          BorderRadius.circular(AppConstants.cardRadius),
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
                        Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: const BoxDecoration(
                              color: AppColors.tealContainer,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.mark_email_unread_outlined,
                              size: 32,
                              color: AppColors.tealText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Verify your email',
                          key: const Key('verify_email_title'),
                          textAlign: TextAlign.center,
                          style: textTheme.headlineSmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          email.isNotEmpty
                              ? 'We sent a confirmation link to $email. Click the link in your inbox, then return here or tap below to continue.'
                              : 'Please click the confirmation link in your email inbox, then return here or tap below to continue.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                        if (authUi.errorMessage != null) ...[
                          const SizedBox(height: 16),
                          _MessageBanner(
                            message: authUi.errorMessage!,
                            isError: true,
                          ),
                        ] else if (authUi.infoMessage != null) ...[
                          const SizedBox(height: 16),
                          _MessageBanner(
                            message: authUi.infoMessage!,
                            isError: false,
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          key: const Key('verify_check_button'),
                          onPressed: authUi.isLoading
                              ? null
                              : () => ref
                                  .read(authControllerProvider.notifier)
                                  .checkEmailVerified(email: email),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accentTeal,
                            foregroundColor: AppColors.onAccentTeal,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: authUi.isLoading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: AppColors.onAccentTeal,
                                  ),
                                )
                              : const Text("I've verified — Continue"),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key('verify_resend_button'),
                          onPressed: authUi.isLoading
                              ? null
                              : () => ref
                                  .read(authControllerProvider.notifier)
                                  .resendVerificationEmail(email: email),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Resend verification email'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: AppColors.border),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          key: const Key('verify_back_to_login_button'),
                          onPressed: authUi.isLoading
                              ? null
                              : () async {
                                  final notifier = ref
                                      .read(authControllerProvider.notifier);
                                  if (session != null) {
                                    await notifier.signOut();
                                  } else {
                                    notifier.clearPendingVerification();
                                  }
                                },
                          child: const Text('Back to Login'),
                        ),
                      ],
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

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError ? AppColors.errorContainer : AppColors.tealContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            color:
                isError ? AppColors.onErrorContainer : AppColors.onTealContainer,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isError
                        ? AppColors.onErrorContainer
                        : AppColors.onTealContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
