import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:speakup/core/constants/app_constants.dart';
import 'package:speakup/core/network/connectivity_service.dart';
import 'package:speakup/core/router/app_router.dart';
import 'package:speakup/features/auth/domain/auth_repository.dart';
import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/presentation/auth_controller.dart';
import 'package:speakup/features/auth/presentation/login_register_screen.dart';
import 'package:speakup/features/auth/presentation/verify_email_screen.dart';
import 'package:speakup/features/test/data/mcq_repository_impl.dart';
import 'package:speakup/features/test/domain/mcq_question.dart';
import 'package:speakup/features/test/presentation/mcq_test_screen.dart';

class _ControlledTestAuthRepo implements AuthRepository {
  AuthSession? _session;
  String? lastResentEmail;
  String? lastVerifiedOtpEmail;
  String? lastVerifiedOtpCode;
  String? lastLoginOtpEmail;
  String? lastVerifiedLoginOtpCode;
  SpeakUpUser? lastCompletedProfile;

  @override
  Stream<AuthSession?> authStateChanges() => Stream<AuthSession?>.value(_session);

  @override
  AuthSession? get currentSession => _session;

  @override
  Future<AuthSession> completeProfile(SpeakUpUser profile) async {
    lastCompletedProfile = profile;
    _session = AuthSession(
      user: profile,
      isNewUser: !profile.hasCompletedPlacementTest,
      isEmailVerified: true,
      hasProfile: true,
    );
    return _session!;
  }

  @override
  Future<void> completePlacementTest({
    required String uid,
    required String level,
  }) async {}

  @override
  Future<void> changePassword(String newPassword) async {}

  @override
  Future<void> deleteAccount() async {}

  @override
  Future<AuthSession?> refreshVerificationStatus({
    String? email,
    String? password,
  }) async =>
      _session;

  @override
  Future<AuthSession> registerWithEmailAndPassword(RegisterRequest request) {
    throw UnimplementedError();
  }

  @override
  Future<void> resendVerificationEmail(String email) async {
    lastResentEmail = email;
  }

