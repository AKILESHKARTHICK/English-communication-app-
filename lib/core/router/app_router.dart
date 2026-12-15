import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/auth_user.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/auth_splash_screen.dart';
import '../../features/auth/presentation/complete_profile_screen.dart';
import '../../features/auth/presentation/login_register_screen.dart';
import '../../features/auth/presentation/verify_email_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/progress/presentation/progress_screen.dart';
import '../../features/pronounce_compare/domain/pronounce_models.dart';
import '../../features/pronounce_compare/presentation/pronounce_game_screen.dart';
import '../../features/pronounce_compare/presentation/pronounce_leaderboard_screen.dart';
import '../../features/speaking/presentation/speaking_screen.dart';
import '../../features/test/presentation/mcq_test_screen.dart';
import '../../features/test/presentation/placement_test_screen.dart';
import '../../features/test/presentation/test_screen.dart';
import '../../shared/widgets/main_navigation_shell.dart';
import '../constants/app_constants.dart';

final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'root');

/// ChangeNotifier bridge triggering GoRouter redirect re-evaluation whenever
/// [authStateProvider] emits a new auth state.
class _AuthRouterRefreshNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Application router provided via Riverpod with auth & onboarding redirects.
///
/// Routing rules:
/// - Logged-out users always land on `/login` (bottom nav hidden).
/// - New users land on `/placement-test` (bottom nav hidden).
/// - Returning users land on `/home` inside the 5-tab bottom navigation shell.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _AuthRouterRefreshNotifier();
  ref.onDispose(refreshNotifier.dispose);

  ref.listen<AsyncValue<AuthSession?>>(
    authStateProvider,
    (_, _) => refreshNotifier.notify(),
  );
  ref.listen<AuthUiState>(
    authControllerProvider,
    (prev, next) {
      if (prev?.hasPendingEmailVerification !=
          next.hasPendingEmailVerification) {
        refreshNotifier.notify();
      }
    },
  );

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.splash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authAsync = ref.read(authStateProvider);
      final authUi = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      // Wait on splash while auth state and Firestore `users/{uid}` load.
      if (authAsync.isLoading && !authAsync.hasValue) {
        return location == AppRoutes.splash ? null : AppRoutes.splash;
      }

      final session = authAsync.valueOrNull;

      if (session == null) {
        if (authUi.hasPendingEmailVerification) {
          return location == AppRoutes.verifyEmail
              ? null
              : AppRoutes.verifyEmail;
        }
        return location == AppRoutes.login ? null : AppRoutes.login;
      }

      if (!session.isEmailVerified) {
        return location == AppRoutes.verifyEmail ? null : AppRoutes.verifyEmail;
      }

      if (!session.hasProfile) {
        return location == AppRoutes.completeProfile
            ? null
            : AppRoutes.completeProfile;
      }

      // Routing after login/register/launch is decided strictly by
      // Firestore `users/{uid}.testCompleted`, never by a local flag.
      if (!session.user.hasCompletedPlacementTest) {
        return location == AppRoutes.placementTest
            ? null
            : AppRoutes.placementTest;
      }

      if (location == AppRoutes.splash ||
          location == AppRoutes.login ||
          location == AppRoutes.verifyEmail ||
          location == AppRoutes.completeProfile ||
          location == AppRoutes.placementTest) {
        return AppRoutes.home;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        name: 'splash',
        builder: (context, state) => const AuthSplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => const LoginRegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        name: 'verify-email',
        builder: (context, state) => const VerifyEmailScreen(),
      ),
      GoRoute(
        path: AppRoutes.completeProfile,
        name: 'complete-profile',
        builder: (context, state) => const CompleteProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.placementTest,
        name: 'placement-test',
        builder: (context, state) => const PlacementTestScreen(),
      ),
      GoRoute(
        path: AppRoutes.quiz,
        name: 'quiz',
        builder: (context, state) {
          final args = state.extra as McqQuizRouteArgs?;
          return McqTestScreen(
            questions: args?.questions ?? const [],
            title: args?.title ?? 'Quick Quiz',
            isPlacementTest: args?.isPlacementTest ?? false,
            testId: args?.testId,
            testType: args?.testType,
            passThresholdPercent: args?.passThresholdPercent,
            onTestCompleted: args?.onTestCompleted,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.pronounceCompare,
        name: 'pronounce-compare',
        builder: (context, state) => const PronounceLeaderboardScreen(),
      ),
      GoRoute(
        path: AppRoutes.pronounceGame,
        name: 'pronounce-game',
        builder: (context, state) => PronounceGameScreen(
          challenge: state.extra as ChallengeMatch?,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainNavigationShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                name: 'home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.speaking,
                name: 'speaking',
                builder: (context, state) => const SpeakingScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.test,
                name: 'test',
                builder: (context, state) => const TestScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.progress,
                name: 'progress',
                builder: (context, state) => const ProgressScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.profile,
                name: 'profile',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
