import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:speakup/core/utils/server_clock.dart';
import 'package:speakup/features/home/domain/daily_plan_generator.dart';
import 'package:speakup/features/home/domain/home_dashboard_models.dart';
import 'package:speakup/features/home/domain/home_repository.dart';
import 'package:speakup/features/home/domain/streak_service.dart';
import 'package:speakup/features/home/presentation/home_controller.dart';
import 'package:speakup/features/home/presentation/widgets/leaderboard_preview_card.dart';
import 'package:speakup/features/home/presentation/widgets/lessons_carousel.dart';
import 'package:speakup/features/home/presentation/widgets/todays_plan_card.dart';
import 'package:speakup/features/home/presentation/widgets/tough_challenge_card.dart';
import 'package:speakup/features/test/data/mcq_repository_impl.dart';
import 'package:speakup/features/test/domain/mcq_question.dart';
import 'package:speakup/features/test/domain/mcq_repository.dart';
import 'package:speakup/features/test/domain/mcq_test_result.dart';

class _InMemoryStatefulHomeRepo implements HomeRepository {
  _InMemoryStatefulHomeRepo({
    required this.lessonsCatalog,
    this.initialStreak = 0,
    this.lastStreakDate,
  });

  final List<LessonUnit> lessonsCatalog;
  final DailyChallenge? challenge = null;
  final Map<String, DailyPlan> plans = <String, DailyPlan>{};
  final Map<String, LessonUnit> progress = <String, LessonUnit>{};
  int planCreateCalls = 0;
  int completionWriteCount = 0;
  int initialStreak;
  DateTime? lastStreakDate;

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
    final key = '${uid}_${DailyPlanGenerator.formatDateKey(date)}';
    if (plans.containsKey(key)) {
      return plans[key]!;
    }
    planCreateCalls += 1;
    final generated = DailyPlanGenerator.generate(
      uid: uid,
      date: date,
      sectionScores: latestTest?.sectionScores,
      lessons: lessons ?? lessonsCatalog,
      challenge: challenge ?? this.challenge,
      userLevel: userLevel,
      dailyMinutes: dailyMinutes,
    );
    plans[key] = generated;
    return generated;
  }

  @override
  Future<void> saveDailyPlan(DailyPlan plan) async {
    plans['${plan.uid}_${plan.dateKey}'] = plan;
  }

  @override
  Future<List<LessonUnit>> fetchLessons(
    String uid, {
    String? userLevel,
    List<SectionScore>? sectionScores,
  }) async {
    final merged = lessonsCatalog
        .map((u) => progress[u.id] ?? u)
        .toList();
    return LessonPathBuilder.buildPath(
      lessons: merged,
      userLevel: userLevel,
      sectionScores: sectionScores,
    );
  }

  @override
  Future<void> saveLessonProgress({
    required String uid,
    required LessonUnit unit,
  }) async {
    progress[unit.id] = unit;
  }

  @override
  Future<LessonQuizCompletionResult> completeLessonQuiz({
    required String uid,
    required LessonUnit unit,
    required int scorePercentage,
    String? nextLessonId,
  }) async {
    if (scorePercentage < LessonUnit.quizPassPercentage) {
      return LessonQuizCompletionResult(
        passed: false,
        alreadyCompleted: false,
        scorePercentage: scorePercentage,
      );
    }
    final existing = progress[unit.id];
    if (existing?.isCompleted == true) {
      return LessonQuizCompletionResult(
        passed: true,
        alreadyCompleted: true,
        scorePercentage: scorePercentage,
      );
    }
    completionWriteCount += 1;
    progress[unit.id] = unit.copyWith(
      status: LessonStatus.completed,
      progress: 100,
      score: scorePercentage,
      completedAt: DateTime.utc(2026, 12, 10, 3, 0),
    );
    if (nextLessonId != null) {
      final next = lessonsCatalog.where((u) => u.id == nextLessonId).firstOrNull;
      if (next != null && !(progress[nextLessonId]?.isCompleted ?? false)) {
        progress[nextLessonId] = next.copyWith(
          status: LessonStatus.unlocked,
          isUnlocked: true,
        );
      }
    }
    return LessonQuizCompletionResult(
      passed: true,
      alreadyCompleted: false,
      scorePercentage: scorePercentage,
      unlockedNextLessonId: nextLessonId,
    );
  }

  @override
  Future<DailyChallenge?> fetchDailyChallenge(DateTime date, {String uid = ''}) async =>
      challenge;

  @override
  Future<void> markChallengeCompleted(String challengeId, {String uid = ''}) async {}

  @override
  Future<(List<LeaderboardEntry>, int?)> fetchLeaderboardPreview(String uid) async =>
      (const <LeaderboardEntry>[], null);

  @override
  Future<(int, DateTime?)> fetchStreakState({
    required String uid,
    required int fallbackStreak,
  }) async =>
      (initialStreak, lastStreakDate);

  @override
  Future<StreakEvaluation> applyStreakTransaction({
    required String uid,
    required DateTime todayIst,
    required bool isPlanFullyComplete,
    int fallbackStreak = 0,
  }) async {
    const service = StreakService();
    final eval = service.recordPlanCompletion(
      currentStreak: initialStreak,
      lastCompletedDate: lastStreakDate,
      today: todayIst,
      isPlanFullyComplete: isPlanFullyComplete,
    );
    if (eval.didIncrement || eval.wasReset) {
      initialStreak = eval.streak;
      lastStreakDate = eval.lastCompletedDate;
    }
    return eval;
  }

  @override
  Future<void> saveStreakState({
    required String uid,
    required int streak,
    required DateTime? lastCompletedDate,
  }) async {
    initialStreak = streak;
    lastStreakDate = lastCompletedDate;
  }
}