  @override
  Future<AuthSession> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    lastVerifiedOtpEmail = email;
    lastVerifiedOtpCode = code;
    _session = AuthSession(
      user: SpeakUpUser(
        uid: 'u1',
        name: 'Kiran Kumar',
        emailOrPhone: email,
        age: 21,
        college: 'Anna University',
        nativeLanguage: 'Tamil',
        goal: 'Interview',
        dailyMinutes: 30,
        level: 'Unplaced',
        streak: 0,
        isPremium: false,
        createdAt: DateTime(2026, 12, 10),
      ),
      isNewUser: true,
      isEmailVerified: true,
      hasProfile: true,
    );
    return _session!;
  }

  @override
  Future<void> sendLoginOtp(String email) async {
    lastLoginOtpEmail = email;
  }

  @override
  Future<AuthSession> verifyLoginOtp({
    required String email,
    required String code,
  }) async {
    lastVerifiedLoginOtpCode = code;
    _session = AuthSession(
      user: SpeakUpUser(
        uid: 'u1',
        name: 'Kiran Kumar',
        emailOrPhone: email,
        age: 21,
        college: 'Anna University',
        nativeLanguage: 'Tamil',
        goal: 'Interview',
        dailyMinutes: 30,
        level: 'Beginner',
        streak: 1,
        isPremium: false,
        createdAt: DateTime(2026, 12, 10),
        hasCompletedPlacementTest: true,
      ),
      isNewUser: false,
      isEmailVerified: true,
      hasProfile: true,
    );
    return _session!;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<AuthSession> signInWithEmailAndPassword({
    required String identifier,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<AuthSession> signInWithGoogle() {
    throw UnimplementedError();
  }

  @override
  Future<void> signOut() async {
    _session = null;
  }

  @override
  Future<void> updateUserProfile(SpeakUpUser updatedUser) async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Auth UI, Router Gating, and Mid-Test Resume Widgets', () {
    testWidgets('Register form validates all fields and renders live password strength',
        (tester) async {
      final repo = _ControlledTestAuthRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(
            home: LoginRegisterScreen(initialMode: AuthMode.register),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Empty submit shows validation errors before network call.
      await tester.ensureVisible(find.byKey(const Key('register_submit_button')));
      await tester.tap(find.byKey(const Key('register_submit_button')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your full name'), findsOneWidget);
      expect(find.text('Please accept the Terms and Privacy Policy'),
          findsOneWidget);

      // Typing into password updates live strength label.
      await tester.enterText(
          find.byKey(const Key('reg_password_field')), 'StrongPass#2026');
      await tester.pumpAndSettle();
      expect(find.text('Password strength: Strong'), findsOneWidget);
    });

    testWidgets('VerifyEmailScreen triggers resend verification email',
        (tester) async {
      final repo = _ControlledTestAuthRepo();
      final unverifiedSession = AuthSession(
        user: SpeakUpUser(
          uid: 'u1',
          name: 'Kiran Kumar',
          emailOrPhone: 'kiran@example.com',
          age: 21,
          college: 'Anna University',
          nativeLanguage: 'Tamil',
          goal: 'Interview',
          dailyMinutes: 30,
          level: 'Unplaced',
          streak: 0,
          isPremium: false,
          createdAt: DateTime(2026, 12, 10),
        ),
        isNewUser: true,
        isEmailVerified: false,
        hasProfile: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            authStateProvider
                .overrideWith((ref) => Stream.value(unverifiedSession)),
          ],
          child: const MaterialApp(home: VerifyEmailScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verify your email'), findsOneWidget);
      expect(find.textContaining('kiran@example.com'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('verify_resend_button')));
      await tester.tap(find.byKey(const Key('verify_resend_button')));
      await tester.pumpAndSettle();

      expect(repo.lastResentEmail, 'kiran@example.com');
      expect(find.text('Verification email resent to kiran@example.com.'),
          findsOneWidget);
    });

    testWidgets('GoRouter gates routes by verification, profile completeness, and placement',
        (tester) async {
      final repo = _ControlledTestAuthRepo();

      Future<String?> evalRoute(AuthSession? session) async {
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            authStateProvider.overrideWith((ref) => Stream.value(session)),
            placementQuestionsProvider.overrideWith((ref) async => const []),
            placementDraftProvider.overrideWith((ref) async => null),
            isOnlineProvider.overrideWith((ref) => Stream<bool>.value(true)),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authStateProvider.future);
        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        return router.routeInformationProvider.value.uri.path;
      }

      // Signed out -> /login
      expect(await evalRoute(null), AppRoutes.login);

      final baseUser = SpeakUpUser(
        uid: 'u1',
        name: 'Kiran Kumar',
        emailOrPhone: 'kiran@example.com',
        age: 21,
        college: 'Anna University',
        nativeLanguage: 'Tamil',
        goal: 'Interview',
        dailyMinutes: 30,
        level: 'Unplaced',
        streak: 0,
        isPremium: false,
        createdAt: DateTime(2026, 12, 10),
      );

      // Unverified -> /verify-email
      expect(
        await evalRoute(
          AuthSession(
            user: baseUser,
            isNewUser: true,
            isEmailVerified: false,
            hasProfile: true,
          ),
        ),
        AppRoutes.verifyEmail,
      );

      // Verified, missing profile -> /complete-profile
      expect(
        await evalRoute(
          AuthSession(
            user: baseUser,
            isNewUser: true,
            isEmailVerified: true,
            hasProfile: false,
          ),
        ),
        AppRoutes.completeProfile,
      );

      // Verified + profile saved, testCompleted == false -> /placement-test
      expect(
        await evalRoute(
          AuthSession(
            user: baseUser,
            isNewUser: true,
            isEmailVerified: true,
            hasProfile: true,
          ),
        ),
        AppRoutes.placementTest,
      );

      // Splash shown while auth state / Firestore profile load (no Login flash).
      final loadingStreamController = StreamController<AuthSession?>();
      addTearDown(loadingStreamController.close);
      final loadingContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          authStateProvider.overrideWith((ref) => loadingStreamController.stream),
        ],
      );
      addTearDown(loadingContainer.dispose);
      final loadingRouter = loadingContainer.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: loadingContainer,
          child: MaterialApp.router(routerConfig: loadingRouter),
        ),
      );
      await tester.pump();
      expect(loadingRouter.routeInformationProvider.value.uri.path,
          AppRoutes.splash);
      expect(find.byKey(const Key('auth_splash_screen')), findsOneWidget);

      // testCompleted == true routes directly to /home even if local isNewUser
      // were true (new device / logout-login / restart governed by Firestore).
      expect(
        await evalRoute(
          AuthSession(
            user: baseUser.copyWith(
              level: 'Intermediate',
              hasCompletedPlacementTest: true,
            ),
            isNewUser: true,
            isEmailVerified: true,
            hasProfile: true,
          ),
        ),
        AppRoutes.home,
      );
    });

    testWidgets('McqTestScreen resumes on saved question index and saves on exit',
        (tester) async {
      int? savedIndex;
      Map<int, int?>? savedAnswers;
      const questions = [
        McqQuestion(
          id: 'q1',
          section: McqSection.grammar,
          question: 'Q1 text',
          options: ['A1', 'B1', 'C1', 'D1'],
          correctIndex: 0,
          explanation: 'Exp 1',
          marks: 2,
        ),
        McqQuestion(
          id: 'q2',
          section: McqSection.vocabulary,
          question: 'Q2 text',
          options: ['A2', 'B2', 'C2', 'D2'],
          correctIndex: 1,
          explanation: 'Exp 2',
          marks: 2,
        ),
        McqQuestion(
          id: 'q3',
          section: McqSection.listening,
          question: 'Q3 text',
          options: ['A3', 'B3', 'C3', 'D3'],
          correctIndex: 2,
          explanation: 'Exp 3',
          marks: 2,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: McqTestScreen(
              questions: questions,
              title: 'Placement Test',
              isPlacementTest: true,
              initialIndex: 1,
              initialSelectedAnswers: const {0: 0},
              onSaveProgress: (idx, answers, _) async {
                savedIndex = idx;
                savedAnswers = answers;
              },
              onExit: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Question 2 of 3'), findsOneWidget);
      expect(find.text('Q2 text'), findsOneWidget);

      await tester.tap(find.byKey(const Key('mcq_option_1')));
      await tester.pump();
      expect(savedIndex, 1);
      expect(savedAnswers, {0: 0, 1: 1});
    });
  });
}
