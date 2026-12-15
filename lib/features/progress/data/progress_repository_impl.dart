import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../../core/utils/server_clock.dart';
import '../../home/domain/daily_plan_generator.dart';
import '../../test/domain/mcq_question.dart';
import '../domain/progress_models.dart';
import '../domain/progress_repository.dart';

/// Reads student progress strictly from real Supabase (`progress`, `tests`,
/// `speech_attempts`) or Cloud Firestore records. New users with no history
/// receive clean empty metrics (never synthetic/mock values).
class ProgressRepositoryImpl implements ProgressRepository {
  ProgressRepositoryImpl({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  static const List<String> _monthNames = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  void _ensureBackendConfigured() {
    if (!SupabaseBootstrap.isInitialized && !FirebaseBootstrap.isInitialized) {
      throw StateError('No database backend is configured.');
    }
  }

  @override
  Future<ProgressReportData> fetchProgressReport({
    required String uid,
    required String studentName,
    required String level,
    required int fallbackStreak,
  }) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) {
      return _emptyReport(
        studentName: studentName,
        level: level,
        streak: fallbackStreak,
      );
    }

    if (SupabaseBootstrap.isInitialized) {
      return _fetchFromSupabase(
        uid: uid,
        studentName: studentName,
        level: level,
        fallbackStreak: fallbackStreak,
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      return _fetchFromFirestore(
        uid: uid,
        studentName: studentName,
        level: level,
        fallbackStreak: fallbackStreak,
      );
    }

    return _emptyReport(
      studentName: studentName,
      level: level,
      streak: fallbackStreak,
    );
  }

  Future<ProgressReportData> _fetchFromSupabase({
    required String uid,
    required String studentName,
    required String level,
    required int fallbackStreak,
  }) async {
    final client = SupabaseBootstrap.client;

    final progressRow = await client
        .from('progress')
        .select()
        .eq('uid', uid)
        .maybeSingle();
    final testsRows = await client
        .from('tests')
        .select()
        .eq('uid', uid)
        .neq('test_type', 'placement_draft')
        .order('created_at', ascending: true)
        .limit(20);
    final attemptsRows = await client
        .from('speech_attempts')
        .select()
        .eq('uid', uid)
        .order('created_at', ascending: true)
        .limit(30);

    var completedLessonsCount = 0;
    try {
      final lessonRows = await client
          .from('user_lesson_progress')
          .select('status, progress')
          .eq('uid', uid);
      for (final row in lessonRows) {
        final status = (row['status'] as String?) ?? '';
        final prog = (row['progress'] as num?)?.toInt() ?? 0;
        if (status == 'completed' || prog >= 100) {
          completedLessonsCount += 1;
        }
      }
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST205') rethrow;
    }

    final completedPlanDates = <String>{};
    try {
      final planRows = await client
          .from('daily_plans')
          .select('date, is_completed')
          .eq('uid', uid)
          .eq('is_completed', true);
      for (final row in planRows) {
        final d = (row['date'] as String?)?.trim() ?? '';
        if (d.isNotEmpty) {
          completedPlanDates.add(d);
        }
      }
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST205') rethrow;
    }

    if (progressRow == null &&
        testsRows.isEmpty &&
        attemptsRows.isEmpty &&
        completedLessonsCount == 0 &&
        completedPlanDates.isEmpty) {
      return _emptyReport(
        studentName: studentName,
        level: level,
        streak: fallbackStreak,
      );
    }

    final normalizedProgress = <String, dynamic>{
      if (progressRow != null) ...{
        'streak': progressRow['streak'],
        'speakingMinutes': progressRow['speaking_minutes'],
      },
    };
    final normalizedTests = testsRows
        .map(
          (row) => <String, dynamic>{
            'testType': row['test_type'],
            'score': row['score'],
            'totalMarks': row['total_marks'],
            'sectionScores': row['section_scores'],
            'createdAt': row['created_at'],
          },
        )
        .toList(growable: false);
    final normalizedAttempts = attemptsRows
        .map(
          (row) => <String, dynamic>{
            'durationSeconds': row['duration_seconds'],
            'overallScore': row['overall_score'],
            'scores': row['scores'],
            'flaggedWords': row['flagged_words'],
            'createdAt': row['created_at'],
          },
        )
        .toList(growable: false);

    return _aggregateReportData(
      studentName: studentName,
      level: level,
      fallbackStreak: fallbackStreak,
      progressMap: normalizedProgress,
      testMaps: normalizedTests,
      attemptMaps: normalizedAttempts,
      completedLessonsCount: completedLessonsCount,
      completedPlanDateKeys: completedPlanDates,
    );
  }

  Future<ProgressReportData> _fetchFromFirestore({
    required String uid,
    required String studentName,
    required String level,
    required int fallbackStreak,
  }) async {
    final db = _firestore ?? FirebaseFirestore.instance;

    final progressDoc = await db.collection('progress').doc(uid).get();
    final lessonProgressSnap =
        await db.collection('progress').doc(uid).collection('lessons').get();
    var completedLessonsCount = 0;
    for (final doc in lessonProgressSnap.docs) {
      final data = doc.data();
      final status = (data['status'] as String?) ?? '';
      final prog = (data['progress'] as num?)?.toInt() ?? 0;
      if (status == 'completed' || prog >= 100) {
        completedLessonsCount += 1;
      }
    }

    // Query without `.orderBy('createdAt')` so no composite Firestore index is required.
    final testsSnap =
        await db.collection('tests').where('uid', isEqualTo: uid).get();
    final sortedTestMaps = testsSnap.docs
        .map((d) => d.data())
        .where((d) => d['testType'] != 'placement_draft')
        .toList()
      ..sort((a, b) {
        final da =
            _parseDate(a['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dbDate =
            _parseDate(b['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return da.compareTo(dbDate);
      });

    final attemptsSnap = await db
        .collection('speechAttempts')
        .where('uid', isEqualTo: uid)
        .get();
    final sortedAttemptMaps = attemptsSnap.docs.map((d) => d.data()).toList()
      ..sort((a, b) {
        final da =
            _parseDate(a['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dbDate =
            _parseDate(b['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return da.compareTo(dbDate);
      });

    final plansSnap =
        await db.collection('dailyPlans').where('uid', isEqualTo: uid).get();
    final completedPlanDates = <String>{};
    for (final doc in plansSnap.docs) {
      final data = doc.data();
      if (data['isCompleted'] == true) {
        final rawDate = (data['date'] as String?)?.trim() ?? '';
        if (rawDate.isNotEmpty) {
          completedPlanDates.add(rawDate);
        }
      }
    }

    if (!progressDoc.exists &&
        sortedTestMaps.isEmpty &&
        sortedAttemptMaps.isEmpty &&
        completedLessonsCount == 0 &&
        completedPlanDates.isEmpty) {
      return _emptyReport(
        studentName: studentName,
        level: level,
        streak: fallbackStreak,
      );
    }

    return _aggregateReportData(
      studentName: studentName,
      level: level,
      fallbackStreak: fallbackStreak,
      progressMap: progressDoc.data() ?? const <String, dynamic>{},
      testMaps: sortedTestMaps,
      attemptMaps: sortedAttemptMaps,
      completedLessonsCount: completedLessonsCount,
      completedPlanDateKeys: completedPlanDates,
    );
  }

  ProgressReportData _emptyReport({
    required String studentName,
    required String level,
    required int streak,
  }) {
    final safeStreak = streak < 0 ? 0 : streak;
    return ProgressReportData(
      studentName: studentName,
      level: level,
      weeklyTrend: const <ScoreTrendPoint>[],
      monthlyTrend: const <ScoreTrendPoint>[],
      speakingMinutesTotal: 0,
      lessonsCompleted: 0,
      currentStreakDays: safeStreak,
      skillAreas: const <SkillAreaMetric>[],
      mispronouncedWords: const <String>[],
      calendarDays: _calendarForCompletedDates(const <String>{}),
      badges: _badgesForStreak(safeStreak),
      nextWeekFocus: 'Complete more practice to get your weekly focus.',
    );
  }

  @visibleForTesting
  static ProgressReportData aggregateForTest({
    required String studentName,
    required String level,
    required int fallbackStreak,
    required Map<String, dynamic> progressMap,
    required List<Map<String, dynamic>> testMaps,
    required List<Map<String, dynamic>> attemptMaps,
    int completedLessonsCount = 0,
    Set<String> completedPlanDateKeys = const <String>{},
    DateTime? todayIst,
  }) {
    return _aggregateReportData(
      studentName: studentName,
      level: level,
      fallbackStreak: fallbackStreak,
      progressMap: progressMap,
      testMaps: testMaps,
      attemptMaps: attemptMaps,
      completedLessonsCount: completedLessonsCount,
      completedPlanDateKeys: completedPlanDateKeys,
      todayIst: todayIst,
    );
  }

  static ProgressReportData _aggregateReportData({
    required String studentName,
    required String level,
    required int fallbackStreak,
    required Map<String, dynamic> progressMap,
    required List<Map<String, dynamic>> testMaps,
    required List<Map<String, dynamic>> attemptMaps,
    required int completedLessonsCount,
    required Set<String> completedPlanDateKeys,
    DateTime? todayIst,
  }) {
    var speakingSeconds = 0;
    final wordFreq = <String, int>{};
    final speechTrend = <ScoreTrendPoint>[];
    final monthlyBuckets = <int, List<double>>{};
    var pronSum = 0;
    var fluencySum = 0;
    var grammarSum = 0;
    var vocabSum = 0;
    var attemptCount = 0;

    for (var i = 0; i < attemptMaps.length; i++) {
      final data = attemptMaps[i];
      speakingSeconds += (data['durationSeconds'] as num?)?.toInt() ?? 0;
      final overall = (data['overallScore'] as num?)?.toDouble();
      if (overall != null) {
        speechTrend.add(ScoreTrendPoint(label: 'S${i + 1}', score: overall));
        final dt = _parseDate(data['createdAt']);
        if (dt != null) {
          monthlyBuckets.putIfAbsent(dt.month, () => <double>[]).add(overall);
        }
      }
      final scores = data['scores'] as Map<String, dynamic>?;
      if (scores != null) {
        pronSum += (scores['pronunciation'] as num?)?.toInt() ?? 0;
        fluencySum += (scores['fluency'] as num?)?.toInt() ?? 0;
        grammarSum += (scores['grammar'] as num?)?.toInt() ?? 0;
        vocabSum += (scores['vocabulary'] as num?)?.toInt() ?? 0;
        attemptCount += 1;
      }
      final flagged = data['flaggedWords'] as List<dynamic>? ?? const [];
      for (final raw in flagged) {
        final w = raw.toString().trim().toLowerCase();
        if (w.isNotEmpty) {
          wordFreq[w] = (wordFreq[w] ?? 0) + 1;
        }
      }
    }

    final sectionEarned = <McqSection, int>{};
    final sectionTotal = <McqSection, int>{};
    final testTrend = <ScoreTrendPoint>[];
    for (var i = 0; i < testMaps.length; i++) {
      final data = testMaps[i];
      final score = (data['score'] as num?)?.toDouble() ?? 0;
      final total = (data['totalMarks'] as num?)?.toDouble() ?? 0;
      final dt = _parseDate(data['createdAt']);
      if (total > 0) {
        final pct = ((score / total) * 100).roundToDouble();
        final dateLabel = dt != null
            ? '\n${_monthNames[dt.month - 1]} ${dt.day}'
            : '';
        final isPlacement = data['testType'] == 'placement' || i == 0;
        final isDaily = data['testType'] == 'daily_test';
        final pointLabel = isPlacement
            ? 'Placement test$dateLabel'
            : isDaily
                ? 'Daily$dateLabel'
                : 'Quiz $i$dateLabel';
        testTrend.add(ScoreTrendPoint(label: pointLabel, score: pct));
        if (dt != null) {
          monthlyBuckets.putIfAbsent(dt.month, () => <double>[]).add(pct);
        }
      }
      final rawSections = data['sectionScores'];
      if (rawSections is Map) {
        for (final sec in McqSection.values) {
          final entry = rawSections[sec.key];
          if (entry is Map) {
            final earned = (entry['earned'] as num?)?.toInt() ?? 0;
            final sTotal = (entry['total'] as num?)?.toInt() ?? 0;
            if (sTotal > 0) {
              sectionEarned[sec] = (sectionEarned[sec] ?? 0) + earned;
              sectionTotal[sec] = (sectionTotal[sec] ?? 0) + sTotal;
            }
          }
        }
      }
    }

    final speakingMinutesTotal =
        (progressMap['speakingMinutes'] as num?)?.toInt() ??
            (speakingSeconds > 0 ? (speakingSeconds / 60).ceil() : 0);

    // Count ONLY completed lesson progress records; placement tests never count.
    final lessonsCompleted = completedLessonsCount;

    final currentStreak = (progressMap['streak'] as num?)?.toInt() ??
        (fallbackStreak < 0 ? 0 : fallbackStreak);

    int? testSectionPercent(McqSection sec) {
      final total = sectionTotal[sec] ?? 0;
      if (total <= 0) return null;
      return (((sectionEarned[sec] ?? 0) / total) * 100).round();
    }

    int blendMetric(int? placementPct, int? attemptSum) {
      if (attemptCount > 0 && attemptSum != null) {
        final attemptAvg = attemptSum ~/ attemptCount;
        if (placementPct != null) {
          return ((placementPct + attemptAvg) / 2).round();
        }
        return attemptAvg;
      }
      return placementPct ?? 0;
    }

    const displayOrder = <McqSection>[
      McqSection.pronunciation,
      McqSection.speaking,
      McqSection.grammar,
      McqSection.vocabulary,
      McqSection.listening,
    ];
    final skillAreas = <SkillAreaMetric>[];
    for (final sec in displayOrder) {
      final testPct = testSectionPercent(sec);
      final int? attemptSum;
      switch (sec) {
        case McqSection.pronunciation:
          attemptSum = attemptCount > 0 ? pronSum : null;
        case McqSection.speaking:
          attemptSum = attemptCount > 0 ? fluencySum : null;
        case McqSection.grammar:
          attemptSum = attemptCount > 0 ? grammarSum : null;
        case McqSection.vocabulary:
          attemptSum = attemptCount > 0 ? vocabSum : null;
        case McqSection.listening:
          attemptSum = null;
      }
      if (testPct != null || attemptSum != null) {
        skillAreas.add(
          SkillAreaMetric(
            label: sec.label,
            percent: blendMetric(testPct, attemptSum),
          ),
        );
      }
    }

    final sortedWords = wordFreq.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topWords = sortedWords.take(5).map((e) => e.key).toList();

    final combinedWeekly = <ScoreTrendPoint>[...testTrend, ...speechTrend];
    final weeklyTrend = combinedWeekly.length > 8
        ? combinedWeekly.sublist(combinedWeekly.length - 8)
        : combinedWeekly;
    final monthlyTrend = monthlyBuckets.entries.map((entry) {
      final avg = entry.value.reduce((a, b) => a + b) / entry.value.length;
      return ScoreTrendPoint(
        label: _monthNames[(entry.key - 1).clamp(0, 11)],
        score: avg.roundToDouble(),
      );
    }).toList();

    return ProgressReportData(
      studentName: studentName,
      level: level,
      weeklyTrend: weeklyTrend,
      monthlyTrend: monthlyTrend,
      speakingMinutesTotal: speakingMinutesTotal,
      lessonsCompleted: lessonsCompleted,
      currentStreakDays: currentStreak,
      skillAreas: skillAreas,
      mispronouncedWords: topWords,
      calendarDays: _calendarForCompletedDates(
        completedPlanDateKeys,
        todayIst: todayIst,
      ),
      badges: _badgesForStreak(currentStreak),
      nextWeekFocus: _buildNextWeekFocus(skillAreas),
    );
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    try {
      return (raw as dynamic).toDate() as DateTime;
    } catch (_) {
      return null;
    }
  }

  static List<StreakCalendarDay> _calendarForCompletedDates(
    Set<String> completedPlanDateKeys, {
    DateTime? todayIst,
  }) {
    final anchor = todayIst ?? ServerClock.toAsiaKolkata(DateTime.now().toUtc());
    final anchorDay = DateTime(anchor.year, anchor.month, anchor.day);
    return List<StreakCalendarDay>.generate(14, (index) {
      final day = anchorDay.subtract(Duration(days: 13 - index));
      final dateKey = DailyPlanGenerator.formatDateKey(day);
      return StreakCalendarDay(
        dayNumber: day.day,
        isActive: completedPlanDateKeys.contains(dateKey),
        isToday: index == 13,
      );
    });
  }

  static List<ProgressBadge> _badgesForStreak(int streak) {
    return <ProgressBadge>[
      ProgressBadge(id: 'streak_7', label: '7-day', isEarned: streak >= 7),
      ProgressBadge(id: 'streak_30', label: '30-day', isEarned: streak >= 30),
    ];
  }

  static String _buildNextWeekFocus(List<SkillAreaMetric> skills) {
    if (skills.isEmpty) {
      return 'Complete more practice to get your weekly focus.';
    }
    final sorted = List<SkillAreaMetric>.from(skills)
      ..sort((a, b) => a.percent.compareTo(b.percent));
    final lowest = sorted.first;
    if (sorted.length >= 2) {
      final secondLowest = sorted[1];
      return 'Practice ${lowest.label.toLowerCase()} (${lowest.percent}%) drills first and 10 minutes of daily ${secondLowest.label.toLowerCase()} (${secondLowest.percent}%) to boost your overall score.';
    }
    return 'Practice ${lowest.label.toLowerCase()} (${lowest.percent}%) drills to boost your overall score.';
  }
}
