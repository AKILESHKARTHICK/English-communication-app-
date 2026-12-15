import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import 'widgets/speakup_brand_header.dart';

/// Branded startup splash shown while Firebase Auth state and the student's
/// Firestore profile (`users/{uid}`) are loading, preventing route flashes.
class AuthSplashScreen extends StatelessWidget {
  const AuthSplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      key: Key('auth_splash_screen'),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SpeakUpBrandHeader(),
                SizedBox(height: 28),
                CircularProgressIndicator(color: AppColors.accentTeal),
                SizedBox(height: 16),
                Text(
                  'Loading your learning profile...',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
