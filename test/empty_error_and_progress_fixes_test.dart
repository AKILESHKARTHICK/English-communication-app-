import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:speakup/core/errors/app_error_classifier.dart';
import 'package:speakup/core/network/connectivity_service.dart';
import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/presentation/auth_controller.dart';
import 'package:speakup/features/home/domain/daily_plan_generator.dart';
import 'package:speakup/features/home/domain/home_dashboard_models.dart';
import 'package:speakup/features/home/domain/home_repository.dart';
import 'package:speakup/features/home/domain/streak_service.dart';
import 'package:speakup/features/home/presentation/home_controller.dart';
import 'package:speakup/features/home/presentation/home_screen.dart';
import 'package:speakup/features/profile/domain/billing_models.dart';
import 'package:speakup/features/progress/data/progress_repository_impl.dart';
import 'package:speakup/features/progress/domain/progress_models.dart';
import 'package:speakup/features/progress/domain/progress_repository.dart';
import 'package:speakup/features/progress/presentation/progress_controller.dart';
import 'package:speakup/features/progress/presentation/progress_screen.dart';
import 'package:speakup/features/speaking/data/ai_chat_repository_impl.dart';
import 'package:speakup/features/speaking/data/speech_services.dart';
import 'package:speakup/features/speaking/domain/speaking_repository.dart';
import 'package:speakup/features/speaking/domain/speaking_topic.dart';
import 'package:speakup/features/speaking/domain/speech_recognition_service.dart';
import 'package:speakup/features/speaking/domain/speech_scoring_service.dart';
import 'package:speakup/features/speaking/presentation/speaking_controller.dart';
import 'package:speakup/features/speaking/presentation/speaking_screen.dart';
import 'package:speakup/features/test/data/mcq_repository_impl.dart';
import 'package:speakup/features/test/domain/mcq_question.dart';
import 'package:speakup/features/test/domain/mcq_repository.dart';
import 'package:speakup/features/test/domain/mcq_scorer.dart';
import 'package:speakup/features/test/domain/mcq_test_result.dart';
import 'package:speakup/features/test/presentation/test_result_screen.dart';
import 'package:speakup/features/test/presentation/test_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeNetworkStatusService implements NetworkStatusService {
  _FakeNetworkStatusService({required this.online});

  bool online;

  @override
  Future<bool> hasInternetConnection() async => online;

  @override
  Stream<bool> watchConnectivity() => Stream<bool>.value(online);
}

class _FakeHomeRepo implements HomeRepository {
  _FakeHomeRepo({this.throwOnFetchLessons});

  Object? throwOnFetchLessons;

  @override
  Future<List<LessonUnit>> fetchLessons(
    String uid, {
    String? userLevel,
    List<SectionScore>? sectionScores,
  }) async {
    if (throwOnFetchLessons != null) {
      throw throwOnFetchLessons!;
    }
    return const <LessonUnit>[];
  }

  @override
  Future<DailyChallenge?> fetchDailyChallenge(
    DateTime date, {
    String uid = '',
  }) async =>
      null;

  @override
  Future<void> markChallengeCompleted(String challengeId, {String uid = ''}) async {}

  @override
  Future<DailyPlan> fetchOrCreateDailyPlan({
    required String uid,
    required DateTime date,
    McqTestResult? latestTest,
    List<LessonUnit>? lessons,
    DailyChallenge? challenge,
    String? userLevel,
    int dailyMinutes = 30,
  }) async {
    return DailyPlanGenerator.generate(
      uid: uid,
      date: date,
      sectionScores: latestTest?.sectionScores,
      lessons: lessons,
      challenge: challenge,
      userLevel: userLevel,
      dailyMinutes: dailyMinutes,
    );
  }

  @override
  Future<void> saveDailyPlan(DailyPlan plan) async {}

  @override
  Future<void> saveLessonProgress({
    required String uid,
    required LessonUnit unit,
  }) async {}

