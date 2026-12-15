import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../../core/utils/server_clock.dart';
import '../../test/domain/mcq_question.dart';
import '../../test/domain/mcq_test_result.dart';
import '../domain/daily_plan_generator.dart';
import '../domain/home_dashboard_models.dart';
import '../domain/home_repository.dart';
import '../domain/streak_service.dart';

/// Production [HomeRepository] backed by Supabase (or Cloud Firestore).
class HomeRepositoryImpl implements HomeRepository {
  HomeRepositoryImpl({
    FirebaseFirestore? firestore,
    StreakService streakService = const StreakService(),
  })  : _firestore = firestore,
        _streakService = streakService;

  final FirebaseFirestore? _firestore;
  final StreakService _streakService;

  static String _planDocId(String uid, String dateKey) => '${uid}_$dateKey';

  void _ensureBackendConfigured() {
    if (!SupabaseBootstrap.isInitialized && !FirebaseBootstrap.isInitialized) {
      throw StateError('No database backend is configured.');
    }
  }

  static DailyPlan _mergeCompletionIntoGenerated(
    DailyPlan existing,
    DailyPlan generated,
  ) {
    final completedUnitIds = existing.tasks
        .where((t) => t.isCompleted && !t.isChallenge)
        .map((t) => t.lessonUnitId)
        .toSet();
    final completedChallenge =
        existing.tasks.any((t) => t.isCompleted && t.isChallenge);

    return generated.copyWith(
      tasks: generated.tasks
          .map(
            (task) => (task.isChallenge
                    ? completedChallenge
                    : completedUnitIds.contains(task.lessonUnitId))
                ? task.copyWith(isCompleted: true)
                : task,
          )
          .toList(growable: false),
    );
  }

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
    _ensureBackendConfigured();
    final dateKey = DailyPlanGenerator.formatDateKey(date);
    final docId = _planDocId(uid, dateKey);

