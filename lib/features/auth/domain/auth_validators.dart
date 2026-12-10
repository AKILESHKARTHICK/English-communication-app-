/// Input validation helpers for SpeakUp Login and Register forms.
abstract final class AuthValidators {
  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );

  static final RegExp _phoneRegex = RegExp(r'^\+?[0-9]{7,15}$');

  /// Returns true if [value] is formatted as a valid email address.
  static bool isValidEmail(String value) => _emailRegex.hasMatch(value.trim());

  /// Returns true if [value] is formatted as a valid phone number.
  static bool isValidPhone(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'[\s\-\(\)]'), '');
    return _phoneRegex.hasMatch(normalized);
  }

  /// Validates an email address or phone number input.
  static String? validateEmailOrPhone(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter your email or phone number';
    }
    if (!isValidEmail(trimmed) && !isValidPhone(trimmed)) {
      return 'Enter a valid email address or phone number';
    }
    return null;
  }

  /// Validates an email address specifically (used for password reset).
  static String? validateEmailOnly(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter your email address';
    }
    if (!isValidEmail(trimmed)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  /// Validates password presence and minimum length of 8 characters.
  static String? validatePassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) {
      return 'Please enter your password';
    }
    if (text.length < 8) {
      return 'Password must be at least 8 characters';
    }
    return null;
  }

  /// Validates student full name.
  static String? validateFullName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter your full name';
    }
    if (trimmed.length < 2) {
      return 'Name must be at least 2 characters';
    }
    return null;
  }

  /// Validates student age (numeric integer between 10 and 100).
  static String? validateAge(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Enter age';
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null) {
      return 'Enter a valid number';
    }
    if (parsed < 10 || parsed > 100) {
      return 'Age must be 10–100';
    }
    return null;
  }

  /// Validates school or college name.
  static String? validateCollege(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter your school or college';
    }
    if (trimmed.length < 2) {
      return 'School or college name is too short';
    }
    return null;
  }

  /// Validates native language selection.
  static String? validateNativeLanguage(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please select your native language';
    }
    return null;
  }

  /// Validates learning goal selection.
  static String? validateGoal(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please select your speaking goal';
    }
    return null;
  }

  /// Validates daily study time selection.
  static String? validateDailyMinutes(int? minutes) {
    if (minutes == null || !const [15, 30, 45].contains(minutes)) {
      return 'Please choose 15, 30, or 45 minutes per day';
    }
    return null;
  }

  /// Evaluates password strength on a 0..4 scale for Register UX.
  static PasswordStrength evaluatePasswordStrength(String password) {
    if (password.isEmpty) {
      return const PasswordStrength(
        score: 0,
        label: 'Enter a password (min 8 chars)',
      );
    }
    var score = 0;
    if (password.length >= 8) score += 1;
    if (password.length >= 12) score += 1;
    final hasMixedCase =
        RegExp(r'[A-Z]').hasMatch(password) && RegExp(r'[a-z]').hasMatch(password);
    final hasDigitOrSymbol = RegExp(r'[0-9!@#\$%^&*(),.?":{}|<>_\-]').hasMatch(password);
    if (hasMixedCase) score += 1;
    if (hasDigitOrSymbol) score += 1;

    if (password.length < 8) {
      return const PasswordStrength(
        score: 1,
        label: 'Too short (min 8 chars)',
      );
    }
    return switch (score) {
      <= 1 => const PasswordStrength(score: 1, label: 'Weak'),
      2 => const PasswordStrength(score: 2, label: 'Fair'),
      3 => const PasswordStrength(score: 3, label: 'Good'),
      _ => const PasswordStrength(score: 4, label: 'Strong'),
    };
  }
}

/// Result of [AuthValidators.evaluatePasswordStrength].
class PasswordStrength {
  const PasswordStrength({
    required this.score,
    required this.label,
  });

  /// Score in `0..4`.
  final int score;
  final String label;
}
