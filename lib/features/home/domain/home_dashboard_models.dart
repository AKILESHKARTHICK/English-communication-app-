import '../../../core/utils/server_clock.dart';
import '../../test/domain/mcq_question.dart';
import '../../test/domain/mcq_test_result.dart';

/// Completion status of a student's lesson unit.
enum LessonStatus {
  locked,
  unlocked,
  completed;

  static LessonStatus fromString(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'completed':
        return LessonStatus.completed;
      case 'unlocked':
        return LessonStatus.unlocked;
      case 'locked':
        return LessonStatus.locked;
      default:
        return LessonStatus.locked;
    }
  }
}

/// A single item inside Today's personalized daily plan.
class DailyPlanTask {
  const DailyPlanTask({
    required this.id,
    required this.section,
    required this.title,
    required this.minutes,
    required this.isCompleted,
    required this.lessonUnitId,
    this.isChallenge = false,
  });

  final String id;
  final McqSection section;
  final String title;
  final int minutes;
  final bool isCompleted;
  final String lessonUnitId;
  final bool isChallenge;

  DailyPlanTask copyWith({
    String? id,
    McqSection? section,
    String? title,
    int? minutes,
    bool? isCompleted,
    String? lessonUnitId,
    bool? isChallenge,
  }) {
    return DailyPlanTask(
      id: id ?? this.id,
      section: section ?? this.section,
      title: title ?? this.title,
      minutes: minutes ?? this.minutes,
      isCompleted: isCompleted ?? this.isCompleted,
      lessonUnitId: lessonUnitId ?? this.lessonUnitId,
      isChallenge: isChallenge ?? this.isChallenge,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'section': section.key,
      'title': title,
      'minutes': minutes,
      'isCompleted': isCompleted,
      'lessonUnitId': lessonUnitId,
      if (isChallenge) 'isChallenge': true,
    };
  }

  factory DailyPlanTask.fromMap(Map<String, dynamic> map) {
    final section =
        McqSection.fromKey((map['section'] as String?) ?? 'grammar');
    return DailyPlanTask(
      id: (map['id'] as String?) ?? section.key,
      section: section,
      title: (map['title'] as String?) ?? section.label,
      minutes: (map['minutes'] as num?)?.toInt() ?? 5,
      isCompleted: (map['isCompleted'] as bool?) ?? false,
      lessonUnitId:
          (map['lessonUnitId'] as String?) ?? 'unit_${section.key}',
      isChallenge: (map['isChallenge'] as bool?) ?? false,
    );
  }
}

/// Personalized daily training plan stored in `dailyPlans/{uid}_{yyyy-MM-dd}`.
class DailyPlan {
  const DailyPlan({
    required this.uid,
    required this.dateKey,
    required this.totalMinutes,
    required this.tasks,
  });

  final String uid;
  final String dateKey;
  final int totalMinutes;
  final List<DailyPlanTask> tasks;

  int get completedMinutes => tasks
      .where((t) => t.isCompleted)
      .fold<int>(0, (sum, t) => sum + t.minutes);

  int get completedTaskCount => tasks.where((t) => t.isCompleted).length;

  bool get isFullyCompleted =>
      tasks.isNotEmpty && tasks.every((t) => t.isCompleted);

  /// Progress fraction `[0.0, 1.0]` weighted by minutes (or task count fallback).
  double get progressRatio {
    if (tasks.isEmpty) return 0;
    if (totalMinutes <= 0) {
      return completedTaskCount / tasks.length;
    }
    return (completedMinutes / totalMinutes).clamp(0.0, 1.0);
  }

  int get progressPercent => (progressRatio * 100).round();

  /// Returns the first incomplete task for the primary Continue button.
  DailyPlanTask? get nextPendingTask {
    for (final task in tasks) {
      if (!task.isCompleted) return task;
    }
    return null;
  }

  DailyPlan copyWith({
    String? uid,
    String? dateKey,
    int? totalMinutes,
    List<DailyPlanTask>? tasks,
  }) {
    return DailyPlan(
      uid: uid ?? this.uid,
      dateKey: dateKey ?? this.dateKey,
      totalMinutes: totalMinutes ?? this.totalMinutes,
      tasks: tasks ?? this.tasks,
    );
  }

  Map<String, dynamic> toFirestore({Object? updatedAt}) {
    return <String, dynamic>{
      'uid': uid,
      'date': dateKey,
      'totalMinutes': totalMinutes,
      'completedMinutes': completedMinutes,
      'isCompleted': isFullyCompleted,
      'tasks': tasks.map((t) => t.toMap()).toList(),
      'updatedAt': updatedAt ?? DateTime.now().toIso8601String(),
    };
  }