    if (SupabaseBootstrap.isInitialized && uid.isNotEmpty) {
      final client = SupabaseBootstrap.client;
      final generated = DailyPlanGenerator.generate(
        uid: uid,
        date: date,
        sectionScores: latestTest?.sectionScores,
        lessons: lessons,
        challenge: challenge,
        userLevel: userLevel,
        dailyMinutes: dailyMinutes,
      );
      final existing = await client
          .from('daily_plans')
          .select()
          .eq('id', docId)
          .maybeSingle();
      if (existing != null) {
        final existingPlan = DailyPlan.fromMap(<String, dynamic>{
          'uid': existing['uid'] ?? uid,
          'date': existing['date'] ?? dateKey,
          'totalMinutes': existing['total_minutes'] ?? dailyMinutes,
          'tasks': existing['tasks'] ?? const <dynamic>[],
        });
        if (existingPlan.tasks.isNotEmpty &&
            generated.tasks.isNotEmpty &&
            existingPlan.totalMinutes != generated.totalMinutes) {
          final updated = _mergeCompletionIntoGenerated(existingPlan, generated);
          await saveDailyPlan(updated);
          return updated;
        }
        if (existingPlan.tasks.isNotEmpty || generated.tasks.isEmpty) {
          return existingPlan;
        }
        await saveDailyPlan(generated);
        return generated;
      }

      // Idempotent insert: ignore duplicate if another tab/cron created it concurrently.
      try {
        await client.from('daily_plans').upsert(
          <String, dynamic>{
            'id': docId,
            'uid': generated.uid,
            'date': generated.dateKey,
            'total_minutes': generated.totalMinutes,
            'completed_minutes': generated.completedMinutes,
            'is_completed': generated.isFullyCompleted,
            'tasks': generated.tasks.map((t) => t.toMap()).toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          onConflict: 'id',
          ignoreDuplicates: true,
        );
      } catch (_) {
        // Fallback read below handles concurrent creation.
      }

      final readBack = await client
          .from('daily_plans')
          .select()
          .eq('id', docId)
          .maybeSingle();
      if (readBack != null) {
        return DailyPlan.fromMap(<String, dynamic>{
          'uid': readBack['uid'] ?? uid,
          'date': readBack['date'] ?? dateKey,
          'totalMinutes': readBack['total_minutes'] ?? dailyMinutes,
          'tasks': readBack['tasks'] ?? const <dynamic>[],
        });
      }
      return generated;
    }

    if (FirebaseBootstrap.isInitialized && uid.isNotEmpty) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final docRef = db.collection('dailyPlans').doc(docId);
      return db.runTransaction<DailyPlan>((tx) async {
        final generated = DailyPlanGenerator.generate(
          uid: uid,
          date: date,
          sectionScores: latestTest?.sectionScores,
          lessons: lessons,
          challenge: challenge,
          userLevel: userLevel,
          dailyMinutes: dailyMinutes,
        );
        final snap = await tx.get(docRef);
        if (snap.exists && snap.data() != null) {
          final existingPlan = DailyPlan.fromMap(snap.data()!);
          if (existingPlan.tasks.isNotEmpty &&
              generated.tasks.isNotEmpty &&
              existingPlan.totalMinutes != generated.totalMinutes) {
            final updated =
                _mergeCompletionIntoGenerated(existingPlan, generated);
            tx.set(
              docRef,
              <String, dynamic>{
                ...updated.toFirestore(updatedAt: FieldValue.serverTimestamp()),
              },
              SetOptions(merge: true),
            );
            return updated;
          }
          if (existingPlan.tasks.isNotEmpty || generated.tasks.isEmpty) {
            return existingPlan;
          }
          tx.set(
            docRef,
            <String, dynamic>{
              ...generated.toFirestore(updatedAt: FieldValue.serverTimestamp()),
            },
            SetOptions(merge: true),
          );
          return generated;
        }
        tx.set(
          docRef,
          <String, dynamic>{
            ...generated.toFirestore(updatedAt: FieldValue.serverTimestamp()),
            'createdAt': FieldValue.serverTimestamp(),
          },
        );
        return generated;
      });
    }

