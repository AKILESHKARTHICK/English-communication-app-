import 'package:flutter/material.dart';

/// Centralized color palette for SpeakUp.
///
/// All values are derived from the SpeakUp design system so every feature
/// shares consistent branding and contrast across screens.
abstract final class AppColors {
  /// Primary brand navy (`#1F3A5F`).
  static const Color primary = Color(0xFF1F3A5F);

  /// Soft blue tint container (`#EBF1FF`) for secondary icon badges.
  static const Color primaryContainer = Color(0xFFEBF1FF);

  /// Dark navy text (`#143155`) on [primaryContainer].
  static const Color onPrimaryContainer = Color(0xFF143155);

  /// Accent teal (`#2A9D8F`) used for positive progress and secondary actions.
  static const Color accentTeal = Color(0xFF2A9D8F);

  /// High-contrast dark text on solid accent teal fills (`#00201C`).
  static const Color onAccentTeal = Color(0xFF00201C);

  /// Accessible small teal text on light backgrounds (`#006A60`).
  static const Color tealText = Color(0xFF006A60);

  /// Soft teal tint container (`#E6F6F4`) for selected chips.
  static const Color tealContainer = Color(0xFFE6F6F4);

  /// Text color on [tealContainer] (`#003731`).
  static const Color onTealContainer = Color(0xFF003731);

  /// Highlight orange (`#F4A261`) used for streaks, badges, and key callouts.
  static const Color highlightOrange = Color(0xFFF4A261);

  /// Soft peach container (`#FFEDE3`) for timer pills and streak chips.
  static const Color orangeContainer = Color(0xFFFFEDE3);

  /// Deep espresso text (`#6F3800`) on [orangeContainer].
  static const Color onOrangeContainer = Color(0xFF6F3800);

  /// App scaffold background (`#F7F9FB`).
  static const Color background = Color(0xFFF7F9FB);

  /// Elevated surface / card background.
  static const Color surface = Colors.white;

  /// Subtle tinted surface for segmented tabs, chips, and icon badges (`#EFF1F3`).
  static const Color surfaceVariant = Color(0xFFEFF1F3);

  /// Primary body and headline text color (`#191C1E`).
  static const Color textPrimary = Color(0xFF191C1E);

  /// Muted secondary text color (`#5C5F61`).
  static const Color textSecondary = Color(0xFF5C5F61);

  /// Soft hairline border and divider color (`#E0E3E5`).
  static const Color border = Color(0xFFE0E3E5);

  /// Semantic status colors.
  static const Color success = Color(0xFF2E9E6B);
  static const Color successContainer = Color(0xFFE6F7EE);
  static const Color onSuccessContainer = Color(0xFF003821);
  static const Color warning = Color(0xFFF4A261);
  static const Color error = Color(0xFFD64545);
  static const Color errorContainer = Color(0xFFFFEDEB);
  static const Color onErrorContainer = Color(0xFF68000C);
}
