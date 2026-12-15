import '../../test/domain/mcq_question.dart';
import '../../test/domain/mcq_test_result.dart';
import 'home_dashboard_models.dart';

/// Generates a personalized daily plan (default 30 min) picking the next
/// uncompleted lessons from the student's learning path plus the daily tough
/// challenge.
abstract final class DailyPlanGenerator {
  static const List<int> _defaultMinuteSlots = [10, 10, 5, 5];

  static List<int> _slotsForMinutes(int totalMinutes, int count) {
    if (count <= 0) return const <int>[];
    if (count == 4) {
      if (totalMinutes <= 15) return const [5, 4, 3, 3];
      if (totalMinutes >= 45) return const [15, 15, 10, 5];
      if (totalMinutes == 30) return _defaultMinuteSlots;
    }
    if (count == 3) {
      if (totalMinutes == 25) return const [10, 10, 5];
      if (totalMinutes == 30) return const [12, 10, 8];
      if (totalMinutes == 15) return const [6, 5, 4];
      if (totalMinutes == 45) return const [20, 15, 10];
    }
    if (count == 2) {
      final first = (totalMinutes * 0.6).round();
      return <int>[first, (totalMinutes - first).clamp(1, totalMinutes)];
    }
    if (count == 1) {
      return <int>[totalMinutes];
    }

    // Proportional fallback guaranteeing the sum matches totalMinutes exactly.
    final base = totalMinutes ~/ count;
    final rem = totalMinutes % count;
    return List<int>.generate(
      count,
      (i) => i < rem ? base + 1 : base,
    );
  }

  /// Formats [date] as `YYYY-MM-DD` for `dailyPlans/{uid}_{yyyy-MM-dd}` keys.
  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Generates today's personalized plan.
  ///
  /// When [lessons] is supplied (real catalog mode):
  /// - Picks ONLY uncompleted lessons (never repeating completed units), ordered
  ///   from weakest section + user level via [LessonPathBuilder].
  /// - Includes [challenge] when present as the final task so the total matches
  ///   [dailyMinutes] (default `30` min).
  /// - If no uncompleted lessons AND no [challenge] exist, returns an empty plan.
  static DailyPlan generate({
    required String uid,
    required DateTime date,
    List<SectionScore>? sectionScores,
    List<LessonUnit>? lessons,
    DailyChallenge? challenge,
    String? userLevel,
    int dailyMinutes = 30,
  }) {
    if (lessons != null) {
      final path = LessonPathBuilder.buildPath(
        lessons: lessons,
        userLevel: userLevel,
        sectionScores: sectionScores,
      );
      final uncompleted = path.where((u) => !u.isCompleted).toList();
      final maxLessonSlots = _lessonSlotBudget(
        dailyMinutes: dailyMinutes,
        hasChallenge: challenge != null,
      );
      final pickedLessons = uncompleted.take(maxLessonSlots).toList();

      final totalTasks = pickedLessons.length + (challenge != null ? 1 : 0);
      if (totalTasks == 0) {
        return DailyPlan(
          uid: uid,
          dateKey: formatDateKey(date),
          totalMinutes: 0,
          tasks: const <DailyPlanTask>[],
        );
      }

      final slots = _allocateMinutesWithChallenge(
        dailyMinutes: dailyMinutes,
        lessonCount: pickedLessons.length,
        hasChallenge: challenge != null,
      );

      final tasks = <DailyPlanTask>[];
      for (var i = 0; i < pickedLessons.length; i++) {
        final unit = pickedLessons[i];
        tasks.add(
          DailyPlanTask(
            id: 'task_${unit.id}',
            section: unit.section,
            title: unit.title,
            minutes: slots[i],
            isCompleted: false,
            lessonUnitId: unit.id,
          ),
        );
      }

      if (challenge != null) {
        tasks.add(
          DailyPlanTask(
            id: 'task_challenge_${challenge.id}',
            section: McqSection.speaking,
            title: "Today's Tough Challenge",
            minutes: slots.last,
            isCompleted: challenge.isCompleted,
            lessonUnitId: challenge.id,
            isChallenge: true,
          ),
        );
      }

      return DailyPlan(
        uid: uid,
        dateKey: formatDateKey(date),
        totalMinutes: tasks.fold<int>(0, (sum, t) => sum + t.minutes),
        tasks: tasks,
      );
    }

    // Legacy fallback used when unit tests invoke generate() without a lesson list.
    final orderedSections = _rankWeakestSections(sectionScores).take(4).toList();
    final slots = _slotsForMinutes(dailyMinutes, orderedSections.length);
    final tasks = <DailyPlanTask>[];

    for (var i = 0; i < orderedSections.length; i++) {
      final section = orderedSections[i];
      tasks.add(
        DailyPlanTask(
          id: 'task_${section.key}',
          section: section,
          title: section.label,
          minutes: slots[i],
          isCompleted: false,
          lessonUnitId: _lessonIdForSection(section),
        ),
      );
    }

    return DailyPlan(
      uid: uid,
      dateKey: formatDateKey(date),
      totalMinutes: slots.fold<int>(0, (a, b) => a + b),
      tasks: tasks,
    );
  }

