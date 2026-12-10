import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../domain/auth_validators.dart';
import '../auth_controller.dart';

/// Modal dialog enabling students to request a Firebase password reset link.
class ForgotPasswordDialog extends ConsumerStatefulWidget {
  const ForgotPasswordDialog({
    super.key,
    this.initialEmail = '',
  });

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordDialog> createState() =>
      _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<ForgotPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  String? _localError;
  bool _isSending = false;
  bool _sentSuccessfully = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(
      text: AuthValidators.isValidEmail(widget.initialEmail)
          ? widget.initialEmail.trim()
          : '',
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submitReset() async {
    setState(() => _localError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSending = true);
    final success = await ref
        .read(authControllerProvider.notifier)
        .sendPasswordReset(_emailController.text.trim());

    if (!mounted) return;
    final authError = ref.read(authControllerProvider).errorMessage;
    setState(() {
      _isSending = false;
      if (success) {
        _sentSuccessfully = true;
      } else {
        _localError = authError ?? 'Could not send reset email.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'Reset password',
        style: textTheme.titleLarge?.copyWith(color: AppColors.primary),
      ),
      content: _sentSuccessfully
          ? Text(
              'We sent a password reset link to ${_emailController.text.trim()}. Check your inbox and follow the instructions.',
              style: textTheme.bodyMedium,
            )
          : Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter your registered email address and we will send you a link to reset your password.',
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    enabled: !_isSending,
                    decoration: const InputDecoration(
                      labelText: 'Email address',
                      hintText: 'Enter your email address',
                    ),
                    validator: AuthValidators.validateEmailOnly,
                  ),
                  if (_localError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _localError!,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
      actions: [
        TextButton(
          onPressed: _isSending ? null : () => Navigator.of(context).pop(),
          child: Text(_sentSuccessfully ? 'Done' : 'Cancel'),
        ),
        if (!_sentSuccessfully)
          FilledButton(
            onPressed: _isSending ? null : _submitReset,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
            ),
            child: _isSending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Send link'),
          ),
      ],
    );
  }
}