  @override
  Future<LessonQuizCompletionResult> completeLessonQuiz({
    required String uid,
    required LessonUnit unit,
    required int scorePercentage,
    String? nextLessonId,
  }) async {
    return LessonQuizCompletionResult(
      passed: false,
      alreadyCompleted: false,
      scorePercentage: scorePercentage,
    );
  }

  @override
  Future<(List<LeaderboardEntry>, int?)> fetchLeaderboardPreview(String uid) async =>
      (const <LeaderboardEntry>[], null);

  @override
  Future<(int streak, DateTime? lastCompletedDate)> fetchStreakState({
    required String uid,
    required int fallbackStreak,
  }) async =>
      (fallbackStreak, null);

  @override
  Future<StreakEvaluation> applyStreakTransaction({
    required String uid,
    required DateTime todayIst,
    required bool isPlanFullyComplete,
    int fallbackStreak = 0,
  }) async {
    return StreakEvaluation(streak: fallbackStreak, lastCompletedDate: null);
  }

  @override
  Future<void> saveStreakState({
    required String uid,
    required int streak,
    required DateTime? lastCompletedDate,
  }) async {}
}

class _FakeMcqRepo implements McqRepository {
  _FakeMcqRepo({
    this.dailyQuestions = const [],
    this.dailyResult,
  });

  final List<McqQuestion> dailyQuestions;
  final McqTestResult? dailyResult;

  @override
  Future<void> clearPlacementDraft(String uid) async {}

  @override
  Future<McqTestResult?> fetchDailyTestResult(
    String uid,
    DateTime dateIst,
  ) async =>
      dailyResult;

  @override
  Future<DateTime?> fetchLastPlacementDate(String uid) async => null;

  @override
  Future<McqTestResult?> fetchLatestPlacementResult(String uid) async => null;

  @override
  Future<McqTestResult?> fetchLatestTestResult(String uid) async => null;

  @override
  Future<List<McqQuestion>> loadDailyTestQuestions(DateTime dateIst) async =>
      dailyQuestions;

  @override
  Future<PlacementDraft?> loadPlacementDraft(String uid) async => null;

  @override
  Future<List<McqQuestion>> loadPlacementQuestions() async => const [];

  @override
  Future<List<McqQuestion>> loadQuickQuiz({
    required McqSection section,
    int limit = 5,
  }) async =>
      const [];

  @override
  Future<void> savePlacementDraft({
    required String uid,
    required PlacementDraft draft,
  }) async {}

  @override
  Future<void> saveTestResult({
    required String uid,
    required McqTestResult result,
  }) async {}
}

class _EmptySpeakingRepo implements SpeakingRepository {
  _EmptySpeakingRepo({this.errorToThrow});

  Object? errorToThrow;

  @override
  Future<List<SpeakingTopic>> fetchTopics() async {
    if (errorToThrow != null) throw errorToThrow!;
    return const <SpeakingTopic>[];
  }

  @override
  Future<void> saveSpeechAttempt({
    required String uid,
    required SpeechAssessmentResult result,
  }) async {}
}

class _StubRecognizer implements SpeechRecognizerClient {
  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMessage) onError,
  }) async =>
      true;

  @override
  Future<void> startListening({
    required void Function(String transcript, double? confidence, bool isFinal)
        onResult,
    required void Function(double soundLevel) onSoundLevel,
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
    Duration silenceTimeout = const Duration(seconds: 8),
    Duration maxDuration = const Duration(seconds: 90),
  }) async {}

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}
}

class _StubMicPerm implements MicPermissionService {
  @override
  Future<MicPermissionOutcome> checkStatus() async =>
      MicPermissionOutcome.granted;

  @override
  Future<bool> openSettings() async => true;

  @override
  Future<MicPermissionOutcome> requestPermission() async =>
      MicPermissionOutcome.granted;
}

