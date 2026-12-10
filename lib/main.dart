import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/ads/ad_mob_service.dart';
import 'core/constants/app_constants.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/notifications/notification_permission_dialog.dart';
import 'core/notifications/notification_service_impl.dart';
import 'core/router/app_router.dart';
import 'core/supabase/supabase_bootstrap.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Supabase when SUPABASE_URL & SUPABASE_PUBLISHABLE_KEY are provided.
  await SupabaseBootstrap.initialize();

  // Safely initialize Firebase when platform configs are present; otherwise
  // continue running with Supabase.
  await FirebaseBootstrap.initialize();

  // Initialize AdMob with child-safe, non-personalized settings.
  await AdMobService.initialize();

  // Initialize FCM + local reminders without triggering the OS prompt yet.
  final notificationService = SpeakUpNotificationService();
  final container = ProviderContainer(
    overrides: [
      notificationServiceProvider.overrideWithValue(notificationService),
    ],
  );
  await notificationService.initialize(
    onNotificationTap: (route) {
      container.read(appRouterProvider).go(route);
    },
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const SpeakUpApp(),
    ),
  );
}

/// Root widget configuring Material 3 theming and GoRouter navigation.
class SpeakUpApp extends ConsumerWidget {
  const SpeakUpApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
    );
  }
}