  static int _lessonSlotBudget({
    required int dailyMinutes,
    required bool hasChallenge,
  }) {
    if (dailyMinutes <= 15) {
      return hasChallenge ? 2 : 3;
    }
    if (dailyMinutes >= 45) {
      return 4;
    }
    return hasChallenge ? 3 : 4;
  }

  static List<int> _allocateMinutesWithChallenge({
    required int dailyMinutes,
    required int lessonCount,
    required bool hasChallenge,
  }) {
    if (!hasChallenge) {
      return _slotsForMinutes(dailyMinutes, lessonCount);
    }
    if (lessonCount == 0) {
      return <int>[dailyMinutes];
    }
    final challengeMinutes = dailyMinutes >= 45
        ? 7
        : (dailyMinutes >= 30 ? 5 : (dailyMinutes >= 15 ? 3 : 2));
    final remaining = (dailyMinutes - challengeMinutes).clamp(lessonCount, dailyMinutes);
    final lessonSlots = _slotsForMinutes(remaining, lessonCount);
    return <int>[...lessonSlots, challengeMinutes];
  }

  /// Returns all 5 [McqSection]s ordered from weakest accuracy to strongest.
  static List<McqSection> _rankWeakestSections(
    List<SectionScore>? sectionScores,
  ) {
    if (sectionScores == null || sectionScores.isEmpty) {
      return const [
        McqSection.pronunciation,
        McqSection.speaking,
        McqSection.grammar,
        McqSection.vocabulary,
        McqSection.listening,
      ];
    }

    final accuracyBySection = <McqSection, double>{};
    for (final score in sectionScores) {
      final ratio = score.totalMarks <= 0
          ? 0.0
          : score.earnedMarks / score.totalMarks;
      accuracyBySection[score.section] = ratio;
    }

    final sections = List<McqSection>.from(McqSection.values);
    sections.sort((a, b) {
      final accA = accuracyBySection[a] ?? 1.0;
      final accB = accuracyBySection[b] ?? 1.0;
      final cmp = accA.compareTo(accB);
      if (cmp != 0) return cmp;
      return a.index.compareTo(b.index);
    });
    return sections;
  }

  static String _lessonIdForSection(McqSection section) {
    switch (section) {
      case McqSection.pronunciation:
        return 'unit_pronunciation';
      case McqSection.grammar:
        return 'unit_grammar';
      case McqSection.vocabulary:
        return 'unit_vocabulary';
      case McqSection.listening:
        return 'unit_listening';
      case McqSection.speaking:
        return 'unit_speaking';
    }
  }
}