class _StubTts implements PronunciationTtsClient {
  @override
  Future<void> speak(
    String text, {
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _StubScorer implements SpeechScoringService {
  @override
  Future<SpeechAssessmentResult> scoreSpeech(SpeechScoringRequest request) async {
    return SpeechAssessmentResult(
      attemptId: 'a1',
      topicId: request.topicId,
      topicPrompt: request.topicPrompt,
      overallScore: 80,
      pronunciationScore: 80,
      fluencyScore: 80,
      grammarScore: 80,
      vocabularyScore: 80,
      confidenceScore: 90,
      wordsPerMinute: 110,
      pauseCount: request.pauseCount,
      fillerWordCount: 0,
      durationSeconds: request.durationSeconds,
      transcript: request.transcript,
      tokens: const [],
      flaggedWords: const [],
      createdAt: DateTime(2026, 12, 11),
      expectedText: request.expectedText,
      accuracyPercentage: 100,
    );
  }
}

class _StaticProgressRepo implements ProgressRepository {
  _StaticProgressRepo({this.errorToThrow});

  final Object? errorToThrow;

  @override
  Future<ProgressReportData> fetchProgressReport({
    required String uid,
    required String studentName,
    required String level,
    required int fallbackStreak,
  }) async {
    if (errorToThrow != null) throw errorToThrow!;
    throw StateError('No report');
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AppErrorClassifier', () {
    test('separates offline, permission/index, empty collection, and unexpected errors',
        () {
      // (a) Offline ONLY when both !isOnline and transport error.
      final offline = AppErrorClassifier.classify(
        TimeoutException('timed out'),
        isOnline: false,
      );
      expect(offline.kind, AppErrorKind.offline);
      expect(
        offline.userMessage,
        'No internet connection. Connect to the internet and tap Retry.',
      );

      // Transport error while online MUST NOT show offline message.
      final onlineTimeout = AppErrorClassifier.classify(
        const SocketException('Connection refused'),
        isOnline: true,
      );
      expect(onlineTimeout.kind, AppErrorKind.unexpected);
      expect(onlineTimeout.userMessage, 'Something went wrong. Please try again.');

      // (b) Permission denied or missing Firestore index -> generic Retry message.
      final permDenied = AppErrorClassifier.classify(
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        ),
        isOnline: false,
      );
      expect(permDenied.kind, AppErrorKind.permissionDeniedOrMissingIndex);
      expect(permDenied.userMessage, 'Something went wrong. Please try again.');

      final missingIndex = AppErrorClassifier.classify(
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
          message: 'The query requires an index.',
        ),
        isOnline: true,
      );
      expect(missingIndex.kind, AppErrorKind.permissionDeniedOrMissingIndex);
      expect(missingIndex.userMessage, 'Something went wrong. Please try again.');

      // (c) Empty Supabase table sentinel.
      final emptyTable = AppErrorClassifier.classify(
        const PostgrestException(message: 'Not found', code: 'PGRST205'),
        isOnline: true,
      );
      expect(emptyTable.kind, AppErrorKind.emptyCollection);

      // (d) Unexpected error.
      final unexpected = AppErrorClassifier.classify(
        StateError('boom'),
        isOnline: true,
      );
      expect(unexpected.kind, AppErrorKind.unexpected);
      expect(unexpected.userMessage, 'Something went wrong. Please try again.');
    });
  });

  group('AI Assistant Firebase error mapping', () {
    test('maps every Cloud Functions error code accurately without false offline message',
        () {
      expect(
        FirebaseAiChatRepository.mapFirebaseFunctionsError(
          code: 'unavailable',
          isOnline: true,
        ).message,
        'The assistant is busy, try again',
      );
      expect(
        FirebaseAiChatRepository.mapFirebaseFunctionsError(
          code: 'deadline-exceeded',
          isOnline: true,
        ).message,
        'The assistant is busy, try again',
      );
      expect(
        FirebaseAiChatRepository.mapFirebaseFunctionsError(
          code: 'unavailable',
          isOnline: false,
        ).message,
        'No internet connection. Connect to the internet and tap Retry.',
      );
      expect(
        FirebaseAiChatRepository.mapFirebaseFunctionsError(
          code: 'unauthenticated',
          isOnline: true,
        ).message,
        contains('sign in'),
      );
      final limitErr = FirebaseAiChatRepository.mapFirebaseFunctionsError(
        code: 'resource-exhausted',
        message: 'Daily limit reached',
        isOnline: true,
      );
      expect(limitErr.isLimitReached, isTrue);
      for (final code in ['not-found', 'internal', 'failed-precondition']) {
        expect(
          FirebaseAiChatRepository.mapFirebaseFunctionsError(
            code: code,
            isOnline: true,
          ).message,
          'Assistant is not available right now',
        );
      }
    });
  });

