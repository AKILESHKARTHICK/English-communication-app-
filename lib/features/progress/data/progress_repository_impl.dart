import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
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
        .order('created_at', ascending: true)
        .limit(20);
    final attemptsRows = await client
        .from('speech_attempts')
        .select()
        .eq('uid', uid)
        .order('created_at', ascending: true)
        .limit(30);

    if (progressRow == null && testsRows.isEmpty && attemptsRows.isEmpty) {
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
        'lessonsCompleted': progressRow['lessons_completed'],
      },
    };
    final normalizedTests = testsRows
        .map(
          (row) => <String, dynamic>{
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
    final testsSnap = await db
        .collection('tests')
        .where('uid', isEqualTo: uid)
        .orderBy('createdAt', descending: false)
        .limit(20)
        .get();
    final attemptsSnap = await db
        .collection('speechAttempts')
        .where('uid', isEqualTo: uid)
        .orderBy('createdAt', descending: false)
        .limit(30)
        .get();

    if (!progressDoc.exists &&
        testsSnap.docs.isEmpty &&
        attemptsSnap.docs.isEmpty) {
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
      testMaps: testsSnap.docs.map((d) => d.data()).toList(growable: false),
      attemptMaps: attemptsSnap.docs.map((d) => d.data()).toList(growable: false),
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
      calendarDays: _calendarForStreak(safeStreak),
      badges: _badgesForStreak(safeStreak),
      nextWeekFocus:
          'Complete a speaking exercise or quiz to receive personalized focus recommendations.',
    );
  }

  ProgressReportData _aggregateReportData({
    required String studentName,
    required String level,
    required int fallbackStreak,
    required Map<String, dynamic> progressMap,
    required List<Map<String, dynamic>> testMaps,
    required List<Map<String, dynamic>> attemptMaps,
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

    var listeningSum = 0;
    var listeningCount = 0;
    final testTrend = <ScoreTrendPoint>[];
    for (var i = 0; i < testMaps.length; i++) {
      final data = testMaps[i];
      final score = (data['score'] as num?)?.toDouble() ?? 0;
      final total = (data['totalMarks'] as num?)?.toDouble() ?? 0;
      if (total > 0) {
        final pct = ((score / total) * 100).roundToDouble();
        testTrend.add(ScoreTrendPoint(label: 'T${i + 1}', score: pct));
        final dt = _parseDate(data['createdAt']);
        if (dt != null) {
          monthlyBuckets.putIfAbsent(dt.month, () => <double>[]).add(pct);
        }
      }
      final sections = data['sectionScores'] as Map<String, dynamic>?;
      final listening = sections?['listening'] as Map<String, dynamic>?;
      if (listening != null) {
        final earned = (listening['earned'] as num?)?.toDouble() ?? 0;
        final lTotal = (listening['total'] as num?)?.toDouble() ?? 0;
        if (lTotal > 0) {
          listeningSum += ((earned / lTotal) * 100).round();
          listeningCount += 1;
        }
      }
    }

    final speakingMinutesTotal =
        (progressMap['speakingMinutes'] as num?)?.toInt() ??
            (speakingSeconds > 0 ? (speakingSeconds / 60).ceil() : 0);

    final lessonsCompleted =
        (progressMap['lessonsCompleted'] as num?)?.toInt() ?? testMaps.length;

    final currentStreak = (progressMap['streak'] as num?)?.toInt() ??
        (fallbackStreak < 0 ? 0 : fallbackStreak);

    final skillAreas = <SkillAreaMetric>[
      if (attemptCount > 0) ...[
        SkillAreaMetric(
          label: 'Pronunciation',
          percent: pronSum ~/ attemptCount,
        ),
        SkillAreaMetric(
          label: 'Fluency',
          percent: fluencySum ~/ attemptCount,
        ),
        SkillAreaMetric(
          label: 'Grammar',
          percent: grammarSum ~/ attemptCount,
        ),
        SkillAreaMetric(
          label: 'Vocabulary',
          percent: vocabSum ~/ attemptCount,
        ),
      ],
      if (listeningCount > 0)
        SkillAreaMetric(
          label: 'Listening',
          percent: listeningSum ~/ listeningCount,
        ),
    ];

    final sortedWords = wordFreq.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topWords = sortedWords.take(5).map((e) => e.key).toList();

    final weeklyTrend = speechTrend.isNotEmpty ? speechTrend : testTrend;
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
      calendarDays: _calendarForStreak(currentStreak),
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

  static List<StreakCalendarDay> _calendarForStreak(int streak) {
    final activeCount = streak.clamp(0, 14);
    final inactivePrefix = 14 - activeCount;
    return List<StreakCalendarDay>.generate(14, (index) {
      return StreakCalendarDay(
        dayNumber: index + 1,
        isActive: index >= inactivePrefix,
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
      return 'Complete a speaking exercise or quiz to receive personalized focus recommendations.';
    }
    final sorted = List<SkillAreaMetric>.from(skills)
      ..sort((a, b) => a.percent.compareTo(b.percent));
    final weakest = sorted.take(2).map((s) => s.label.toLowerCase()).toList();
    if (weakest.length >= 2) {
      return 'Practice ${weakest[0]} drills and 10 minutes of daily ${weakest[1]} to boost your overall score.';
    }
    return 'Practice ${weakest.first} drills to boost your overall score.';
  }
}
