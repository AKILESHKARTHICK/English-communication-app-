import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../../core/network/connectivity_service.dart';
import '../../../core/notifications/notification_models.dart';
import '../../../core/notifications/notification_permission_dialog.dart';
import '../../../core/utils/server_clock.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../test/data/mcq_repository_impl.dart';
import '../../test/domain/mcq_question.dart';
import '../data/home_repository_impl.dart';
import '../domain/daily_plan_generator.dart';
import '../domain/home_dashboard_models.dart';
import '../domain/home_repository.dart';
import '../domain/streak_service.dart';

/// Injectable clock provider (Asia/Kolkata IST) so unit tests can simulate
/// exact day rollovers deterministically.
final currentDateProvider = Provider<DateTime Function()>((ref) {
  return () => ServerClock.toAsiaKolkata(DateTime.now().toUtc());
});

/// Authoritative server Asia/Kolkata clock provider fetched from backend HTTP
/// headers / RPC so device-clock tampering cannot forge plans or streaks.
final serverIstNowProvider = Provider<Future<DateTime> Function()>((ref) {
  return () => ServerClock.fetchNowIst();
});

final streakServiceProvider = Provider<StreakService>((ref) {
  return const StreakService();
});

final homeRepositoryProvider = Provider<HomeRepository>((ref) {
  return HomeRepositoryImpl();
});

/// Coordinates Home dashboard state: personalized daily plan, sequential
/// lesson unlocking, daily tough challenge, leaderboard preview, and streak.
class HomeController extends StateNotifier<AsyncValue<HomeDashboardData>> {
  HomeController({
    required this.ref,
    required this.uid,
    required this.initialStreak,
    this.userLevel = 'Unplaced',
    this.dailyMinutes = 30,
  }) : super(const AsyncValue.loading()) {
    load();
  }

  final Ref ref;
  final String uid;
  final int initialStreak;
  final String userLevel;
  final int dailyMinutes;

  late final HomeRepository _homeRepo = ref.read(homeRepositoryProvider);
  late final Future<DateTime> Function() _serverIstNow =
      ref.read(serverIstNowProvider);
  late final DateTime Function() _fallbackNow = ref.read(currentDateProvider);

  Future<DateTime> _resolveTodayIst() async {
    try {
      return await _serverIstNow();
    } catch (_) {
      return _fallbackNow();
    }
  }

