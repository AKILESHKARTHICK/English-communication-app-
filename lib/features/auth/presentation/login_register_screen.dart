import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../domain/auth_user.dart';
import '../domain/auth_validators.dart';
import 'auth_controller.dart';
import 'widgets/forgot_password_dialog.dart';
import 'widgets/speakup_brand_header.dart';

/// Auth mode controlled by the segmented Login / Register toggle.
enum AuthMode { login, register }

/// Stitch-matched Login and Register screen with inline validation, Google
/// Sign-In, Forgot Password flow, and loading/error states.
class LoginRegisterScreen extends ConsumerStatefulWidget {
  const LoginRegisterScreen({
    super.key,
    this.initialMode = AuthMode.login,
  });

  final AuthMode initialMode;

  @override
  ConsumerState<LoginRegisterScreen> createState() =>
      _LoginRegisterScreenState();
}

class _LoginRegisterScreenState extends ConsumerState<LoginRegisterScreen> {
  final _loginFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();

  late AuthMode _mode;

  // Login controllers.
  final _loginIdentifierController = TextEditingController();
  final _loginPasswordController = TextEditingController();
  bool _obscureLoginPassword = true;

  // Register controllers & selections.
  final _regNameController = TextEditingController();
  final _regIdentifierController = TextEditingController();
  final _regPasswordController = TextEditingController();
  final _regAgeController = TextEditingController();
  final _regCollegeController = TextEditingController();
  bool _obscureRegPassword = true;
  String? _selectedLanguage = AuthOptions.nativeLanguages.first;
  String? _selectedGoal = AuthOptions.goals.first;
  int _selectedDailyMinutes = 15;
  bool _acceptedTerms = false;
  bool _showTermsError = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    final lastEmail = ref.read(authControllerProvider).lastUsedEmail;
    if (lastEmail != null && lastEmail.isNotEmpty) {
      _loginIdentifierController.text = lastEmail;
    }
  }

  @override
  void dispose() {
    _loginIdentifierController.dispose();
    _loginPasswordController.dispose();
    _regNameController.dispose();
    _regIdentifierController.dispose();
    _regPasswordController.dispose();
    _regAgeController.dispose();
    _regCollegeController.dispose();
    super.dispose();
  }

  void _switchMode(AuthMode target) {
    if (_mode == target) return;
    ref.read(authControllerProvider.notifier).clearMessages();
    if (target == AuthMode.register &&
        _regIdentifierController.text.trim().isEmpty &&
        _loginIdentifierController.text.trim().isNotEmpty) {
      _regIdentifierController.text = _loginIdentifierController.text.trim();
    } else if (target == AuthMode.login &&
        _loginIdentifierController.text.trim().isEmpty &&
        _regIdentifierController.text.trim().isNotEmpty) {
      _loginIdentifierController.text = _regIdentifierController.text.trim();
    }
    setState(() {
      _mode = target;
      _showTermsError = false;
    });
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    if (!(_loginFormKey.currentState?.validate() ?? false)) return;

    await ref.read(authControllerProvider.notifier).login(
          identifier: _loginIdentifierController.text.trim(),
          password: _loginPasswordController.text,
        );
  }

  Future<void> _submitRegister() async {
    FocusScope.of(context).unfocus();
    final isFormValid = _registerFormKey.currentState?.validate() ?? false;
    setState(() => _showTermsError = !_acceptedTerms);

    if (!isFormValid || !_acceptedTerms) return;

    final request = RegisterRequest(
      fullName: _regNameController.text.trim(),
      identifier: _regIdentifierController.text.trim(),
      password: _regPasswordController.text,
      age: int.parse(_regAgeController.text.trim()),
      college: _regCollegeController.text.trim(),
      nativeLanguage: _selectedLanguage!,
      goal: _selectedGoal!,
      dailyMinutes: _selectedDailyMinutes,
    );

    await ref.read(authControllerProvider.notifier).register(request);
  }

  Future<void> _submitGoogleSignIn() async {
    FocusScope.of(context).unfocus();
    await ref.read(authControllerProvider.notifier).signInWithGoogle();
  }

  void _openForgotPassword() {
    showDialog<void>(
      context: context,
      builder: (_) => ForgotPasswordDialog(
        initialEmail: _loginIdentifierController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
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
                  _ModeToggleBar(
                    mode: _mode,
                    enabled: !authState.isLoading,
                    onChanged: _switchMode,
                  ),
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
                        if (authState.errorMessage != null) ...[
                          _StatusBanner(
                            message: authState.errorMessage!,
                            isError: true,
                          ),
                          const SizedBox(height: 16),
                        ] else if (authState.infoMessage != null) ...[
                          _StatusBanner(
                            message: authState.infoMessage!,
                            isError: false,
                          ),
                          const SizedBox(height: 16),
                        ],
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: _mode == AuthMode.login
                              ? _buildLoginForm(authState, textTheme)
                              : _buildRegisterForm(authState, textTheme),
                        ),
                      ],
                    ),
                  ),
                  if (_mode == AuthMode.register) ...[
                    const SizedBox(height: 20),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Already have an account? ',
                          style: textTheme.bodyLarge?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        GestureDetector(
                          onTap: authState.isLoading
                              ? null
                              : () => _switchMode(AuthMode.login),
                          child: Text(
                            'Login',
                            style: textTheme.labelLarge?.copyWith(
                              color: AppColors.tealText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginForm(AuthUiState authState, TextTheme textTheme) {
    if (_loginIdentifierController.text.isEmpty &&
        (authState.lastUsedEmail?.isNotEmpty ?? false)) {
      _loginIdentifierController.text = authState.lastUsedEmail!;
    }
    return Form(
      key: _loginFormKey,
      child: Column(
        key: const ValueKey('login_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldLabel('Email address'),
          const SizedBox(height: 4),
          TextFormField(
            key: const Key('login_identifier_field'),
            controller: _loginIdentifierController,
            enabled: !authState.isLoading,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            decoration: _inputDecoration(hint: 'Enter your email address'),
            validator: AuthValidators.validateEmailOnly,
          ),
          const SizedBox(height: 16),
          _FieldLabel('Password'),
          const SizedBox(height: 4),
          TextFormField(
            key: const Key('login_password_field'),
            controller: _loginPasswordController,
            enabled: !authState.isLoading,
            obscureText: _obscureLoginPassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) => _submitLogin(),
            decoration: _inputDecoration(
              hint: 'Enter your password',
              suffixIcon: IconButton(
                key: const Key('toggle_login_password'),
                tooltip:
                    _obscureLoginPassword ? 'Show password' : 'Hide password',
                onPressed: () => setState(
                  () => _obscureLoginPassword = !_obscureLoginPassword,
                ),
                icon: Icon(
                  _obscureLoginPassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            validator: AuthValidators.validatePassword,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('forgot_password_button'),
              onPressed: authState.isLoading ? null : _openForgotPassword,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.tealText,
                padding:
                    const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Forgot password?',
                style: textTheme.labelMedium?.copyWith(
                  color: AppColors.tealText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _PrimaryTealButton(
            key: const Key('login_submit_button'),
            label: 'Login',
            isLoading: authState.isLoading,
            onPressed: _submitLogin,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(child: Divider(color: AppColors.border)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'or',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: AppColors.border)),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const Key('google_signin_button'),
            onPressed: authState.isLoading ? null : _submitGoogleSignIn,
            icon: const GoogleMarkIcon(),
            label: Text(
              'Continue with Google',
              style: textTheme.labelLarge?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.background,
              side: const BorderSide(color: AppColors.border),
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterForm(AuthUiState authState, TextTheme textTheme) {
    return Form(
      key: _registerFormKey,
      child: Column(
        key: const ValueKey('register_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldLabel('Full name'),
          const SizedBox(height: 4),
          TextFormField(
            key: const Key('reg_name_field'),
            controller: _regNameController,
            enabled: !authState.isLoading,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(hint: 'Enter your full name'),
            validator: AuthValidators.validateFullName,
          ),
          const SizedBox(height: 16),
          _FieldLabel('Email address'),
          const SizedBox(height: 4),
          TextFormField(
            key: const Key('reg_identifier_field'),
            controller: _regIdentifierController,
            enabled: !authState.isLoading,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(hint: 'Enter your email address'),
            validator: AuthValidators.validateEmailOnly,
          ),
          const SizedBox(height: 16),
          _FieldLabel('Password'),
          const SizedBox(height: 4),
          TextFormField(
            key: const Key('reg_password_field'),
            controller: _regPasswordController,
            enabled: !authState.isLoading,
            obscureText: _obscureRegPassword,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: _inputDecoration(
              hint: 'Create a password (min 8 chars)',
              suffixIcon: IconButton(
                key: const Key('toggle_reg_password'),
                tooltip:
                    _obscureRegPassword ? 'Show password' : 'Hide password',
                onPressed: () =>
                    setState(() => _obscureRegPassword = !_obscureRegPassword),
                icon: Icon(
                  _obscureRegPassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            validator: AuthValidators.validatePassword,
          ),
          const SizedBox(height: 8),
          _PasswordStrengthMeter(password: _regPasswordController.text),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FieldLabel('Age'),
                    const SizedBox(height: 4),
                    TextFormField(
                      key: const Key('reg_age_field'),
                      controller: _regAgeController,
                      enabled: !authState.isLoading,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      textInputAction: TextInputAction.next,
                      decoration: _inputDecoration(hint: '19'),
                      validator: AuthValidators.validateAge,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FieldLabel('School / college name'),
                    const SizedBox(height: 4),
                    TextFormField(
                      key: const Key('reg_college_field'),
                      controller: _regCollegeController,
                      enabled: !authState.isLoading,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration:
                          _inputDecoration(hint: 'Lincoln High / State Univ.'),
                      validator: AuthValidators.validateCollege,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _FieldLabel('Native language'),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            key: const Key('reg_language_dropdown'),
            initialValue: _selectedLanguage,
            isExpanded: true,
            decoration: _inputDecoration(hint: 'Select native language'),
            items: AuthOptions.nativeLanguages
                .map(
                  (lang) => DropdownMenuItem<String>(
                    value: lang,
                    child: Text(lang),
                  ),
                )
                .toList(),
            onChanged: authState.isLoading
                ? null
                : (value) => setState(() => _selectedLanguage = value),
            validator: AuthValidators.validateNativeLanguage,
          ),
          const SizedBox(height: 16),
          _FieldLabel('Goal'),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            key: const Key('reg_goal_dropdown'),
            initialValue: _selectedGoal,
            isExpanded: true,
            decoration: _inputDecoration(hint: 'Select your speaking goal'),
            items: AuthOptions.goals
                .map(
                  (goal) => DropdownMenuItem<String>(
                    value: goal,
                    child: Text(goal),
                  ),
                )
                .toList(),
            onChanged: authState.isLoading
                ? null
                : (value) => setState(() => _selectedGoal = value),
            validator: AuthValidators.validateGoal,
          ),
          const SizedBox(height: 16),
          _FieldLabel('Daily time available'),
          const SizedBox(height: 8),
          Row(
            children: AuthOptions.dailyMinuteChoices.map((minutes) {
              final isSelected = _selectedDailyMinutes == minutes;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: minutes == AuthOptions.dailyMinuteChoices.last
                        ? 0
                        : 8,
                  ),
                  child: InkWell(
                    key: Key('daily_time_chip_$minutes'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: authState.isLoading
                        ? null
                        : () => setState(() => _selectedDailyMinutes = minutes),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.tealContainer
                            : AppColors.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.accentTeal
                              : AppColors.border,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$minutes min',
                        style: textTheme.labelMedium?.copyWith(
                          color: isSelected
                              ? AppColors.onTealContainer
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          InkWell(
            key: const Key('reg_terms_row'),
            borderRadius: BorderRadius.circular(8),
            onTap: authState.isLoading
                ? null
                : () => setState(() {
                      _acceptedTerms = !_acceptedTerms;
                      if (_acceptedTerms) _showTermsError = false;
                    }),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  key: const Key('reg_terms_checkbox'),
                  value: _acceptedTerms,
                  activeColor: AppColors.accentTeal,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  onChanged: authState.isLoading
                      ? null
                      : (value) => setState(() {
                            _acceptedTerms = value ?? false;
                            if (_acceptedTerms) _showTermsError = false;
                          }),
                ),
                Expanded(
                  child: Text(
                    'I agree to the Terms and Privacy Policy',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_showTermsError)
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 4),
              child: Text(
                'Please accept the Terms and Privacy Policy',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.error,
                ),
              ),
            ),
          const SizedBox(height: 20),
          _PrimaryTealButton(
            key: const Key('register_submit_button'),
            label: 'Create account',
            isLoading: authState.isLoading,
            onPressed: _submitRegister,
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.textSecondary),
      filled: true,
      fillColor: AppColors.background,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.accentTeal, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.error, width: 1.5),
      ),
    );
  }
}

class _ModeToggleBar extends StatelessWidget {
  const _ModeToggleBar({
    required this.mode,
    required this.enabled,
    required this.onChanged,
  });

  final AuthMode mode;
  final bool enabled;
  final ValueChanged<AuthMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentTab(
              key: const Key('tab_login'),
              label: 'Login',
              selected: mode == AuthMode.login,
              onTap: enabled ? () => onChanged(AuthMode.login) : null,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SegmentTab(
              key: const Key('tab_register'),
              label: 'Register',
              selected: mode == AuthMode.register,
              onTap: enabled ? () => onChanged(AuthMode.register) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  const _SegmentTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(vertical: 10),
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
          style: textTheme.labelLarge?.copyWith(
            color: selected ? AppColors.primary : AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
    );
  }
}

class _PrimaryTealButton extends StatelessWidget {
  const _PrimaryTealButton({
    super.key,
    required this.label,
    required this.isLoading,
    required this.onPressed,
  });

  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return FilledButton(
      onPressed: isLoading ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accentTeal,
        foregroundColor: AppColors.onAccentTeal,
        disabledBackgroundColor: AppColors.accentTeal.withValues(alpha: 0.6),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      child: isLoading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.onAccentTeal,
              ),
            )
          : Text(
              label,
              style: textTheme.labelLarge?.copyWith(
                color: AppColors.onAccentTeal,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final bgColor = isError ? AppColors.errorContainer : AppColors.tealContainer;
    final fgColor =
        isError ? AppColors.onErrorContainer : AppColors.onTealContainer;
    final icon = isError ? Icons.error_outline : Icons.check_circle_outline;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fgColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: fgColor,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PasswordStrengthMeter extends StatelessWidget {
  const _PasswordStrengthMeter({required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final strength = AuthValidators.evaluatePasswordStrength(password);
    final Color activeColor = switch (strength.score) {
      <= 1 => AppColors.error,
      2 => AppColors.highlightOrange,
      3 => AppColors.accentTeal,
      _ => AppColors.success,
    };

    return Column(
      key: const Key('password_strength_meter'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: List<Widget>.generate(4, (index) {
            final filled = index < strength.score;
            return Expanded(
              child: Container(
                height: 4,
                margin: EdgeInsets.only(right: index < 3 ? 4 : 0),
                decoration: BoxDecoration(
                  color: filled ? activeColor : AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 4),
        Text(
          'Password strength: ${strength.label}',
          key: const Key('password_strength_label'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: strength.score == 0
                    ? AppColors.textSecondary
                    : activeColor,
                fontWeight: FontWeight.w600,
              ),
        ),
      ],
    );
  }
}
