import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../auth/domain/auth_user.dart';
import '../../../auth/domain/auth_validators.dart';

class EditedProfileDetails {
  const EditedProfileDetails({
    required this.name,
    required this.age,
    required this.college,
    required this.goal,
  });

  final String name;
  final int age;
  final String college;
  final String goal;
}

/// Dialog for editing the student's name, age, college, and speaking goal.
Future<EditedProfileDetails?> showEditDetailsDialog(
  BuildContext context,
  SpeakUpUser user,
) {
  final formKey = GlobalKey<FormState>();
  final nameController = TextEditingController(text: user.name);
  final ageController = TextEditingController(text: '${user.age}');
  final collegeController = TextEditingController(text: user.college);
  String selectedGoal = AuthOptions.goals.contains(user.goal)
      ? user.goal
      : AuthOptions.goals.first;

  return showDialog<EditedProfileDetails>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text('Edit details'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      key: const Key('edit_name_field'),
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                      ),
                      validator: AuthValidators.validateFullName,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('edit_age_field'),
                      controller: ageController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Age'),
                      validator: AuthValidators.validateAge,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('edit_college_field'),
                      controller: collegeController,
                      decoration: const InputDecoration(
                        labelText: 'School / College',
                      ),
                      validator: AuthValidators.validateCollege,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: const Key('edit_goal_dropdown'),
                      initialValue: selectedGoal,
                      decoration: const InputDecoration(
                        labelText: 'Learning goal',
                      ),
                      items: AuthOptions.goals
                          .map(
                            (goal) => DropdownMenuItem<String>(
                              value: goal,
                              child: Text(goal),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => selectedGoal = value);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('save_edit_details_button'),
                onPressed: () {
                  if (!(formKey.currentState?.validate() ?? false)) return;
                  Navigator.of(dialogContext).pop(
                    EditedProfileDetails(
                      name: nameController.text.trim(),
                      age: int.parse(ageController.text.trim()),
                      college: collegeController.text.trim(),
                      goal: selectedGoal,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Dialog for setting a new password (min 8 characters).
Future<String?> showChangePasswordDialog(BuildContext context) {
  final formKey = GlobalKey<FormState>();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();

  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Change password'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('new_password_field'),
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
                validator: AuthValidators.validatePassword,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('confirm_password_field'),
                controller: confirmController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
                ),
                validator: (value) {
                  if (value != passwordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('save_password_button'),
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              Navigator.of(dialogContext).pop(passwordController.text);
            },
            child: const Text('Update'),
          ),
        ],
      );
    },
  );
}

/// Bottom sheet / dialog for selecting the student's native language.
Future<String?> showLanguagePickerDialog(
  BuildContext context,
  String currentLanguage,
) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return SimpleDialog(
        title: const Text('Select native language'),
        children: AuthOptions.nativeLanguages
            .map(
              (lang) => SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(lang),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      lang,
                      style: TextStyle(
                        fontWeight: lang == currentLanguage
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: lang == currentLanguage
                            ? AppColors.accentTeal
                            : AppColors.textPrimary,
                      ),
                    ),
                    if (lang == currentLanguage)
                      const Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: AppColors.accentTeal,
                      ),
                  ],
                ),
              ),
            )
            .toList(growable: false),
      );
    },
  );
}

/// Dialog for choosing daily practice goal (15 / 30 / 45 min).
Future<int?> showDailyGoalDialog(BuildContext context, int currentMinutes) {
  return showDialog<int>(
    context: context,
    builder: (dialogContext) {
      return SimpleDialog(
        title: const Text('Daily speaking goal'),
        children: AuthOptions.dailyMinuteChoices
            .map(
              (minutes) => SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(minutes),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$minutes min / day',
                      style: TextStyle(
                        fontWeight: minutes == currentMinutes
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: minutes == currentMinutes
                            ? AppColors.accentTeal
                            : AppColors.textPrimary,
                      ),
                    ),
                    if (minutes == currentMinutes)
                      const Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: AppColors.accentTeal,
                      ),
                  ],
                ),
              ),
            )
            .toList(growable: false),
      );
    },
  );
}

/// Confirmation dialog before permanently deleting the user's Auth & Firestore data.
Future<bool> showDeleteAccountConfirmDialog(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'This permanently deletes your SpeakUp profile, speaking attempts, test results, daily plans, and uploaded profile photo. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_account_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete account'),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}
