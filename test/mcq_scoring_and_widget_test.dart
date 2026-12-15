import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/presentation/auth_controller.dart';
import 'package:speakup/features/home/domain/home_dashboard_models.dart';
import 'package:speakup/features/home/presentation/home_controller.dart';
import 'package:speakup/features/speaking/data/speech_services.dart';
import 'package:speakup/features/speaking/domain/speech_recognition_service.dart';
import 'package:speakup/features/speaking/presentation/speaking_controller.dart';
import 'package:speakup/features/test/data/mcq_repository_impl.dart';
import 'package:speakup/features/test/data/placement_question_cache.dart';
import 'package:speakup/features/test/domain/mcq_question.dart';
import 'package:speakup/features/test/domain/mcq_repository.dart';
import 'package:speakup/features/test/domain/mcq_scorer.dart';
import 'package:speakup/features/test/domain/mcq_test_result.dart';
import 'package:speakup/features/test/presentation/mcq_test_screen.dart';
import 'package:speakup/features/test/presentation/placement_test_screen.dart';
import 'package:speakup/features/test/presentation/test_screen.dart';

class _TrackingMcqRepository implements McqRepository {
  int saveTestCalls = 0;
  McqTestResult? lastSavedResult;

  @override
  Future<void> clearPlacementDraft(String uid) async {}

  @override
  Future<DateTime?> fetchLastPlacementDate(String uid) async => null;

  @override
  Future<McqTestResult?> fetchLatestPlacementResult(String uid) async =>
      lastSavedResult;

  @override
  Future<McqTestResult?> fetchLatestTestResult(String uid) async =>
      lastSavedResult;

  @override
  Future<PlacementDraft?> loadPlacementDraft(String uid) async => null;

  @override
  Future<McqTestResult?> fetchDailyTestResult(
    String uid,
    DateTime dateIst,
  ) async =>
      null;

  @override
  Future<List<McqQuestion>> loadDailyTestQuestions(DateTime dateIst) async =>
      const [];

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
  }) async {
    saveTestCalls += 1;
    lastSavedResult = result;
  }
}

class _FakeListeningTtsClient implements PronunciationTtsClient {
  final List<String> spokenTexts = <String>[];

  @override
  Future<void> dispose() async {}

  @override
  Future<void> speak(
    String text, {
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
  }) async {
    spokenTexts.add(text);
  }

  @override
  Future<void> stop() async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('McqScorer unit tests', () {
    test('maps exact 0-50 score boundaries to correct levels', () {
      expect(McqScorer.levelFor50Score(0), 'Beginner');
      expect(McqScorer.levelFor50Score(15), 'Beginner');
      expect(McqScorer.levelFor50Score(16), 'Intermediate');
      expect(McqScorer.levelFor50Score(30), 'Intermediate');
      expect(McqScorer.levelFor50Score(31), 'Advanced');
      expect(McqScorer.levelFor50Score(40), 'Advanced');
      expect(McqScorer.levelFor50Score(41), 'Expert');
      expect(McqScorer.levelFor50Score(50), 'Expert');
    });

    test('normalizes shorter quiz scores onto 0-50 scale for level badge', () {
      expect(
        McqScorer.levelForScore(earnedMarks: 0, totalMarks: 10),
        'Beginner',
      );
      expect(
        McqScorer.levelForScore(earnedMarks: 5, totalMarks: 10),
        'Intermediate',
      );
      expect(
        McqScorer.levelForScore(earnedMarks: 7, totalMarks: 10),
        'Advanced',
      );
      expect(
        McqScorer.levelForScore(earnedMarks: 10, totalMarks: 10),
        'Expert',
      );
    });

    test('evaluates total marks, section-wise marks, and timed-out answers', () {
      const questions = [
        McqQuestion(
          id: 'g1',
          section: McqSection.grammar,
          question: 'She ___ to school every day.',
          options: ['go', 'goes', 'going', 'gone'],
          correctIndex: 1,
          explanation: 'Third-person singular takes -es: She goes.',
          marks: 2,
        ),
        McqQuestion(
          id: 'v1',
          section: McqSection.vocabulary,
          question: 'Closest synonym for "concise"?',
          options: ['Lengthy', 'Brief and clear', 'Confusing', 'Loud'],
          correctIndex: 1,
          explanation: '"Concise" means brief and clear.',
          marks: 1,
        ),
      ];
      final result = McqScorer.evaluate(
        questions: questions,
        selectedAnswers: const <int, int?>{
          0: 1,
          1: null,
        },
        timedOutIndices: const <int>{1},
        title: 'Quick Quiz',
        isPlacementTest: false,
      );

      expect(result.totalEarnedMarks, 2);
      expect(result.totalPossibleMarks, 3);
      expect(result.sectionScores.length, 2);

      final grammar = result.sectionScores
          .firstWhere((s) => s.section == McqSection.grammar);
      expect(grammar.earnedMarks, 2);
      expect(grammar.totalMarks, 2);

      final vocab = result.sectionScores
          .firstWhere((s) => s.section == McqSection.vocabulary);
      expect(vocab.earnedMarks, 0);
      expect(vocab.totalMarks, 1);
      expect(result.attempts[1].timedOut, isTrue);
    });
  });