    throw StateError('Sign in to load your daily plan.');
  }

  @override
  Future<void> saveDailyPlan(DailyPlan plan) async {
    if (plan.uid.isEmpty) return;
    final docId = _planDocId(plan.uid, plan.dateKey);

    if (SupabaseBootstrap.isInitialized) {
      await SupabaseBootstrap.client.from('daily_plans').upsert(<String, dynamic>{
        'id': docId,
        'uid': plan.uid,
        'date': plan.dateKey,
        'total_minutes': plan.totalMinutes,
        'completed_minutes': plan.completedMinutes,
        'is_completed': plan.isFullyCompleted,
        'tasks': plan.tasks.map((t) => t.toMap()).toList(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db.collection('dailyPlans').doc(docId).set(
            plan.toFirestore(updatedAt: FieldValue.serverTimestamp()),
            SetOptions(merge: true),
          );
    }
  }

  @override
  Future<List<LessonUnit>> fetchLessons(
    String uid, {
    String? userLevel,
    List<SectionScore>? sectionScores,
  }) async {
    _ensureBackendConfigured();

    if (SupabaseBootstrap.isInitialized) {
      final client = SupabaseBootstrap.client;
      final todayKey = ServerClock.formatIstDateKey(DateTime.now().toUtc());
      List<dynamic> lessonRows;
      try {
        lessonRows = await client
            .from('lessons')
            .select()
            .order('order_index', ascending: true);
        final hasTodayLessons = lessonRows.any(
          (row) => (row['lesson_date']?.toString() ?? '') == todayKey,
        );
        if (!hasTodayLessons) {
          try {
            await client.rpc<dynamic>('generate_daily_speakup_content');
            lessonRows = await client
                .from('lessons')
                .select()
                .order('order_index', ascending: true);
          } on PostgrestException catch (_) {
            // SQL generator function not installed yet; return whatever exists.
          }
        }
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205') {
          return const <LessonUnit>[];
        }
        rethrow;
      }
      if (lessonRows.isEmpty) return const <LessonUnit>[];

      final progressRowsById = <String, Map<String, dynamic>>{};
      if (uid.isNotEmpty) {
        try {
          final progRows = await client
              .from('user_lesson_progress')
              .select()
              .eq('uid', uid);
          for (final row in progRows) {
            progressRowsById[(row['lesson_id'] ?? '').toString()] = row;
          }
        } on PostgrestException catch (e) {
          if (e.code != 'PGRST205') rethrow;
        }
      }

      final units = lessonRows.map((row) {
        final id = (row['id'] ?? '').toString();
        final progRow = progressRowsById[id];
        final progValue = (progRow?['progress'] as num?)?.toInt() ?? 0;
        final rawStatus = progRow?['status'] as String?;
        final parsedStatus =
            rawStatus != null ? LessonStatus.fromString(rawStatus) : null;
        return LessonUnit(
          id: id,
          title: (row['title'] ?? '').toString(),
          section: McqSection.fromKey((row['section'] ?? 'grammar').toString()),
          progress: progValue,
          isUnlocked: parsedStatus == LessonStatus.unlocked ||
              parsedStatus == LessonStatus.completed,
          orderIndex: (row['order_index'] as num?)?.toInt() ?? 0,
          status: parsedStatus,
          score: (progRow?['score'] as num?)?.toInt(),
          completedAt: DateTime.tryParse(
            (progRow?['completed_at'] as String?) ?? '',
          ),
          targetLevel: (row['level'] as String?) ?? 'All',
          lessonDate: row['lesson_date'] as String?,
        );
      }).toList();

      return LessonPathBuilder.buildPath(
        lessons: LessonPathBuilder.hidePriorDayCompleted(units, todayKey),
        userLevel: userLevel,
        sectionScores: sectionScores,
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final todayKey = ServerClock.formatIstDateKey(DateTime.now().toUtc());
      final lessonsSnap =
          await db.collection('lessons').orderBy('orderIndex').get();
      if (lessonsSnap.docs.isEmpty) return const <LessonUnit>[];

      final progressByLesson = <String, Map<String, dynamic>>{};
      if (uid.isNotEmpty) {
        final progSnap = await db
            .collection('progress')
            .doc(uid)
            .collection('lessons')
            .get();
        for (final doc in progSnap.docs) {
          progressByLesson[doc.id] = doc.data();
        }
      }

      final units = lessonsSnap.docs.map((doc) {
        final data = doc.data();
        final progData = progressByLesson[doc.id];
        final rawStatus = progData?['status'] as String?;
        final parsedStatus =
            rawStatus != null ? LessonStatus.fromString(rawStatus) : null;
        DateTime? completedAt;
        final rawCompletedAt = progData?['completedAt'];
        if (rawCompletedAt is Timestamp) {
          completedAt = rawCompletedAt.toDate();
        } else if (rawCompletedAt is String) {
          completedAt = DateTime.tryParse(rawCompletedAt);
        }
        return LessonUnit(
          id: doc.id,
          title: (data['title'] as String?) ?? '',
          section: McqSection.fromKey((data['section'] as String?) ?? 'grammar'),
          progress: (progData?['progress'] as num?)?.toInt() ??
              (parsedStatus == LessonStatus.completed ? 100 : 0),
          isUnlocked: parsedStatus == LessonStatus.unlocked ||
              parsedStatus == LessonStatus.completed,
          orderIndex: (data['orderIndex'] as num?)?.toInt() ?? 0,
          status: parsedStatus,
          score: (progData?['score'] as num?)?.toInt(),
          completedAt: completedAt,
          targetLevel: (data['level'] as String?) ?? 'All',
          lessonDate: data['lessonDate'] as String?,
        );
      }).toList();

      return LessonPathBuilder.buildPath(
        lessons: LessonPathBuilder.hidePriorDayCompleted(units, todayKey),
        userLevel: userLevel,
        sectionScores: sectionScores,
      );
    }

    return const <LessonUnit>[];
  }

  @override
  Future<void> saveLessonProgress({
    required String uid,
    required LessonUnit unit,
  }) async {
    if (uid.isEmpty) return;

    final clampedProgress = unit.progress.clamp(0, 100);
    final statusStr = unit.resolvedStatus.name;

    if (SupabaseBootstrap.isInitialized) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final completedIso = unit.isCompleted
          ? (unit.completedAt ?? DateTime.now().toUtc()).toUtc().toIso8601String()
          : null;
      try {
        await SupabaseBootstrap.client
            .from('user_lesson_progress')
            .upsert(<String, dynamic>{
          'uid': uid,
          'lesson_id': unit.id,
          'status': statusStr,
          'progress': clampedProgress,
          if (unit.score != null) 'score': unit.score,
          'completed_at': ?completedIso,
          'updated_at': nowIso,
        });
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST204' || e.message.contains('column')) {
          await SupabaseBootstrap.client
              .from('user_lesson_progress')
              .upsert(<String, dynamic>{
            'uid': uid,
            'lesson_id': unit.id,
            'progress': clampedProgress,
            'updated_at': nowIso,
          });
        } else {
          rethrow;
        }
      }
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db
          .collection('progress')
          .doc(uid)
          .collection('lessons')
          .doc(unit.id)
          .set(<String, dynamic>{
        'status': statusStr,
        'progress': clampedProgress,
        if (unit.score != null) 'score': unit.score,
        if (unit.isCompleted)
          'completedAt': unit.completedAt != null
              ? Timestamp.fromDate(unit.completedAt!.toUtc())
              : FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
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
    if (uid.isEmpty) {
      return LessonQuizCompletionResult(
        passed: true,
        alreadyCompleted: false,
        scorePercentage: scorePercentage,
        unlockedNextLessonId: nextLessonId,
      );
    }

    if (SupabaseBootstrap.isInitialized) {
      final client = SupabaseBootstrap.client;
      try {
        final rpcResult = await client.rpc<dynamic>(
          'complete_lesson_quiz',
          params: <String, dynamic>{
            'p_lesson_id': unit.id,
            'p_next_lesson_id': nextLessonId ?? '',
            'p_score': scorePercentage,
          },
        );
        if (rpcResult is Map<String, dynamic>) {
          final alreadyCompleted =
              (rpcResult['alreadyCompleted'] as bool?) ?? false;
          return LessonQuizCompletionResult(
            passed: (rpcResult['passed'] as bool?) ?? true,
            alreadyCompleted: alreadyCompleted,
            scorePercentage: scorePercentage,
            unlockedNextLessonId: alreadyCompleted ? null : nextLessonId,
          );
        }
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202') {
          // Fall through to table-level idempotent fallback only if RPC not deployed.
          rethrow;
        }
      }

      // Direct table check preventing duplicate completion writes if RPC is missing.
      final existing = await client
          .from('user_lesson_progress')
          .select()
          .eq('uid', uid)
          .eq('lesson_id', unit.id)
          .maybeSingle();
      final existingStatus = existing?['status'] as String?;
      final existingProg = (existing?['progress'] as num?)?.toInt() ?? 0;
      if (existingStatus == 'completed' || existingProg >= 100) {
        return LessonQuizCompletionResult(
          passed: true,
          alreadyCompleted: true,
          scorePercentage: scorePercentage,
        );
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      try {
        await client.from('user_lesson_progress').upsert(<String, dynamic>{
          'uid': uid,
          'lesson_id': unit.id,
          'status': 'completed',
          'progress': 100,
          'score': scorePercentage,
          'completed_at': nowIso,
          'updated_at': nowIso,
        });
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST204' || e.message.contains('column')) {
          await client.from('user_lesson_progress').upsert(<String, dynamic>{
            'uid': uid,
            'lesson_id': unit.id,
            'progress': 100,
            'updated_at': nowIso,
          });
        } else {
          rethrow;
        }
      }

      if (nextLessonId != null && nextLessonId.isNotEmpty) {
        try {
          await client.from('user_lesson_progress').upsert(
            <String, dynamic>{
              'uid': uid,
              'lesson_id': nextLessonId,
              'status': 'unlocked',
              'progress': 0,
              'updated_at': nowIso,
            },
            onConflict: 'uid,lesson_id',
            ignoreDuplicates: true,
          );
        } catch (_) {}
      }

      return LessonQuizCompletionResult(
        passed: true,
        alreadyCompleted: false,
        scorePercentage: scorePercentage,
        unlockedNextLessonId: nextLessonId,
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final lessonRef =
          db.collection('progress').doc(uid).collection('lessons').doc(unit.id);
      return db.runTransaction<LessonQuizCompletionResult>((tx) async {
        final snap = await tx.get(lessonRef);
        final data = snap.data();
        if (data?['status'] == 'completed' ||
            ((data?['progress'] as num?)?.toInt() ?? 0) >= 100) {
          return LessonQuizCompletionResult(
            passed: true,
            alreadyCompleted: true,
            scorePercentage: scorePercentage,
          );
        }

        tx.set(
          lessonRef,
          <String, dynamic>{
            'status': 'completed',
            'progress': 100,
            'score': scorePercentage,
            'completedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        if (nextLessonId != null && nextLessonId.isNotEmpty) {
          final nextRef = db
              .collection('progress')
              .doc(uid)
              .collection('lessons')
              .doc(nextLessonId);
          final nextSnap = await tx.get(nextRef);
          if (!nextSnap.exists || nextSnap.data()?['status'] == 'locked') {
            tx.set(
              nextRef,
              <String, dynamic>{
                'status': 'unlocked',
                'progress': 0,
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
          }
        }

        return LessonQuizCompletionResult(
          passed: true,
          alreadyCompleted: false,
          scorePercentage: scorePercentage,
          unlockedNextLessonId: nextLessonId,
        );
      });
    }

    return LessonQuizCompletionResult(
      passed: false,
      alreadyCompleted: false,
      scorePercentage: scorePercentage,
    );
  }

  @override
  Future<DailyChallenge?> fetchDailyChallenge(
    DateTime date, {
    String uid = '',
  }) async {
    _ensureBackendConfigured();
    final dateKey = DailyPlanGenerator.formatDateKey(date);

    if (SupabaseBootstrap.isInitialized) {
      final client = SupabaseBootstrap.client;
      Map<String, dynamic>? row;
      try {
        row = await client
            .from('daily_challenges')
            .select()
            .eq('id', dateKey)
            .maybeSingle();
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205') return null;
        rethrow;
      }
      if (row == null) return null;

      var isCompleted = false;
      if (uid.isNotEmpty) {
        try {
          final comp = await client
              .from('user_challenge_completions')
              .select('challenge_id')
              .eq('uid', uid)
              .eq('challenge_id', dateKey)
              .maybeSingle();
          isCompleted = comp != null;
        } catch (_) {}
      }

      return DailyChallenge(
        id: dateKey,
        prompt: (row['prompt'] ?? '').toString(),
        instruction: (row['instruction'] ?? '').toString(),
        isCompleted: isCompleted,
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db.collection('dailyChallenges').doc(dateKey).get();
      if (!snap.exists || snap.data() == null) return null;
      final data = snap.data()!;
      var isCompleted = false;
      if (uid.isNotEmpty) {
        final comp = await db
            .collection('users')
            .doc(uid)
            .collection('challengeCompletions')
            .doc(dateKey)
            .get();
        isCompleted = comp.exists;
      }
      return DailyChallenge(
        id: dateKey,
        prompt: (data['prompt'] as String?) ?? '',
        instruction: (data['instruction'] as String?) ?? '',
        isCompleted: isCompleted,
      );
    }

    return null;
  }

  @override
  Future<void> markChallengeCompleted(
    String challengeId, {
    String uid = '',
  }) async {
    if (uid.isEmpty || challengeId.isEmpty) return;

    if (SupabaseBootstrap.isInitialized) {
      await SupabaseBootstrap.client
          .from('user_challenge_completions')
          .upsert(<String, dynamic>{
        'uid': uid,
        'challenge_id': challengeId,
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      });
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db
          .collection('users')
          .doc(uid)
          .collection('challengeCompletions')
          .doc(challengeId)
          .set(<String, dynamic>{
        'completedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  @override
  Future<(List<LeaderboardEntry>, int?)> fetchLeaderboardPreview(
    String uid,
  ) async {
    _ensureBackendConfigured();

    if (SupabaseBootstrap.isInitialized) {
      final rows = await SupabaseBootstrap.client
          .from('leaderboard')
          .select('uid, name, weekly_score')
          .order('weekly_score', ascending: false)
          .limit(50);

      if (rows.isEmpty) return (const <LeaderboardEntry>[], null);

      final top3 = <LeaderboardEntry>[];
      int? userRank;
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        final rank = i + 1;
        if (i < 3) {
          top3.add(
            LeaderboardEntry(
              rank: rank,
              name: (row['name'] ?? '').toString(),
              points: (row['weekly_score'] as num?)?.toInt() ?? 0,
            ),
          );
        }
        if (uid.isNotEmpty && row['uid'] == uid) {
          userRank = rank;
        }
      }
      return (top3, userRank);
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('leaderboard')
          .orderBy('weeklyScore', descending: true)
          .limit(50)
          .get();
      if (snap.docs.isEmpty) return (const <LeaderboardEntry>[], null);

      final top3 = <LeaderboardEntry>[];
      int? userRank;
      for (var i = 0; i < snap.docs.length; i++) {
        final data = snap.docs[i].data();
        final rank = i + 1;
        if (i < 3) {
          top3.add(
            LeaderboardEntry(
              rank: rank,
              name: (data['name'] as String?) ?? '',
              points: (data['weeklyScore'] as num?)?.toInt() ?? 0,
            ),
          );
        }
        if (uid.isNotEmpty && snap.docs[i].id == uid) {
          userRank = rank;
        }
      }
      return (top3, userRank);
    }

    return (const <LeaderboardEntry>[], null);
  }

  @override
  Future<(int streak, DateTime? lastCompletedDate)> fetchStreakState({
    required String uid,
    required int fallbackStreak,
  }) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return (0, null);

    if (SupabaseBootstrap.isInitialized) {
      final row = await SupabaseBootstrap.client
          .from('profiles')
          .select('streak, last_streak_date')
          .eq('id', uid)
          .maybeSingle();
      if (row != null) {
        final streak = (row['streak'] as num?)?.toInt() ?? fallbackStreak;
        final rawLast = row['last_streak_date'] as String?;
        final lastDate = rawLast != null ? DateTime.tryParse(rawLast) : null;
        return (streak, lastDate);
      }
      return (fallbackStreak, null);
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final doc = await db.collection('users').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final streak = (data['streak'] as num?)?.toInt() ?? fallbackStreak;
        DateTime? lastDate;
        final rawLast = data['lastStreakDate'];
        if (rawLast is String) {
          lastDate = DateTime.tryParse(rawLast);
        } else if (rawLast != null) {
          try {
            lastDate = (rawLast as dynamic).toDate() as DateTime;
          } catch (_) {
            lastDate = null;
          }
        }
        return (streak, lastDate);
      }
    }

    return (fallbackStreak, null);
  }

  @override
  Future<StreakEvaluation> applyStreakTransaction({
    required String uid,
    required DateTime todayIst,
    required bool isPlanFullyComplete,
    int fallbackStreak = 0,
  }) async {
    if (uid.isEmpty) {
      return StreakEvaluation(streak: 0, lastCompletedDate: null);
    }

    if (SupabaseBootstrap.isInitialized) {
      final client = SupabaseBootstrap.client;
      try {
        final raw = await client.rpc<dynamic>(
          'apply_streak_transaction',
          params: <String, dynamic>{
            'p_is_plan_complete': isPlanFullyComplete,
          },
        );
        if (raw is Map<String, dynamic>) {
          return StreakEvaluation(
            streak: (raw['streak'] as num?)?.toInt() ?? 0,
            lastCompletedDate:
                DateTime.tryParse((raw['lastStreakDate'] as String?) ?? ''),
            didIncrement: (raw['didIncrement'] as bool?) ?? false,
            wasReset: (raw['wasReset'] as bool?) ?? false,
          );
        }
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202') rethrow;
      }

      // Fallback when RPC is not yet deployed: optimistic compare-and-set.
      final (currentStreak, lastDate) = await fetchStreakState(
        uid: uid,
        fallbackStreak: fallbackStreak,
      );
      final eval = _streakService.recordPlanCompletion(
        currentStreak: currentStreak,
        lastCompletedDate: lastDate,
        today: todayIst,
        isPlanFullyComplete: isPlanFullyComplete,
      );
      if (eval.didIncrement || eval.wasReset) {
        await saveStreakState(
          uid: uid,
          streak: eval.streak,
          lastCompletedDate: eval.lastCompletedDate,
        );
      }
      return eval;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(uid);
      return db.runTransaction<StreakEvaluation>((tx) async {
        final snap = await tx.get(userRef);
        final data = snap.data() ?? const <String, dynamic>{};
        final currentStreak =
            (data['streak'] as num?)?.toInt() ?? fallbackStreak;
        DateTime? lastDate;
        final rawLast = data['lastStreakDate'];
        if (rawLast is String) {
          lastDate = DateTime.tryParse(rawLast);
        } else if (rawLast is Timestamp) {
          lastDate = rawLast.toDate();
        }

        final eval = _streakService.recordPlanCompletion(
          currentStreak: currentStreak,
          lastCompletedDate: lastDate,
          today: todayIst,
          isPlanFullyComplete: isPlanFullyComplete,
        );

        if (eval.didIncrement || eval.wasReset) {
          tx.set(
            userRef,
            <String, dynamic>{
              'streak': eval.streak,
              if (eval.lastCompletedDate != null)
                'lastStreakDate':
                    DailyPlanGenerator.formatDateKey(eval.lastCompletedDate!),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }

        return eval;
      });
    }

    return _streakService.recordPlanCompletion(
      currentStreak: fallbackStreak,
      lastCompletedDate: null,
      today: todayIst,
      isPlanFullyComplete: isPlanFullyComplete,
    );
  }

  @override
  Future<void> saveStreakState({
    required String uid,
    required int streak,
    required DateTime? lastCompletedDate,
  }) async {
    if (uid.isEmpty) return;

    if (SupabaseBootstrap.isInitialized) {
      await SupabaseBootstrap.client
          .from('profiles')
          .update(<String, dynamic>{
            'streak': streak,
            if (lastCompletedDate != null)
              'last_streak_date':
                  DailyPlanGenerator.formatDateKey(lastCompletedDate),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', uid);
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db.collection('users').doc(uid).set(
            <String, dynamic>{
              'streak': streak,
              if (lastCompletedDate != null)
                'lastStreakDate':
                    DailyPlanGenerator.formatDateKey(lastCompletedDate),
            },
            SetOptions(merge: true),
          );
    }
  }
}
