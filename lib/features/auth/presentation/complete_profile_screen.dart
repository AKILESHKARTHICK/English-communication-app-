import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../domain/auth_validators.dart';
import 'auth_controller.dart';
import 'widgets/speakup_brand_header.dart';

/// Shown when a signed-in user (e.g. OAuth or missing DB row) does not yet
/// have a complete saved profile in the database.
class CompleteProfileScreen extends ConsumerStatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  ConsumerState<CompleteProfileScreen> createState() =>
      _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends ConsumerState<CompleteProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _collegeController = TextEditingController();
  String? _nativeLanguage;
  String? _goal;
  int _dailyMinutes = 15;
  bool _initializedFromSession = false;

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _collegeController.dispose();
    super.dispose();
  }

  void _prefillIfNeeded() {
    if (_initializedFromSession) return;
    final user = ref.read(authStateProvider).valueOrNull?.user;
    if (user == null) return;
    _initializedFromSession = true;
    if (user.name != 'Student') {
      _nameController.text = user.name;
    }
    if (user.college.isNotEmpty) {
      _collegeController.text = user.college;
    }
    _ageController.text = user.age.toString();
    if (AuthOptions.nativeLanguages.contains(user.nativeLanguage)) {
      _nativeLanguage = user.nativeLanguage;
    } else {
      _nativeLanguage ??= AuthOptions.nativeLanguages.first;
    }
    if (AuthOptions.goals.contains(user.goal)) {
      _goal = user.goal;
    } else {
      _goal ??= AuthOptions.goals.first;
    }
    if (AuthOptions.dailyMinuteChoices.contains(user.dailyMinutes)) {
      _dailyMinutes = user.dailyMinutes;
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final current = ref.read(authStateProvider).valueOrNull?.user;
    if (current == null) return;

    final updated = current.copyWith(
      name: _nameController.text.trim(),
      age: int.parse(_ageController.text.trim()),
      college: _collegeController.text.trim(),
      nativeLanguage: _nativeLanguage!,
      goal: _goal!,
      dailyMinutes: _dailyMinutes,
    );

    await ref.read(authControllerProvider.notifier).completeProfile(updated);
  }

  @override
  Widget build(BuildContext context) {
    _prefillIfNeeded();
    final authUi = ref.watch(authControllerProvider);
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
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Complete your profile',
                            key: const Key('complete_profile_title'),
                            style: textTheme.headlineSmall?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Tell us about yourself so we can personalize your speaking plan.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (authUi.errorMessage != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                authUi.errorMessage!,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: AppColors.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          TextFormField(
                            key: const Key('cp_name_field'),
                            controller: _nameController,
                            enabled: !authUi.isLoading,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Full name',
                            ),
                            validator: AuthValidators.validateFullName,
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                flex: 1,
                                child: TextFormField(
                                  key: const Key('cp_age_field'),
                                  controller: _ageController,
                                  enabled: !authUi.isLoading,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(3),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Age',
                                  ),
                                  validator: AuthValidators.validateAge,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  key: const Key('cp_college_field'),
                                  controller: _collegeController,
                                  enabled: !authUi.isLoading,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(
                                    labelText: 'School / college',
                                  ),
                                  validator: AuthValidators.validateCollege,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            key: const Key('cp_language_dropdown'),
                            initialValue: _nativeLanguage,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Native language',
                            ),
                            items: AuthOptions.nativeLanguages
                                .map(
                                  (lang) => DropdownMenuItem<String>(
                                    value: lang,
                                    child: Text(lang),
                                  ),
                                )
                                .toList(),
                            onChanged: authUi.isLoading
                                ? null
                                : (v) => setState(() => _nativeLanguage = v),
                            validator: AuthValidators.validateNativeLanguage,
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            key: const Key('cp_goal_dropdown'),
                            initialValue: _goal,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Goal',
                            ),
                            items: AuthOptions.goals
                                .map(
                                  (g) => DropdownMenuItem<String>(
                                    value: g,
                                    child: Text(g),
                                  ),
                                )
                                .toList(),
                            onChanged: authUi.isLoading
                                ? null
                                : (v) => setState(() => _goal = v),
                            validator: AuthValidators.validateGoal,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Daily time available',
                            style: textTheme.labelMedium?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children:
                                AuthOptions.dailyMinuteChoices.map((minutes) {
                              final selected = _dailyMinutes == minutes;
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: minutes ==
                                            AuthOptions.dailyMinuteChoices.last
                                        ? 0
                                        : 8,
                                  ),
                                  child: ChoiceChip(
                                    label: Text('$minutes min'),
                                    selected: selected,
                                    onSelected: authUi.isLoading
                                        ? null
                                        : (_) => setState(
                                              () => _dailyMinutes = minutes,
                                            ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 22),
                          FilledButton(
                            key: const Key('cp_submit_button'),
                            onPressed: authUi.isLoading ? null : _submit,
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
                                : const Text('Save & Continue'),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: authUi.isLoading
                                ? null
                                : () => ref
                                    .read(authControllerProvider.notifier)
                                    .signOut(),
                            child: const Text('Sign out'),
                          ),
                        ],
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