  group('PlacementCooldown 30-day policy tests', () {
    test('enforces 30-day cooldown after placement test', () {
      final completed = DateTime(2026, 12, 1, 10, 0);
      expect(
        PlacementCooldown.remainingDays(
          completed,
          now: DateTime(2026, 12, 10, 10, 0),
        ),
        21,
      );
      expect(
        PlacementCooldown.remainingCooldown(
          completed,
          now: DateTime(2026, 12, 31, 10, 0),
        ),
        Duration.zero,
      );
    });
  });

  group('Test & Placement empty states', () {
    testWidgets('PlacementTestScreen shows empty state when no questions exist',
        (tester) async {
      final verifiedSession = AuthSession(
        user: SpeakUpUser(
          uid: 'u1',
          name: 'Student Tester',
          emailOrPhone: 'student@example.com',
          age: 20,
          college: 'MIT',
          nativeLanguage: 'Hindi',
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(verifiedSession)),
            placementQuestionsProvider.overrideWith((ref) async => const []),
            placementDraftProvider.overrideWith((ref) async => null),
          ],
          child: const MaterialApp(home: PlacementTestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Questions are being updated. Please try again later.'),
          findsOneWidget);
      expect(find.textContaining('/tools'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('TestScreen shows empty state when no questions exist',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            placementQuestionsProvider.overrideWith((ref) async => const []),
            lastPlacementDateProvider.overrideWith((ref) async => null),
          ],
          child: const MaterialApp(home: Scaffold(body: TestScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No questions published yet'), findsOneWidget);
      expect(find.textContaining('/tools'), findsNothing);
      expect(find.text('Refresh'), findsOneWidget);
    });
  });

  group('Placement ordering, local cache & listening TTS tests', () {
    test('orders sections strictly, shuffles within section, and preserves options', () {
      final raw = <McqQuestion>[
        const McqQuestion(
          id: 'l1',
          section: McqSection.listening,
          question: 'What did the speaker say?',
          options: ['Opt 1', 'Opt 2', 'Opt 3', 'Opt 4'],
          correctIndex: 2,
          explanation: 'e',
          marks: 1,
          audioText: 'Hidden listening clip',
        ),
        const McqQuestion(
          id: 'g1',
          section: McqSection.grammar,
          question: 'Grammar 1',
          options: ['G-A', 'G-B', 'G-C', 'G-D'],
          correctIndex: 0,
          explanation: 'e',
          marks: 1,
        ),
        const McqQuestion(
          id: 'p1',
          section: McqSection.pronunciation,
          question: 'Pron 1',
          options: ['P1-A', 'P1-B', 'P1-C', 'P1-D'],
          correctIndex: 1,
          explanation: 'e',
          marks: 1,
        ),
        const McqQuestion(
          id: 'p2',
          section: McqSection.pronunciation,
          question: 'Pron 2',
          options: ['P2-A', 'P2-B', 'P2-C', 'P2-D'],
          correctIndex: 3,
          explanation: 'e',
          marks: 1,
        ),
        const McqQuestion(
          id: 'v1',
          section: McqSection.vocabulary,
          question: 'Vocab 1',
          options: ['V-A', 'V-B', 'V-C', 'V-D'],
          correctIndex: 1,
          explanation: 'e',
          marks: 1,
        ),
        const McqQuestion(
          id: 's1',
          section: McqSection.speaking,
          question: 'Speaking 1',
          options: ['S-A', 'S-B', 'S-C', 'S-D'],
          correctIndex: 0,
          explanation: 'e',
          marks: 1,
        ),
      ];

      final ordered = PlacementQuestionOrderer.orderAndShuffleBySection(
        raw,
        random: Random(42),
      );

      expect(
        ordered.map((q) => q.section).toList(),
        <McqSection>[
          McqSection.pronunciation,
          McqSection.pronunciation,
          McqSection.speaking,
          McqSection.grammar,
          McqSection.vocabulary,
          McqSection.listening,
        ],
      );
      expect(
        ordered.firstWhere((q) => q.id == 'p1').options,
        const ['P1-A', 'P1-B', 'P1-C', 'P1-D'],
      );
    });

    test('PlacementQuestionCache persists and restores questions including audioText', () async {
      String? stored;
      final cache = PlacementQuestionCache(
        readRaw: () async => stored,
        writeRaw: (payload) async {
          stored = payload;
        },
      );

      await cache.save(const <McqQuestion>[
        McqQuestion(
          id: 'l_cached',
          section: McqSection.listening,
          question: 'Where is the class?',
          options: ['Room 1', 'Room 2', 'Room 3', 'Room 4'],
          correctIndex: 1,
          explanation: 'Room 2.',
          marks: 1,
          audioText: 'Please go to Room 2 at nine.',
        ),
      ]);

      final reloader = PlacementQuestionCache(
        readRaw: () async => stored,
        writeRaw: (payload) async {},
      );
      final loaded = await reloader.load();
      expect(loaded.length, 1);
      expect(loaded.first.id, 'l_cached');
      expect(loaded.first.audioText, 'Please go to Room 2 at nine.');
    });

    testWidgets('McqTestScreen plays listening audio via TTS, hides audioText, and limits replays to 2',
        (tester) async {
      final fakeTts = _FakeListeningTtsClient();
      const hiddenClip = 'The library closes at 6 PM on Fridays.';
      const questions = <McqQuestion>[
        McqQuestion(
          id: 'listen_1',
          section: McqSection.listening,
          question: 'When does the library close on Fridays?',
          options: ['4 PM', '5 PM', '6 PM', '8 PM'],
          correctIndex: 2,
          explanation: 'The speaker said 6 PM.',
          marks: 1,
          audioText: hiddenClip,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pronunciationTtsClientProvider.overrideWithValue(fakeTts),
          ],
          child: const MaterialApp(
            home: McqTestScreen(
              questions: questions,
              title: 'Placement Test',
              isPlacementTest: true,
            ),
          ),
        ),
      );
      await tester.pump();

      // Auto-played once, audioText is hidden from UI.
      expect(fakeTts.spokenTexts, const [hiddenClip]);
      expect(find.textContaining(hiddenClip), findsNothing);
      expect(find.text('Replay (2)'), findsOneWidget);

      // Replay 1
      await tester.tap(find.byKey(const Key('listening_play_replay_button')));
      await tester.pump();
      expect(fakeTts.spokenTexts.length, 2);
      expect(find.text('Replay (1)'), findsOneWidget);

      // Replay 2 (max)
      await tester.tap(find.byKey(const Key('listening_play_replay_button')));
      await tester.pump();
      expect(fakeTts.spokenTexts.length, 3);
      expect(find.text('Maxed'), findsOneWidget);

      // 3rd replay ignored
      await tester.tap(find.byKey(const Key('listening_play_replay_button')));
      await tester.pump();
      expect(fakeTts.spokenTexts.length, 3);
    });

    test('placement evaluation includes all 5 sections and restores draft order', () {
      const subset = <McqQuestion>[
        McqQuestion(
          id: 'P01',
          section: McqSection.pronunciation,
          question: 'P1',
          options: ['A', 'B', 'C', 'D'],
          correctIndex: 0,
          explanation: 'e',
          marks: 1,
        ),
        McqQuestion(
          id: 'G01',
          section: McqSection.grammar,
          question: 'G1',
          options: ['A', 'B', 'C', 'D'],
          correctIndex: 1,
          explanation: 'e',
          marks: 1,
        ),
      ];

      final res = McqScorer.evaluate(
        questions: subset,
        selectedAnswers: const {0: 0, 1: 0},
        title: 'Placement Test',
        isPlacementTest: true,
      );
      expect(
        res.sectionScores.map((s) => s.section).toList(),
        McqSection.values,
      );
      final firestoreMap = res.toFirestore(uid: 'u1');
      final sectionScoresMap =
          firestoreMap['sectionScores'] as Map<String, Map<String, int>>;
      expect(
        sectionScoresMap.keys.toSet(),
        {'pronunciation', 'speaking', 'grammar', 'vocabulary', 'listening'},
      );

      final reordered = restoreDraftQuestionOrder(
        subset,
        const PlacementDraft(
          currentIndex: 1,
          selectedAnswers: {0: 1},
          questionIds: ['G01', 'P01'],
        ),
      );
      expect(reordered.map((q) => q.id).toList(), ['G01', 'P01']);
    });

    testWidgets('McqTestScreen prevents double submission on rapid submit',
        (tester) async {
      final trackingRepo = _TrackingMcqRepository();
      const questions = <McqQuestion>[
        McqQuestion(
          id: 'g1',
          section: McqSection.grammar,
          question: 'She ___ home.',
          options: ['go', 'goes', 'going', 'gone'],
          correctIndex: 1,
          explanation: 'goes',
          marks: 1,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mcqRepositoryProvider.overrideWithValue(trackingRepo),
          ],
          child: const MaterialApp(
            home: McqTestScreen(
              questions: questions,
              title: 'Placement Test',
              isPlacementTest: true,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('mcq_option_1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('mcq_next_submit_button')));
      await tester.tap(
        find.byKey(const Key('mcq_next_submit_button')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      expect(trackingRepo.saveTestCalls, 1);
      expect(find.text('Start my learning plan'), findsOneWidget);
    });

    testWidgets('TestScreen after completion shows result, 5 sections, Review answers, and no retake button',
        (tester) async {
      final placedUser = SpeakUpUser(
        uid: 'u_placed',
        name: 'Kiran Kumar',
        emailOrPhone: 'kiran@example.com',
        age: 20,
        college: 'Anna Univ',
        nativeLanguage: 'Tamil',
        goal: 'Interview',
        dailyMinutes: 30,
        level: 'Intermediate',
        streak: 1,
        isPremium: false,
        createdAt: DateTime(2026, 12, 10),
        hasCompletedPlacementTest: true,
        lastPlacementAt: DateTime(2026, 12, 11),
      );

      final result = McqTestResult(
        testId: 'test_p1',
        title: 'Placement Test',
        isPlacementTest: true,
        totalEarnedMarks: 28,
        totalPossibleMarks: 50,
        level: 'Intermediate',
        sectionScores: const [
          SectionScore(section: McqSection.pronunciation, earnedMarks: 9, totalMarks: 15, correctCount: 9, questionCount: 15),
          SectionScore(section: McqSection.speaking, earnedMarks: 6, totalMarks: 10, correctCount: 6, questionCount: 10),
          SectionScore(section: McqSection.grammar, earnedMarks: 5, totalMarks: 10, correctCount: 5, questionCount: 10),
          SectionScore(section: McqSection.vocabulary, earnedMarks: 3, totalMarks: 5, correctCount: 3, questionCount: 5),
          SectionScore(section: McqSection.listening, earnedMarks: 5, totalMarks: 10, correctCount: 5, questionCount: 10),
        ],
        attempts: const [
          QuestionAttempt(
            question: McqQuestion(
              id: 'G01',
              section: McqSection.grammar,
              question: 'She ___ to school.',
              options: ['go', 'goes', 'going', 'gone'],
              correctIndex: 1,
              explanation: 'Simple present takes goes.',
              marks: 1,
            ),
            selectedIndex: 1,
            isCorrect: true,
          ),
        ],
        completedAt: DateTime(2026, 12, 11),
      );

      final dashboardData = HomeDashboardData(
        plan: DailyPlan(
          uid: 'u_placed',
          dateKey: '2026-12-11',
          totalMinutes: 0,
          tasks: const [],
        ),
        lessons: const [],
        challenge: null,
        leaderboard: const [],
        userRank: 0,
        streak: 1,
        lastStreakDate: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(
                AuthSession(
                  user: placedUser,
                  isNewUser: false,
                  isEmailVerified: true,
                  hasProfile: true,
                ),
              ),
            ),
            latestPlacementResultProvider.overrideWith((ref) async => result),
            homeDashboardProvider.overrideWith(
              (ref) => _StaticHomeController(ref, dashboardData),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: TestScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('completed_placement_summary_card')),
          findsOneWidget);
      expect(find.text('Total Score: 28 / 50'), findsOneWidget);
      expect(find.text('Intermediate'), findsOneWidget);
      expect(find.text('2026-12-11'), findsOneWidget);
      expect(find.text('9/15'), findsOneWidget);
      expect(find.text('6/10'), findsOneWidget);
      expect(find.byKey(const Key('placement_summary_vocabulary')),
          findsOneWidget);
      expect(find.byKey(const Key('placement_summary_listening')),
          findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('Practice quizzes will appear as lessons are added.'),
          findsOneWidget);
      expect(find.textContaining('Retake'), findsNothing);
      expect(find.text('Full Placement Assessment'), findsNothing);

      // Opening Review answers opens TestResultScreen without any retry button.
      await tester.ensureVisible(
        find.byKey(const Key('review_placement_answers_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('review_placement_answers_button')));
      await tester.pumpAndSettle();
      expect(find.text('Answer key'), findsOneWidget);
      expect(find.byKey(const Key('retry_quiz_button')), findsNothing);
    });
  });
}

class _StaticHomeController extends HomeController {
  _StaticHomeController(Ref ref, HomeDashboardData initial)
      : super(
          ref: ref,
          uid: initial.plan.uid,
          initialStreak: initial.streak,
          userLevel: 'Intermediate',
        ) {
    state = AsyncValue.data(initial);
  }

  @override
  Future<void> load() async {}
}