  group('HomeScreen empty & error states', () {
    final testUser = SpeakUpUser(
      uid: 'u1',
      name: 'Akil',
      emailOrPhone: 'akil@example.com',
      age: 20,
      college: 'Tech',
      nativeLanguage: 'Tamil',
      goal: 'Fluency',
      dailyMinutes: 30,
      level: 'Advanced',
      hasCompletedPlacementTest: true,
      streak: 3,
      isPremium: false,
      createdAt: DateTime(2026, 12, 11),
    );

    testWidgets('empty lessons shows greeting, level, streak & friendly message without Retry',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream<AuthSession?>.value(
                AuthSession(user: testUser, isNewUser: false),
              ),
            ),
            homeRepositoryProvider.overrideWithValue(_FakeHomeRepo()),
            mcqRepositoryProvider.overrideWithValue(_FakeMcqRepo()),
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
            currentDateProvider.overrideWithValue(() => DateTime(2026, 12, 11, 10)),
            serverIstNowProvider
                .overrideWithValue(() async => DateTime(2026, 12, 11, 10)),
          ],
          child: const MaterialApp(home: Scaffold(body: HomeScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Akil'), findsOneWidget);
      expect(find.text('Advanced'), findsOneWidget);
      expect(find.text('3 day streak'), findsOneWidget);
      expect(
        find.text('Your lessons are being prepared. Check back soon.'),
        findsNWidgets(2),
      );
      expect(find.text('Retry'), findsNothing);
      expect(find.textContaining('/tools'), findsNothing);
    });

    testWidgets('permission error while online shows greeting and generic Retry message',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream<AuthSession?>.value(
                AuthSession(user: testUser, isNewUser: false),
              ),
            ),
            homeRepositoryProvider.overrideWithValue(
              _FakeHomeRepo(
                throwOnFetchLessons: FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'permission-denied',
                  message: 'Missing permissions',
                ),
              ),
            ),
            mcqRepositoryProvider.overrideWithValue(_FakeMcqRepo()),
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
            currentDateProvider.overrideWithValue(() => DateTime(2026, 12, 11, 10)),
            serverIstNowProvider
                .overrideWithValue(() async => DateTime(2026, 12, 11, 10)),
          ],
          child: const MaterialApp(home: Scaffold(body: HomeScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Akil'), findsOneWidget);
      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('Unable to load'), findsNothing);
    });
  });

  group('SpeakingScreen empty topics & custom sentence', () {
    testWidgets('empty topics hides error banner, disables mic until custom sentence added',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            speakingRepositoryProvider.overrideWithValue(_EmptySpeakingRepo()),
            speechRecognizerClientProvider
                .overrideWithValue(_StubRecognizer()),
            micPermissionServiceProvider.overrideWithValue(_StubMicPerm()),
            pronunciationTtsClientProvider.overrideWithValue(_StubTts()),
            speechScoringServiceProvider.overrideWithValue(_StubScorer()),
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: SpeakingScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Speaking topics are being updated. Please check back soon.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('speaking_error_banner')), findsNothing);
      expect(find.textContaining('/tools'), findsNothing);

      final micInkWellBefore = tester.widget<InkWell>(
        find.byKey(const Key('speaking_mic_button')),
      );
      expect(micInkWellBefore.onTap, isNull);
      expect(
        find.byKey(const Key('set_expected_sentence_button')),
        findsOneWidget,
      );

      // User enters a custom sentence via "Practice exact sentence".
      await tester.tap(find.byKey(const Key('set_expected_sentence_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('expected_sentence_text_field')),
        'I am practicing my pronunciation.',
      );
      await tester.tap(find.byKey(const Key('save_expected_sentence_button')));
      await tester.pumpAndSettle();

      final micInkWellAfter = tester.widget<InkWell>(
        find.byKey(const Key('speaking_mic_button')),
      );
      expect(micInkWellAfter.onTap, isNotNull);
    });

    testWidgets('online topics error shows generic retry copy instead of check connection',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            speakingRepositoryProvider.overrideWithValue(
              _EmptySpeakingRepo(
                errorToThrow: FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'permission-denied',
                  message: 'Missing speakingTopics rule',
                ),
              ),
            ),
            speechRecognizerClientProvider
                .overrideWithValue(_StubRecognizer()),
            micPermissionServiceProvider.overrideWithValue(_StubMicPerm()),
            pronunciationTtsClientProvider.overrideWithValue(_StubTts()),
            speechScoringServiceProvider.overrideWithValue(_StubScorer()),
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: SpeakingScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.textContaining('Check connection'), findsNothing);
    });
  });

  group('ProgressRepositoryImpl real data rules', () {
    test('placement test does not count as a lesson, shows all 5 sections, Placement test label, lowest focus, and real completed plan calendar',
        () {
      final report = ProgressRepositoryImpl.aggregateForTest(
        studentName: 'Akil',
        level: 'Advanced',
        fallbackStreak: 5,
        progressMap: const {'streak': 5},
        testMaps: [
          {
            'testType': 'placement',
            'score': 36,
            'totalMarks': 50,
            'createdAt': '2026-12-11T08:00:00.000Z',
            'sectionScores': {
              'pronunciation': {'earned': 9, 'total': 15},
              'speaking': {'earned': 4, 'total': 10}, // 40% - LOWEST!
              'grammar': {'earned': 7, 'total': 10},
              'vocabulary': {'earned': 4, 'total': 5},
              'listening': {'earned': 8, 'total': 10}, // 80% - HIGHEST!
            },
          },
        ],
        attemptMaps: const [],
        completedLessonsCount: 0,
        completedPlanDateKeys: const {'2026-12-10'},
        todayIst: DateTime(2026, 12, 11),
      );

      expect(report.lessonsCompleted, 0);
      expect(report.weeklyTrend, hasLength(1));
      expect(report.weeklyTrend.first.label, contains('Placement test'));
      expect(report.weeklyTrend.first.label, contains('Dec 11'));
      expect(report.weeklyTrend.first.label, isNot(contains('T1')));

      expect(report.skillAreas, hasLength(5));
      expect(
        report.skillAreas.map((s) => s.label).toList(),
        ['Pronunciation', 'Speaking', 'Grammar', 'Vocabulary', 'Listening'],
      );
      expect(report.nextWeekFocus.toLowerCase(), contains('speaking'));
      expect(report.nextWeekFocus.toLowerCase(), isNot(startsWith('practice listening')));

      // Only 2026-12-10 should be highlighted in the 14-day calendar, not 5 days!
      expect(report.calendarDays.where((d) => d.isActive), hasLength(1));
    });

    test('empty report uses required weekly focus copy', () {
      final empty = ProgressRepositoryImpl.aggregateForTest(
        studentName: 'New User',
        level: 'Unplaced',
        fallbackStreak: 0,
        progressMap: const {},
        testMaps: const [],
        attemptMaps: const [],
        completedLessonsCount: 0,
        completedPlanDateKeys: const {},
        todayIst: DateTime(2026, 12, 11),
      );

      expect(empty.lessonsCompleted, 0);
      expect(empty.skillAreas, isEmpty);
      expect(empty.calendarDays.where((d) => d.isActive), isEmpty);
      expect(
        empty.nextWeekFocus,
        'Complete more practice to get your weekly focus.',
      );
    });

    testWidgets('ProgressScreen renders error state without connection lie',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
            progressRepositoryProvider.overrideWithValue(
              _StaticProgressRepo(
                errorToThrow: FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'permission-denied',
                  message: 'Missing permissions on progress',
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: ProgressScreen())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
    });
  });

  group('PremiumPlan & daily content mapping', () {
    test('parses monthly, quarterly, and yearly Supabase premium_plans rows', () {
      final monthly = PremiumPlan.fromMap(const {
        'id': 'monthly',
        'product_id': 'speakup_plus_1m',
        'duration_label': '1 month',
        'price_label': 'Rs 49',
        'price_inr': 49,
        'badge_label': null,
      });
      final quarterly = PremiumPlan.fromMap(const {
        'id': 'quarterly',
        'product_id': 'speakup_plus_3m',
        'duration_label': '3 months',
        'price_label': 'Rs 99',
        'price_inr': 99,
        'badge_label': 'Popular',
      });
      final yearly = PremiumPlan.fromMap(const {
        'id': 'yearly',
        'product_id': 'speakup_plus_12m',
        'duration_label': '12 months',
        'price_label': 'Rs 150',
        'price_inr': 150,
        'badge_label': 'Best value',
      });

      expect(monthly.priceInr, 49);
      expect(quarterly.badgeLabel, 'Popular');
      expect(yearly.productId, 'speakup_plus_12m');
      expect(yearly.priceLabel, 'Rs 150');
    });
  });

  group('Daily 50-question test & Answer Analysis', () {
    final completedUser = SpeakUpUser(
      uid: 'u1',
      name: 'Akil',
      emailOrPhone: 'akil@example.com',
      age: 20,
      college: 'Tech',
      nativeLanguage: 'Tamil',
      goal: 'Fluency',
      dailyMinutes: 30,
      level: 'Advanced',
      hasCompletedPlacementTest: true,
      streak: 3,
      isPremium: false,
      createdAt: DateTime(2026, 12, 11),
    );

    testWidgets('TestScreen shows Start Daily 50-Question Test button when 50 daily questions are available',
        (tester) async {
      final daily50 = List<McqQuestion>.generate(50, (i) {
        final section = i < 15
            ? McqSection.pronunciation
            : i < 25
                ? McqSection.speaking
                : i < 35
                    ? McqSection.grammar
                    : i < 40
                        ? McqSection.vocabulary
                        : McqSection.listening;
        return McqQuestion(
          id: 'dq_$i',
          section: section,
          question: 'Daily question ${i + 1}',
          options: const ['Option A', 'Option B', 'Option C', 'Option D'],
          correctIndex: 1,
          explanation: 'Explanation for ${i + 1}.',
          marks: 1,
          audioText: section == McqSection.listening ? 'Sample audio ${i + 1}' : null,
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream<AuthSession?>.value(
                AuthSession(user: completedUser, isNewUser: false),
              ),
            ),
            mcqRepositoryProvider.overrideWithValue(
              _FakeMcqRepo(dailyQuestions: daily50),
            ),
            homeRepositoryProvider.overrideWithValue(_FakeHomeRepo()),
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: TestScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('daily_test_card')), findsOneWidget);
      expect(find.byKey(const Key('start_daily_test_button')), findsOneWidget);
      expect(find.text('Start Daily 50-Question Test'), findsOneWidget);
    });

    testWidgets('TestScreen shows Analyze Answers when today daily test is already completed',
        (tester) async {
      final completedDaily = McqScorer.evaluate(
        questions: const [
          McqQuestion(
            id: 'q1',
            section: McqSection.grammar,
            question: 'Sample Q1',
            options: ['A', 'B', 'C', 'D'],
            correctIndex: 1,
            explanation: 'Exp Q1',
            marks: 1,
          ),
        ],
        selectedAnswers: const {0: 1},
        title: 'Daily Test',
        isPlacementTest: false,
        testType: 'daily_test',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream<AuthSession?>.value(
                AuthSession(user: completedUser, isNewUser: false),
              ),
            ),
            mcqRepositoryProvider.overrideWithValue(
              _FakeMcqRepo(dailyResult: completedDaily),
            ),
            homeRepositoryProvider.overrideWithValue(_FakeHomeRepo()),
            networkStatusServiceProvider.overrideWithValue(
              _FakeNetworkStatusService(online: true),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: TestScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('daily_test_score_text')), findsOneWidget);
      expect(find.byKey(const Key('analyze_daily_answers_button')), findsOneWidget);
    });

    testWidgets('TestResultScreen Answer Analysis filters Wrong vs Correct questions and displays explanations',
        (tester) async {
      final questions = [
        const McqQuestion(
          id: 'q1',
          section: McqSection.grammar,
          question: 'She ___ to work daily.',
          options: ['go', 'goes', 'going', 'gone'],
          correctIndex: 1,
          explanation: 'Singular subject takes goes.',
          marks: 1,
        ),
        const McqQuestion(
          id: 'q2',
          section: McqSection.listening,
          question: 'What gate is boarding?',
          options: ['Gate 12', 'Gate 18', 'Gate 24', 'Gate 30'],
          correctIndex: 2,
          explanation: 'Updated to Gate 24.',
          marks: 1,
          audioText: 'Please proceed to Gate 24.',
        ),
      ];
      final result = McqScorer.evaluate(
        questions: questions,
        selectedAnswers: const {0: 1, 1: 0},
        title: 'Daily Test (2026-12-11)',
        isPlacementTest: false,
        testType: 'daily_test',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TestResultScreen(
            result: result,
            onPrimaryAction: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('answer_analysis_summary')), findsOneWidget);
      expect(find.text('Correct 1'), findsOneWidget);
      expect(find.text('Wrong 1'), findsOneWidget);
      expect(find.text('She ___ to work daily.'), findsOneWidget);
      expect(find.text('What gate is boarding?'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('filter_answers_wrong')));
      await tester.tap(find.byKey(const Key('filter_answers_wrong')));
      await tester.pumpAndSettle();

      expect(find.text('What gate is boarding?'), findsOneWidget);
      expect(find.text('She ___ to work daily.'), findsNothing);
      expect(find.text('Updated to Gate 24.'), findsOneWidget);
    });
  });

  group('SpeakingTopic placement & English region matching', () {
    test('filters topics by student placed level and selected locale en-IN / en-US / en-GB',
        () {
      const bank = [
        SpeakingTopic(
          id: 'b_in',
          title: 'Beginner IN prompt',
          level: 'Beginner',
          estimatedMinutes: 2,
          locale: 'en-IN',
        ),
        SpeakingTopic(
          id: 'a_in',
          title: 'Advanced IN prompt',
          level: 'Advanced',
          estimatedMinutes: 3,
          locale: 'en-IN',
        ),
        SpeakingTopic(
          id: 'a_us',
          title: 'Advanced US prompt',
          level: 'Advanced',
          estimatedMinutes: 3,
          locale: 'en-US',
        ),
        SpeakingTopic(
          id: 'a_gb',
          title: 'Advanced UK prompt',
          level: 'Advanced',
          estimatedMinutes: 3,
          locale: 'en-GB',
        ),
      ];

      final advIn = SpeakingTopic.filterForPlacementAndLocale(
        bank,
        userLevel: 'Advanced',
        localeCode: 'en-IN',
      );
      expect(advIn.map((t) => t.id).toList(), ['a_in']);

      final advUs = SpeakingTopic.filterForPlacementAndLocale(
        bank,
        userLevel: 'Advanced',
        localeCode: 'en-US',
      );
      expect(advUs.map((t) => t.id).toList(), ['a_us']);

      final advGb = SpeakingTopic.filterForPlacementAndLocale(
        bank,
        userLevel: 'Advanced',
        localeCode: 'en-GB',
      );
      expect(advGb.map((t) => t.id).toList(), ['a_gb']);

      final begIn = SpeakingTopic.filterForPlacementAndLocale(
        bank,
        userLevel: 'Beginner',
        localeCode: 'en-IN',
      );
      expect(begIn.map((t) => t.id).toList(), ['b_in']);
    });
  });
}