  Future<void> load() async {
    final userSnapshot = ref.read(authStateProvider).valueOrNull?.user;
    final networkStatus = ref.read(networkStatusServiceProvider);
    final mcqRepo = ref.read(mcqRepositoryProvider);
    final notifService = ref.read(notificationServiceProvider);
    // Touch late final fields synchronously before any async gap so Riverpod
    // dependency rebuilds cannot trigger `!_didChangeDependency`.
    final homeRepo = _homeRepo;
    final resolveIst = _serverIstNow;
    final fallbackNow = _fallbackNow;

    state = const AsyncValue.loading();
    try {
      DateTime todayIst;
      try {
        todayIst = await resolveIst();
      } catch (_) {
        todayIst = fallbackNow();
      }
      final latestTest = await mcqRepo.fetchLatestTestResult(uid);
      final lessons = await homeRepo.fetchLessons(
        uid,
        userLevel: userLevel,
        sectionScores: latestTest?.sectionScores,
      );
      if (lessons.isEmpty) {
        AppErrorClassifier.logDeveloperHint(
          'lessons collection is empty. Import real lessons via /tools to populate the learning path.',
        );
      }
      DailyChallenge? challenge;
      try {
        challenge = await homeRepo.fetchDailyChallenge(todayIst, uid: uid);
      } catch (e, st) {
        await AppErrorClassifier.classifyWithConnectivity(
          e,
          networkStatus: networkStatus,
          context: 'HomeController.fetchDailyChallenge',
          stackTrace: st,
        );
      }

      final visibleLessons = LessonPathBuilder.hidePriorDayCompleted(
        lessons,
        DailyPlanGenerator.formatDateKey(todayIst),
      );
      final plan = await homeRepo.fetchOrCreateDailyPlan(
        uid: uid,
        date: todayIst,
        latestTest: latestTest,
        lessons: visibleLessons,
        challenge: challenge,
        userLevel: userLevel,
        dailyMinutes: dailyMinutes,
      );

      var leaderboard = const <LeaderboardEntry>[];
      int? userRank;
      try {
        final lb = await homeRepo.fetchLeaderboardPreview(uid);
        leaderboard = lb.$1;
        userRank = lb.$2;
      } catch (e, st) {
        await AppErrorClassifier.classifyWithConnectivity(
          e,
          networkStatus: networkStatus,
          context: 'HomeController.fetchLeaderboardPreview',
          stackTrace: st,
        );
      }

      final streakCheck = await homeRepo.applyStreakTransaction(
        uid: uid,
        todayIst: todayIst,
        isPlanFullyComplete: plan.isFullyCompleted,
        fallbackStreak: initialStreak,
      );

      if (!mounted) return;
      final dashboardData = HomeDashboardData(
        plan: plan,
        lessons: LessonPathBuilder.buildPath(
          lessons: visibleLessons,
          userLevel: userLevel,
          sectionScores: latestTest?.sectionScores,
        ),
        challenge: challenge,
        leaderboard: leaderboard,
        userRank: userRank,
        streak: streakCheck.streak,
        lastStreakDate: streakCheck.lastCompletedDate,
      );
      state = AsyncValue.data(dashboardData);
      try {
        await _syncNotifications(
          dashboardData,
          userSnapshot: userSnapshot,
          notifService: notifService,
        );
        if (uid.isNotEmpty) {
          await notifService.syncUserToken(uid);
        }
      } catch (_) {
        // Notification setup/token sync is non-fatal for the dashboard.
      }
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: networkStatus,
        context: 'HomeController.load',
        stackTrace: st,
      );
      if (!mounted) return;
      state = AsyncValue.error(classified, st);
    }
  }

  /// Completes a lesson quiz using the 60% pass threshold, preventing
  /// duplicate completion writes and immediately updating Home UI state.
  Future<LessonQuizCompletionResult> completeLessonFromQuiz({
    required McqSection section,
    required int scorePercentage,
    DailyPlanTask? task,
    LessonUnit? unit,
  }) async {
    final current = state.valueOrNull;
    if (current == null) {
      return LessonQuizCompletionResult(
        passed: scorePercentage >= LessonUnit.quizPassPercentage,
        alreadyCompleted: false,
        scorePercentage: scorePercentage,
      );
    }

    if (scorePercentage < LessonUnit.quizPassPercentage) {
      return LessonQuizCompletionResult(
        passed: false,
        alreadyCompleted: false,
        scorePercentage: scorePercentage,
      );
    }

    final idx = current.lessons.indexWhere(
      (u) =>
          (unit != null && u.id == unit.id) ||
          (task != null && u.id == task.lessonUnitId) ||
          (u.isUnlocked && !u.isCompleted && u.section == section),
    );
    final resolvedIdx = idx >= 0
        ? idx
        : current.lessons.indexWhere((u) => u.section == section);

    List<LessonUnit> nextLessons = current.lessons;
    LessonQuizCompletionResult quizResult = LessonQuizCompletionResult(
      passed: true,
      alreadyCompleted: false,
      scorePercentage: scorePercentage,
    );

    if (resolvedIdx >= 0) {
      final target = current.lessons[resolvedIdx];
      final nextUnitId = resolvedIdx + 1 < current.lessons.length
          ? current.lessons[resolvedIdx + 1].id
          : null;

      quizResult = await _homeRepo.completeLessonQuiz(
        uid: uid,
        unit: target,
        scorePercentage: scorePercentage,
        nextLessonId: nextUnitId,
      );

      final updatedList = List<LessonUnit>.from(current.lessons);
      updatedList[resolvedIdx] = target.copyWith(
        status: LessonStatus.completed,
        progress: 100,
        score: scorePercentage,
        completedAt: target.completedAt ?? DateTime.now().toUtc(),
      );
      if (nextUnitId != null && resolvedIdx + 1 < updatedList.length) {
        final nextUnit = updatedList[resolvedIdx + 1];
        if (!nextUnit.isCompleted) {
          updatedList[resolvedIdx + 1] = nextUnit.copyWith(
            isUnlocked: true,
            status: LessonStatus.unlocked,
          );
        }
      }
      nextLessons = LessonUnit.resolveUnlockStates(updatedList);
    }

    final targetUnitId = resolvedIdx >= 0
        ? current.lessons[resolvedIdx].id
        : (task?.lessonUnitId ?? unit?.id ?? '');
    final updatedTasks = current.plan.tasks.map((t) {
      final matches = (task != null && t.id == task.id) ||
          (targetUnitId.isNotEmpty && t.lessonUnitId == targetUnitId) ||
          (!t.isChallenge && t.section == section);
      return matches ? t.copyWith(isCompleted: true) : t;
    }).toList();
    final updatedPlan = current.plan.copyWith(tasks: updatedTasks);

    final todayIst = await _resolveTodayIst();
    await _homeRepo.saveDailyPlan(updatedPlan);
    final streakEval = await _homeRepo.applyStreakTransaction(
      uid: uid,
      todayIst: todayIst,
      isPlanFullyComplete: updatedPlan.isFullyCompleted,
      fallbackStreak: current.streak,
    );

    if (!mounted) return quizResult;
    final nextData = current.copyWith(
      plan: updatedPlan,
      lessons: nextLessons,
      streak: streakEval.streak,
      lastStreakDate: streakEval.lastCompletedDate,
    );
    state = AsyncValue.data(nextData);
    await _syncNotifications(nextData);
    return quizResult;
  }

  /// Marks a daily plan task completed (practice activity), updates its matching
  /// lesson unit progress, and updates streak transactionally when all tasks finish.
  Future<StreakEvaluation?> completeTask(
    DailyPlanTask task, {
    int progressIncrement = 50,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return null;

    if (task.isChallenge && current.challenge != null) {
      await _homeRepo.markChallengeCompleted(current.challenge!.id, uid: uid);
    }

    final updatedTasks = current.plan.tasks
        .map(
          (t) => t.id == task.id ? t.copyWith(isCompleted: true) : t,
        )
        .toList();
    final updatedPlan = current.plan.copyWith(tasks: updatedTasks);

    final updatedLessons = task.isChallenge
        ? current.lessons
        : await _incrementLessonForSection(
            current.lessons,
            section: task.section,
            unitId: task.lessonUnitId,
            increment: progressIncrement,
          );

    final todayIst = await _resolveTodayIst();
    await _homeRepo.saveDailyPlan(updatedPlan);
    final streakEval = await _homeRepo.applyStreakTransaction(
      uid: uid,
      todayIst: todayIst,
      isPlanFullyComplete: updatedPlan.isFullyCompleted,
      fallbackStreak: current.streak,
    );

    if (!mounted) return streakEval;
    final nextData = current.copyWith(
      plan: updatedPlan,
      lessons: updatedLessons,
      challenge: task.isChallenge && current.challenge != null
          ? current.challenge!.copyWith(isCompleted: true)
          : current.challenge,
      streak: streakEval.streak,
      lastStreakDate: streakEval.lastCompletedDate,
    );
    state = AsyncValue.data(nextData);
    await _syncNotifications(nextData);
    return streakEval;
  }

  /// Updates a lesson unit's progress after a practice activity finishes,
  /// marks matching Today's Plan task complete, and evaluates streak transactionally.
  Future<StreakEvaluation?> completeLessonProgress({
    required String unitId,
    required McqSection section,
    int progressIncrement = 50,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return null;

    final updatedLessons = await _incrementLessonForSection(
      current.lessons,
      section: section,
      unitId: unitId,
      increment: progressIncrement,
    );

    final updatedTasks = current.plan.tasks
        .map(
          (t) => (t.lessonUnitId == unitId || (!t.isChallenge && t.section == section))
              ? t.copyWith(isCompleted: true)
              : t,
        )
        .toList();
    final updatedPlan = current.plan.copyWith(tasks: updatedTasks);

    final todayIst = await _resolveTodayIst();
    await _homeRepo.saveDailyPlan(updatedPlan);
    final streakEval = await _homeRepo.applyStreakTransaction(
      uid: uid,
      todayIst: todayIst,
      isPlanFullyComplete: updatedPlan.isFullyCompleted,
      fallbackStreak: current.streak,
    );

    if (!mounted) return streakEval;
    final nextData = current.copyWith(
      plan: updatedPlan,
      lessons: updatedLessons,
      streak: streakEval.streak,
      lastStreakDate: streakEval.lastCompletedDate,
    );
    state = AsyncValue.data(nextData);
    await _syncNotifications(nextData);
    return streakEval;
  }

  /// Re-evaluates and schedules reminders for the current dashboard snapshot.
  Future<void> syncNotificationsNow() async {
    final current = state.valueOrNull;
    if (current != null) {
      await _syncNotifications(current);
    }
  }

  Future<void> _syncNotifications(
    HomeDashboardData data, {
    SpeakUpUser? userSnapshot,
    NotificationService? notifService,
  }) async {
    final user = userSnapshot ?? ref.read(authStateProvider).valueOrNull?.user;
    final pendingLesson = data.lessons
        .where((u) => u.isUnlocked && !u.isCompleted)
        .firstOrNull;
    final pendingTasks = data.plan.tasks.where((t) => !t.isCompleted).length;

    final service = notifService ?? ref.read(notificationServiceProvider);
    if (service == null) return;
    try {
      await service.syncReminders(
        ReminderSyncRequest(
          uid: uid,
          hour: user?.notificationHour ?? 8,
          minute: user?.notificationMinute ?? 0,
          streak: data.streak,
          isPlanCompleteToday: data.plan.isFullyCompleted,
          pendingLessonTitle: pendingLesson?.title,
          pendingTaskCount: pendingTasks,
        ),
        nowOverride: _fallbackNow(),
      );
    } catch (_) {
      // Reminder scheduling is non-fatal when local plugins/Firebase are uninitialized.
    }
  }

  Future<void> completeDailyChallenge() async {
    final current = state.valueOrNull;
    final challenge = current?.challenge;
    if (current == null || challenge == null) return;

    await _homeRepo.markChallengeCompleted(challenge.id, uid: uid);

    final updatedTasks = current.plan.tasks
        .map(
          (t) => t.isChallenge ? t.copyWith(isCompleted: true) : t,
        )
        .toList();
    final updatedPlan = current.plan.copyWith(tasks: updatedTasks);

    final todayIst = await _resolveTodayIst();
    await _homeRepo.saveDailyPlan(updatedPlan);
    final streakEval = await _homeRepo.applyStreakTransaction(
      uid: uid,
      todayIst: todayIst,
      isPlanFullyComplete: updatedPlan.isFullyCompleted,
      fallbackStreak: current.streak,
    );

    if (!mounted) return;
    final nextData = current.copyWith(
      plan: updatedPlan,
      challenge: challenge.copyWith(isCompleted: true),
      streak: streakEval.streak,
      lastStreakDate: streakEval.lastCompletedDate,
    );
    state = AsyncValue.data(nextData);
    await _syncNotifications(nextData);
  }

  Future<List<LessonUnit>> _incrementLessonForSection(
    List<LessonUnit> currentLessons, {
    required McqSection section,
    required String unitId,
    required int increment,
  }) async {
    final updated = List<LessonUnit>.from(currentLessons);
    final idx = updated.indexWhere(
      (u) => u.id == unitId || (u.isUnlocked && !u.isCompleted && u.section == section),
    );
    if (idx >= 0 && updated[idx].isUnlocked) {
      final target = updated[idx];
      if (target.isCompleted) {
        return LessonUnit.resolveUnlockStates(updated);
      }
      final nextProgress = (target.progress + increment).clamp(0, 100);
      final modified = target.copyWith(
        progress: nextProgress,
        status: nextProgress >= 100 ? LessonStatus.completed : LessonStatus.unlocked,
        completedAt:
            nextProgress >= 100 ? DateTime.now().toUtc() : target.completedAt,
      );
      updated[idx] = modified;
      await _homeRepo.saveLessonProgress(uid: uid, unit: modified);
      return LessonUnit.resolveUnlockStates(updated);
    }
    return LessonUnit.resolveUnlockStates(updated);
  }
}

final homeDashboardProvider =
    StateNotifierProvider<HomeController, AsyncValue<HomeDashboardData>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull?.user;
  return HomeController(
    ref: ref,
    uid: user?.uid ?? '',
    initialStreak: user?.streak ?? 0,
    userLevel: user?.level ?? 'Unplaced',
    dailyMinutes: user?.dailyMinutes ?? 30,
  );
});