  factory DailyPlan.fromMap(Map<String, dynamic> map) {
    final rawTasks = map['tasks'] as List<dynamic>? ?? const <dynamic>[];
    return DailyPlan(
      uid: (map['uid'] as String?) ?? '',
      dateKey: (map['date'] as String?) ?? '',
      totalMinutes: (map['totalMinutes'] as num?)?.toInt() ?? 30,
      tasks: rawTasks
          .map((item) => DailyPlanTask.fromMap(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Lesson unit card model with persistent status (`locked`/`unlocked`/`completed`),
/// quiz score, completion timestamp, and sequential unlock resolution.
class LessonUnit {
  const LessonUnit({
    required this.id,
    required this.title,
    required this.section,
    required this.progress,
    required this.isUnlocked,
    required this.orderIndex,
    this.status,
    this.score,
    this.completedAt,
    this.targetLevel = 'All',
    this.lessonDate,
  });

  /// Minimum progress required on unit `i - 1` to unlock unit `i`.
  static const int unlockThreshold = 50;

  /// Minimum quiz percentage required to pass and unlock the next lesson.
  static const int quizPassPercentage = 60;

  final String id;
  final String title;
  final McqSection section;

  /// Completion percentage `[0, 100]`.
  final int progress;
  final bool isUnlocked;
  final int orderIndex;
  final LessonStatus? status;
  final int? score;
  final DateTime? completedAt;
  final String targetLevel;
  final String? lessonDate;

  bool get isCompleted =>
      status == LessonStatus.completed || progress >= 100;

  LessonStatus get resolvedStatus {
    if (isCompleted) return LessonStatus.completed;
    if (status != null) return status!;
    return isUnlocked ? LessonStatus.unlocked : LessonStatus.locked;
  }

  LessonUnit copyWith({
    String? id,
    String? title,
    McqSection? section,
    int? progress,
    bool? isUnlocked,
    int? orderIndex,
    LessonStatus? status,
    int? score,
    DateTime? completedAt,
    String? targetLevel,
    String? lessonDate,
  }) {
    return LessonUnit(
      id: id ?? this.id,
      title: title ?? this.title,
      section: section ?? this.section,
      progress: progress ?? this.progress,
      isUnlocked: isUnlocked ?? this.isUnlocked,
      orderIndex: orderIndex ?? this.orderIndex,
      status: status ?? this.status,
      score: score ?? this.score,
      completedAt: completedAt ?? this.completedAt,
      targetLevel: targetLevel ?? this.targetLevel,
      lessonDate: lessonDate ?? this.lessonDate,
    );
  }

  /// Recomputes sequential `isUnlocked` and [LessonStatus] flags so unit `i`
  /// unlocks only after unit `i - 1` reaches [unlockThreshold] (`progress >= 50`)
  /// or is marked [LessonStatus.completed].
  static List<LessonUnit> resolveUnlockStates(List<LessonUnit> units) {
    final sorted = List<LessonUnit>.from(units)
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));

    final resolved = <LessonUnit>[];
    for (var i = 0; i < sorted.length; i++) {
      final current = sorted[i];
      final alreadyCompleted =
          current.status == LessonStatus.completed || current.progress >= 100;
      final explicitlyUnlocked = current.status == LessonStatus.unlocked;
      final prevAllowsUnlock = i > 0 &&
          resolved[i - 1].isUnlocked &&
          (resolved[i - 1].isCompleted ||
              resolved[i - 1].progress >= unlockThreshold);
      final unlocked =
          i == 0 || alreadyCompleted || explicitlyUnlocked || prevAllowsUnlock;

      final resolvedStatus = alreadyCompleted
          ? LessonStatus.completed
          : (unlocked ? LessonStatus.unlocked : LessonStatus.locked);

      resolved.add(
        current.copyWith(
          isUnlocked: unlocked,
          progress: alreadyCompleted ? 100 : current.progress,
          status: resolvedStatus,
        ),
      );
    }
    return resolved;
  }
}

/// Builds a personalized learning path from the student's placement level and
/// weakest sections, preserving within-section order and resolving locks.
abstract final class LessonPathBuilder {
  /// Removes lessons that were completed on an earlier calendar day (IST)
  /// so finished lessons stay visible today and disappear on the next day.
  static List<LessonUnit> hidePriorDayCompleted(
    List<LessonUnit> lessons,
    String todayIstKey,
  ) {
    return lessons.where((unit) {
      if (!unit.isCompleted) return true;
      if (unit.completedAt != null) {
        final completedIstKey = ServerClock.formatIstDateKey(
          unit.completedAt!.toUtc(),
        );
        return completedIstKey.compareTo(todayIstKey) >= 0;
      }
      final dateTag = unit.lessonDate?.trim();
      if (dateTag != null && dateTag.isNotEmpty) {
        return dateTag.compareTo(todayIstKey) >= 0;
      }
      return true;
    }).toList(growable: false);
  }

  static List<LessonUnit> buildPath({
    required List<LessonUnit> lessons,
    String? userLevel,
    List<SectionScore>? sectionScores,
  }) {
    if (lessons.isEmpty) return const <LessonUnit>[];

    final weaknessRank = _sectionWeaknessOrder(sectionScores);
    final normalizedLevel = (userLevel ?? '').trim().toLowerCase();

    final sorted = List<LessonUnit>.from(lessons);
    sorted.sort((a, b) {
      // Completed lessons retain natural flow first; uncompleted prioritize
      // level match and weakest sections from the placement test.
      final aLevelMatch = _matchesLevel(a.targetLevel, normalizedLevel);
      final bLevelMatch = _matchesLevel(b.targetLevel, normalizedLevel);
      if (aLevelMatch != bLevelMatch) {
        return aLevelMatch ? -1 : 1;
      }

      if (weaknessRank.isNotEmpty) {
        final rankA = weaknessRank[a.section] ?? 99;
        final rankB = weaknessRank[b.section] ?? 99;
        if (rankA != rankB) return rankA.compareTo(rankB);
      }

      return a.orderIndex.compareTo(b.orderIndex);
    });

    final reindexed = <LessonUnit>[
      for (var i = 0; i < sorted.length; i++)
        sorted[i].copyWith(orderIndex: i),
    ];

    return LessonUnit.resolveUnlockStates(reindexed);
  }

  static bool _matchesLevel(String lessonLevel, String normalizedUserLevel) {
    if (normalizedUserLevel.isEmpty || normalizedUserLevel == 'unplaced') {
      return true;
    }
    final normalizedLesson = lessonLevel.trim().toLowerCase();
    return normalizedLesson.isEmpty ||
        normalizedLesson == 'all' ||
        normalizedLesson == normalizedUserLevel;
  }

  static Map<McqSection, int> _sectionWeaknessOrder(
    List<SectionScore>? sectionScores,
  ) {
    if (sectionScores == null || sectionScores.isEmpty) {
      return const <McqSection, int>{};
    }
    final ratios = <McqSection, double>{};
    for (final s in sectionScores) {
      ratios[s.section] =
          s.totalMarks <= 0 ? 0.0 : (s.earnedMarks / s.totalMarks);
    }
    final ordered = List<McqSection>.from(McqSection.values)
      ..sort((a, b) {
        final cmp = (ratios[a] ?? 1.0).compareTo(ratios[b] ?? 1.0);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });
    return <McqSection, int>{
      for (var i = 0; i < ordered.length; i++) ordered[i]: i,
    };
  }
}

/// Daily tough speaking challenge item loaded from `daily_challenges`.
class DailyChallenge {
  const DailyChallenge({
    required this.id,
    required this.prompt,
    this.instruction = '',
    required this.isCompleted,
  });

  final String id;
  final String prompt;
  final String instruction;
  final bool isCompleted;

  DailyChallenge copyWith({bool? isCompleted}) {
    return DailyChallenge(
      id: id,
      prompt: prompt,
      instruction: instruction,
      isCompleted: isCompleted ?? this.isCompleted,
    );
  }
}

/// Preview row for the Pronounce and Compare weekly leaderboard.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.name,
    required this.points,
  });

  final int rank;
  final String name;
  final int points;
}

/// Aggregate state rendered on the Home dashboard.
class HomeDashboardData {
  const HomeDashboardData({
    required this.plan,
    required this.lessons,
    required this.challenge,
    required this.leaderboard,
    required this.userRank,
    required this.streak,
    required this.lastStreakDate,
  });

  final DailyPlan plan;
  final List<LessonUnit> lessons;
  final DailyChallenge? challenge;
  final List<LeaderboardEntry> leaderboard;
  final int? userRank;
  final int streak;
  final DateTime? lastStreakDate;

  HomeDashboardData copyWith({
    DailyPlan? plan,
    List<LessonUnit>? lessons,
    DailyChallenge? challenge,
    List<LeaderboardEntry>? leaderboard,
    int? userRank,
    int? streak,
    DateTime? lastStreakDate,
  }) {
    return HomeDashboardData(
      plan: plan ?? this.plan,
      lessons: lessons ?? this.lessons,
      challenge: challenge ?? this.challenge,
      leaderboard: leaderboard ?? this.leaderboard,
      userRank: userRank ?? this.userRank,
      streak: streak ?? this.streak,
      lastStreakDate: lastStreakDate ?? this.lastStreakDate,
    );
  }
}