class _StubMcqRepo implements McqRepository {
  @override
  Future<void> clearPlacementDraft(String uid) async {}

  @override
  Future<DateTime?> fetchLastPlacementDate(String uid) async => null;

  @override
  Future<McqTestResult?> fetchLatestTestResult(String uid) async => null;

  @override
  Future<McqTestResult?> fetchLatestPlacementResult(String uid) async => null;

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
  }) async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('ServerClock Asia/Kolkata checks', () {
    test('converts UTC timestamp and HTTP Date header to Asia/Kolkata YYYY-MM-DD',
        () {
      // 2026-12-10 19:00 UTC is already 2026-12-11 00:30 IST (+05:30).
      final lateUtc = DateTime.utc(2026, 12, 10, 19, 0);
      expect(ServerClock.formatIstDateKey(lateUtc), '2026-12-11');

      final parsedHeader =
          ServerClock.parseHttpDateHeader('Thu, 10 Dec 2026 19:00:00 GMT');
      expect(parsedHeader, isNotNull);
      expect(ServerClock.formatIstDateKey(parsedHeader!), '2026-12-11');
    });
  });

  group('StreakService unit tests', () {
    const service = StreakService();

    test('does not increase streak when daily plan is only partially complete',
        () {
      final result = service.recordPlanCompletion(
        currentStreak: 4,
        lastCompletedDate: DateTime(2026, 12, 7),
        today: DateTime(2026, 12, 8),
        isPlanFullyComplete: false,
      );

      expect(result.streak, 4);
      expect(result.didIncrement, isFalse);
      expect(result.wasReset, isFalse);
    });

    test('increments streak when whole daily plan completes on consecutive day',
        () {
      final result = service.recordPlanCompletion(
        currentStreak: 4,
        lastCompletedDate: DateTime(2026, 12, 7, 21, 30),
        today: DateTime(2026, 12, 8, 9, 0),
        isPlanFullyComplete: true,
      );

      expect(result.streak, 5);
      expect(result.didIncrement, isTrue);
      expect(result.wasReset, isFalse);
    });

    test('does not double-increment when completed again on same calendar day',
        () {
      final result = service.recordPlanCompletion(
        currentStreak: 5,
        lastCompletedDate: DateTime(2026, 12, 8, 9, 0),
        today: DateTime(2026, 12, 8, 22, 0),
        isPlanFullyComplete: true,
      );

      expect(result.streak, 5);
      expect(result.didIncrement, isFalse);
    });

    test('resets streak to 0 when a full calendar day is missed', () {
      final eval = service.evaluateOnDayOpen(
        currentStreak: 12,
        lastCompletedDate: DateTime(2026, 12, 6),
        today: DateTime(2026, 12, 8),
      );

      expect(eval.streak, 0);
      expect(eval.wasReset, isTrue);

      final completed = service.recordPlanCompletion(
        currentStreak: 12,
        lastCompletedDate: DateTime(2026, 12, 6),
        today: DateTime(2026, 12, 8),
        isPlanFullyComplete: true,
      );

      expect(completed.streak, 1);
      expect(completed.didIncrement, isTrue);
      expect(completed.wasReset, isTrue);
    });
  });

  group('DailyPlanGenerator & LessonUnit unlock tests', () {
    test('orders daily plan tasks starting from weakest test sections', () {
      final plan = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime(2026, 12, 8),
        sectionScores: const [
          SectionScore(
            section: McqSection.pronunciation,
            earnedMarks: 15,
            totalMarks: 15,
            correctCount: 5,
            questionCount: 5,
          ),
          SectionScore(
            section: McqSection.listening,
            earnedMarks: 2,
            totalMarks: 10,
            correctCount: 1,
            questionCount: 5,
          ),
          SectionScore(
            section: McqSection.grammar,
            earnedMarks: 4,
            totalMarks: 10,
            correctCount: 2,
            questionCount: 5,
          ),
          SectionScore(
            section: McqSection.vocabulary,
            earnedMarks: 3,
            totalMarks: 5,
            correctCount: 3,
            questionCount: 5,
          ),
          SectionScore(
            section: McqSection.speaking,
            earnedMarks: 8,
            totalMarks: 10,
            correctCount: 4,
            questionCount: 5,
          ),
        ],
      );

      expect(plan.totalMinutes, 30);
      expect(plan.dateKey, '2026-12-08');
      expect(
        plan.tasks.map((t) => t.section).toList(),
        [
          McqSection.listening,
          McqSection.grammar,
          McqSection.vocabulary,
          McqSection.speaking,
        ],
      );
      expect(plan.tasks.map((t) => t.minutes).toList(), [10, 10, 5, 5]);
    });

    test('scales daily plan task durations to registered dailyMinutes (15 & 45)',
        () {
      final plan15 = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime(2026, 12, 8),
        dailyMinutes: 15,
      );
      expect(plan15.totalMinutes, 15);
      expect(plan15.tasks.map((t) => t.minutes).toList(), [5, 4, 3, 3]);

      final plan45 = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime(2026, 12, 8),
        dailyMinutes: 45,
      );
      expect(plan45.totalMinutes, 45);
      expect(plan45.tasks.map((t) => t.minutes).toList(), [15, 15, 10, 5]);
    });

    test('builds path by level + weakness and never repeats completed lessons in daily plan',
        () {
      const catalog = [
        LessonUnit(
          id: 'l_gram',
          title: 'Grammar Core',
          section: McqSection.grammar,
          progress: 100,
          status: LessonStatus.completed,
          isUnlocked: true,
          orderIndex: 0,
        ),
        LessonUnit(
          id: 'l_listen',
          title: 'Active Listening',
          section: McqSection.listening,
          progress: 0,
          isUnlocked: false,
          orderIndex: 1,
        ),
        LessonUnit(
          id: 'l_vocab',
          title: 'Daily Vocabulary',
          section: McqSection.vocabulary,
          progress: 0,
          isUnlocked: false,
          orderIndex: 2,
        ),
        LessonUnit(
          id: 'l_speak',
          title: 'Speaking Clarity',
          section: McqSection.speaking,
          progress: 0,
          isUnlocked: false,
          orderIndex: 3,
        ),
      ];

      final plan = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime.utc(2026, 12, 10),
        lessons: catalog,
        challenge: const DailyChallenge(
          id: '2026-12-10',
          prompt: 'Describe your proudest project.',
          isCompleted: false,
        ),
        dailyMinutes: 30,
      );

      expect(plan.totalMinutes, 30);
      expect(plan.tasks.any((t) => t.lessonUnitId == 'l_gram'), isFalse);
      expect(plan.tasks.last.isChallenge, isTrue);
      expect(plan.tasks.length, 4);
    });

    test('adapts lesson count and task durations cleanly for 15, 30, and 45 min goals', () {
      const fiveLessons = [
        LessonUnit(id: 'u1', title: 'Pronunciation', section: McqSection.pronunciation, progress: 0, isUnlocked: true, orderIndex: 0),
        LessonUnit(id: 'u2', title: 'Speaking', section: McqSection.speaking, progress: 0, isUnlocked: false, orderIndex: 1),
        LessonUnit(id: 'u3', title: 'Grammar', section: McqSection.grammar, progress: 0, isUnlocked: false, orderIndex: 2),
        LessonUnit(id: 'u4', title: 'Vocabulary', section: McqSection.vocabulary, progress: 0, isUnlocked: false, orderIndex: 3),
        LessonUnit(id: 'u5', title: 'Listening', section: McqSection.listening, progress: 0, isUnlocked: false, orderIndex: 4),
      ];
      const ch = DailyChallenge(id: '2026-12-15', prompt: 'Speak 60s', isCompleted: false);

      final plan15 = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime.utc(2026, 12, 15),
        lessons: fiveLessons,
        challenge: ch,
        dailyMinutes: 15,
      );
      expect(plan15.totalMinutes, 15);
      expect(plan15.tasks.length, 3); // 2 lessons + 1 challenge
      expect(plan15.tasks.last.isChallenge, isTrue);

      final plan30 = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime.utc(2026, 12, 15),
        lessons: fiveLessons,
        challenge: ch,
        dailyMinutes: 30,
      );
      expect(plan30.totalMinutes, 30);
      expect(plan30.tasks.length, 4); // 3 lessons + 1 challenge
      expect(plan30.tasks.last.isChallenge, isTrue);

      final plan45 = DailyPlanGenerator.generate(
        uid: 'u1',
        date: DateTime.utc(2026, 12, 15),
        lessons: fiveLessons,
        challenge: ch,
        dailyMinutes: 45,
      );
      expect(plan45.totalMinutes, 45);
      expect(plan45.tasks.length, 5); // 4 lessons + 1 challenge
      expect(plan45.tasks.last.isChallenge, isTrue);
    });

    test('unlocks next lesson unit only when previous unit reaches 50%', () {
      final lockedChain = LessonUnit.resolveUnlockStates(const [
        LessonUnit(
          id: 'u1',
          title: 'Pronunciation',
          section: McqSection.pronunciation,
          progress: 75,
          isUnlocked: false,
          orderIndex: 0,
        ),
        LessonUnit(
          id: 'u2',
          title: 'Grammar',
          section: McqSection.grammar,
          progress: 30,
          isUnlocked: false,
          orderIndex: 1,
        ),
        LessonUnit(
          id: 'u3',
          title: 'Vocabulary',
          section: McqSection.vocabulary,
          progress: 0,
          isUnlocked: false,
          orderIndex: 2,
        ),
      ]);

      expect(lockedChain[0].isUnlocked, isTrue);
      expect(lockedChain[1].isUnlocked, isTrue);
      expect(lockedChain[2].isUnlocked, isFalse);

      final unlockedChain = LessonUnit.resolveUnlockStates([
        lockedChain[0],
        lockedChain[1].copyWith(progress: 50),
        lockedChain[2],
      ]);
      expect(unlockedChain[2].isUnlocked, isTrue);
    });

    test('hides finished lessons on the next day while keeping same-day completions visible',
        () {
      final units = [
        LessonUnit(
          id: 'done_yesterday',
          title: 'Yesterday Lesson',
          section: McqSection.pronunciation,
          progress: 100,
          status: LessonStatus.completed,
          isUnlocked: true,
          orderIndex: 0,
          completedAt: DateTime.utc(2026, 12, 14, 10, 0),
        ),
        LessonUnit(
          id: 'done_today',
          title: 'Today Lesson',
          section: McqSection.grammar,
          progress: 100,
          status: LessonStatus.completed,
          isUnlocked: true,
          orderIndex: 1,
          completedAt: DateTime.utc(2026, 12, 15, 4, 0),
        ),
        const LessonUnit(
          id: 'pending_today',
          title: 'Next Lesson',
          section: McqSection.speaking,
          progress: 0,
          status: LessonStatus.unlocked,
          isUnlocked: true,
          orderIndex: 2,
        ),
      ];

      final visibleOnDec15 =
          LessonPathBuilder.hidePriorDayCompleted(units, '2026-12-15');
      expect(
        visibleOnDec15.map((u) => u.id).toList(),
        ['done_today', 'pending_today'],
      );

      final visibleOnDec16 =
          LessonPathBuilder.hidePriorDayCompleted(units, '2026-12-16');
      expect(visibleOnDec16.map((u) => u.id).toList(), ['pending_today']);
    });
  });

  group('HomeController quiz gate (60%), idempotency, day rollover & streak', () {
    test('failed quiz does not complete; passing quiz unlocks next, prevents duplicate writes, updates plan idempotently, and rolls over day/streak',
        () async {
      final fakeIstNow = [DateTime.utc(2026, 12, 10, 9, 0)];
      final repo = _InMemoryStatefulHomeRepo(
        initialStreak: 2,
        lastStreakDate: DateTime.utc(2026, 12, 9),
        lessonsCatalog: const [
          LessonUnit(
            id: 'l1',
            title: 'Pronunciation Sounds',
            section: McqSection.pronunciation,
            progress: 0,
            isUnlocked: true,
            orderIndex: 0,
          ),
          LessonUnit(
            id: 'l2',
            title: 'Grammar Foundations',
            section: McqSection.grammar,
            progress: 0,
            isUnlocked: false,
            orderIndex: 1,
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          homeRepositoryProvider.overrideWithValue(repo),
          mcqRepositoryProvider.overrideWithValue(_StubMcqRepo()),
          serverIstNowProvider.overrideWithValue(() async => fakeIstNow[0]),
          currentDateProvider.overrideWithValue(() => fakeIstNow[0]),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(
        Provider<HomeController>((ref) {
          return HomeController(
            ref: ref,
            uid: 'student_1',
            initialStreak: 2,
            dailyMinutes: 30,
          );
        }),
      );

      // 1. Open twice on the same IST day -> plan created once (idempotent).
      await controller.load();
      final firstOpenPlan = controller.state.value!;
      expect(repo.planCreateCalls, 1);
      expect(firstOpenPlan.lessons[0].isUnlocked, isTrue);
      expect(firstOpenPlan.lessons[1].isUnlocked, isFalse);

      await controller.load();
      expect(repo.planCreateCalls, 1);

      // 2. Failed quiz (< 60%) must NOT mark lesson completed or unlock next unit.
      final failedRes = await controller.completeLessonFromQuiz(
        section: McqSection.pronunciation,
        scorePercentage: 40,
        unit: controller.state.value!.lessons[0],
      );
      expect(failedRes.passed, isFalse);
      expect(repo.completionWriteCount, 0);
      expect(controller.state.value!.lessons[0].isCompleted, isFalse);
      expect(controller.state.value!.lessons[1].isUnlocked, isFalse);
      expect(controller.state.value!.plan.progressPercent, 0);

      // 3. Passing quiz (>= 60%) completes lesson, unlocks next unit, and ticks plan task immediately.
      final passedRes = await controller.completeLessonFromQuiz(
        section: McqSection.pronunciation,
        scorePercentage: 80,
        unit: controller.state.value!.lessons[0],
      );
      expect(passedRes.passed, isTrue);
      expect(passedRes.alreadyCompleted, isFalse);
      expect(repo.completionWriteCount, 1);
      expect(controller.state.value!.lessons[0].isCompleted, isTrue);
      expect(controller.state.value!.lessons[1].isUnlocked, isTrue);
      expect(controller.state.value!.plan.progressPercent, 60);

      // 4. Duplicate completion write is prevented.
      final duplicateRes = await controller.completeLessonFromQuiz(
        section: McqSection.pronunciation,
        scorePercentage: 100,
        unit: controller.state.value!.lessons[0],
      );
      expect(duplicateRes.passed, isTrue);
      expect(duplicateRes.alreadyCompleted, isTrue);
      expect(repo.completionWriteCount, 1);

      // 5. Complete remaining task in plan -> whole day complete -> streak increments from 2 to 3.
      final finalRes = await controller.completeLessonFromQuiz(
        section: McqSection.grammar,
        scorePercentage: 100,
        unit: controller.state.value!.lessons[1],
      );
      expect(finalRes.passed, isTrue);
      expect(controller.state.value!.plan.isFullyCompleted, isTrue);
      expect(controller.state.value!.streak, 3);

      // 6. Day rollover after missing a full IST day (10th -> 12th) creates new plan & resets streak to 0.
      fakeIstNow[0] = DateTime.utc(2026, 12, 12, 9, 0);
      await controller.load();
      expect(repo.planCreateCalls, 2);
      expect(controller.state.value!.plan.dateKey, '2026-12-12');
      expect(controller.state.value!.streak, 0);
    });
  });

  group('Home empty states', () {
    testWidgets('shows empty states when no lessons, challenge, or scores exist',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TodaysPlanCard(
                    plan: const DailyPlan(
                      uid: 'u1',
                      dateKey: '2026-12-10',
                      totalMinutes: 0,
                      tasks: [],
                    ),
                    onTaskTap: (_) {},
                    onContinueTap: () {},
                  ),
                  LessonsCarousel(
                    lessons: const [],
                    onLessonTap: (_) {},
                  ),
                  ToughChallengeCard(
                    challenge: null,
                    onStartChallenge: () {},
                  ),
                  LeaderboardPreviewCard(
                    entries: const [],
                    userRank: null,
                    onPlayNow: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Your lessons are being prepared. Check back soon.'),
        findsNWidgets(2),
      );
      expect(find.text('No daily challenge scheduled for today.'), findsOneWidget);
      expect(find.text('No scores yet - be the first!'), findsOneWidget);
    });
  });
}
