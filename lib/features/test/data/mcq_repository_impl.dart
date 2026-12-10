import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/mcq_question.dart';
import '../domain/mcq_repository.dart';
import '../domain/mcq_test_result.dart';

/// Production [McqRepository] backed by Supabase `questions`/`tests`/`placement_progress`
/// or Cloud Firestore `"questions"`/`"tests"`.
class McqRepositoryImpl implements McqRepository {
  McqRepositoryImpl({FirebaseFirestore? firestore}) : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  static const String _draftTestType = 'placement_draft';
  static const String _draftTestId = 'placement_draft';

  void _ensureBackendConfigured() {
    if (!SupabaseBootstrap.isInitialized && !FirebaseBootstrap.isInitialized) {
      throw StateError('No database backend is configured.');
    }
  }

  @override
  Future<List<McqQuestion>> loadPlacementQuestions() async {
    _ensureBackendConfigured();

    if (SupabaseBootstrap.isInitialized) {
      try {
        final rows = await SupabaseBootstrap.client
            .from('questions')
            .select()
            .eq('is_placement', true)
            .order('order_index', ascending: true);
        return rows.map(_questionFromSupabaseRow).toList(growable: false);
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205') {
          return const <McqQuestion>[];
        }
        rethrow;
      }
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('questions')
          .where('isPlacement', isEqualTo: true)
          .orderBy('orderIndex')
          .get();
      return snap.docs
          .map(
            (d) => McqQuestion.fromJson(
              <String, dynamic>{...d.data(), 'id': d.id},
            ),
          )
          .toList(growable: false);
    }

    return const <McqQuestion>[];
  }

  @override
  Future<List<McqQuestion>> loadQuickQuiz({
    required McqSection section,
    int limit = 5,
  }) async {
    _ensureBackendConfigured();

    if (SupabaseBootstrap.isInitialized) {
      try {
        final rows = await SupabaseBootstrap.client
            .from('questions')
            .select()
            .eq('section', section.key)
            .order('order_index', ascending: true)
            .limit(limit);
        return rows.map(_questionFromSupabaseRow).toList(growable: false);
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205') {
          return const <McqQuestion>[];
        }
        rethrow;
      }
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('questions')
          .where('section', isEqualTo: section.key)
          .orderBy('orderIndex')
          .limit(limit)
          .get();
      return snap.docs
          .map(
            (d) => McqQuestion.fromJson(
              <String, dynamic>{...d.data(), 'id': d.id},
            ),
          )
          .toList(growable: false);
    }

    return const <McqQuestion>[];
  }

  McqQuestion _questionFromSupabaseRow(Map<String, dynamic> row) {
    final rawOptions = row['options'] as List<dynamic>? ?? const <dynamic>[];
    return McqQuestion(
      id: (row['id'] ?? '').toString(),
      section: McqSection.fromKey((row['section'] ?? 'grammar').toString()),
      question: (row['question'] ?? '').toString(),
      options: rawOptions.map((e) => e.toString()).toList(growable: false),
      correctIndex: (row['correct_index'] as num?)?.toInt() ?? 0,
      explanation: (row['explanation'] ?? '').toString(),
      marks: (row['marks'] as num?)?.toInt() ?? 2,
    );
  }

  @override
  Future<void> saveTestResult({
    required String uid,
    required McqTestResult result,
  }) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return;

    if (SupabaseBootstrap.isInitialized) {
      if (result.isPlacementTest) {
        await clearPlacementDraft(uid);
      }

      await SupabaseBootstrap.client.from('tests').insert(<String, dynamic>{
        'uid': uid,
        'test_id': result.testId,
        'title': result.title,
        'test_type': result.isPlacementTest ? 'placement' : 'quiz',
        'score': result.totalEarnedMarks,
        'total_marks': result.totalPossibleMarks,
        'level': result.level,
        'section_scores': <String, Map<String, int>>{
          for (final s in result.sectionScores)
            s.section.key: <String, int>{
              'earned': s.earnedMarks,
              'total': s.totalMarks,
              'correct': s.correctCount,
              'questions': s.questionCount,
            },
        },
        'answers': result.attempts
            .map(
              (a) => <String, dynamic>{
                'questionId': a.question.id,
                'selectedIndex': a.selectedIndex,
                'correctIndex': a.question.correctIndex,
                'isCorrect': a.isCorrect,
                'timedOut': a.timedOut,
                'marksEarned': a.isCorrect ? a.question.marks : 0,
              },
            )
            .toList(),
      });

      if (result.isPlacementTest) {
        final nowIso = DateTime.now().toIso8601String();
        try {
          await SupabaseBootstrap.client
              .from('profiles')
              .update(<String, dynamic>{
                'level': result.level,
                'test_completed': true,
                'last_placement_at': nowIso,
                'updated_at': nowIso,
              })
              .eq('id', uid);
        } on PostgrestException catch (e) {
          if (e.code == 'PGRST204' || e.message.contains('column')) {
            await SupabaseBootstrap.client
                .from('profiles')
                .update(<String, dynamic>{
                  'level': result.level,
                  'updated_at': nowIso,
                })
                .eq('id', uid);
          } else {
            rethrow;
          }
        }
      }
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      if (result.isPlacementTest) {
        await clearPlacementDraft(uid);
      }
      await db.collection('tests').add(
            result.toFirestore(
              uid: uid,
              serverTimestamp: FieldValue.serverTimestamp(),
            ),
          );

      if (result.isPlacementTest) {
        await db.collection('users').doc(uid).set(
          <String, dynamic>{
            'level': result.level,
            'testCompleted': true,
            'lastPlacementAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
    }
  }

  @override
  Future<McqTestResult?> fetchLatestTestResult(String uid) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return null;

    if (SupabaseBootstrap.isInitialized) {
      final row = await SupabaseBootstrap.client
          .from('tests')
          .select()
          .eq('uid', uid)
          .neq('test_type', _draftTestType)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      if (row == null) return null;
      final rawSections =
          row['section_scores'] as Map<String, dynamic>? ?? const {};
      return _parseTestRow(
        id: (row['id'] ?? '').toString(),
        testId: row['test_id'] as String?,
        title: row['title'] as String?,
        testType: row['test_type'] as String?,
        score: (row['score'] as num?)?.toInt(),
        totalMarks: (row['total_marks'] as num?)?.toInt(),
        level: row['level'] as String?,
        rawSections: rawSections,
        createdAt: DateTime.tryParse((row['created_at'] as String?) ?? ''),
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snapshot = await db
          .collection('tests')
          .where('uid', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();

      if (snapshot.docs.isEmpty) return null;
      final data = snapshot.docs.first.data();
      final rawSections =
          data['sectionScores'] as Map<String, dynamic>? ?? const {};
      return _parseTestRow(
        id: snapshot.docs.first.id,
        testId: data['testId'] as String?,
        title: data['title'] as String?,
        testType: data['testType'] as String?,
        score: (data['score'] as num?)?.toInt(),
        totalMarks: (data['totalMarks'] as num?)?.toInt(),
        level: data['level'] as String?,
        rawSections: rawSections,
      );
    }

    return null;
  }

  @override
  Future<PlacementDraft?> loadPlacementDraft(String uid) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return null;

    if (SupabaseBootstrap.isInitialized) {
      try {
        final row = await SupabaseBootstrap.client
            .from('placement_progress')
            .select()
            .eq('uid', uid)
            .maybeSingle();
        if (row != null) {
          return _draftFromMap(row);
        }
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST205') rethrow;
      }

      // Fallback when `placement_progress` table has not been created yet:
      // read from existing `tests` table with `test_type = 'placement_draft'`.
      final draftRow = await SupabaseBootstrap.client
          .from('tests')
          .select()
          .eq('uid', uid)
          .eq('test_type', _draftTestType)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (draftRow == null) return null;

      final meta =
          draftRow['section_scores'] as Map<String, dynamic>? ?? const {};
      final rawAnswers =
          draftRow['answers'] as List<dynamic>? ?? const <dynamic>[];
      final answerMap = <int, int?>{};
      for (final item in rawAnswers) {
        if (item is Map<String, dynamic>) {
          final idx = (item['index'] as num?)?.toInt();
          final sel = (item['selectedIndex'] as num?)?.toInt();
          if (idx != null) {
            answerMap[idx] = sel;
          }
        }
      }
      return PlacementDraft(
        currentIndex: (draftRow['score'] as num?)?.toInt() ?? 0,
        selectedAnswers: answerMap,
        timedOutIndices:
            (meta['timedOutIndices'] as List<dynamic>? ?? const <dynamic>[])
                .map((e) => (e as num).toInt())
                .toSet(),
        questionIds:
            (meta['questionIds'] as List<dynamic>? ?? const <dynamic>[])
                .map((e) => e.toString())
                .toList(),
        updatedAt: DateTime.tryParse((draftRow['created_at'] as String?) ?? ''),
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final doc = await db.collection('users').doc(uid).get();
      final raw = doc.data()?['placementDraft'] as Map<String, dynamic>?;
      if (raw == null) return null;
      return _draftFromMap(raw);
    }

    return null;
  }

  @override
  Future<void> savePlacementDraft({
    required String uid,
    required PlacementDraft draft,
  }) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return;

    if (SupabaseBootstrap.isInitialized) {
      final encodedAnswers = <String, int?>{
        for (final entry in draft.selectedAnswers.entries)
          entry.key.toString(): entry.value,
      };
      try {
        await SupabaseBootstrap.client
            .from('placement_progress')
            .upsert(<String, dynamic>{
          'uid': uid,
          'current_index': draft.currentIndex,
          'answers': encodedAnswers,
          'timed_out_indices': draft.timedOutIndices.toList(),
          'question_ids': draft.questionIds,
          'updated_at': DateTime.now().toIso8601String(),
        });
        return;
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST205') rethrow;
      }

      // Fallback using `tests` (`test_type = 'placement_draft'`).
      await SupabaseBootstrap.client
          .from('tests')
          .delete()
          .eq('uid', uid)
          .eq('test_type', _draftTestType);
      await SupabaseBootstrap.client.from('tests').insert(<String, dynamic>{
        'uid': uid,
        'test_id': _draftTestId,
        'title': 'Placement Test (In Progress)',
        'test_type': _draftTestType,
        'score': draft.currentIndex,
        'total_marks': draft.questionIds.length,
        'level': 'Draft',
        'section_scores': <String, dynamic>{
          'questionIds': draft.questionIds,
          'timedOutIndices': draft.timedOutIndices.toList(),
        },
        'answers': draft.selectedAnswers.entries
            .map(
              (e) => <String, dynamic>{
                'index': e.key,
                'selectedIndex': e.value,
              },
            )
            .toList(),
      });
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db.collection('users').doc(uid).set(
        <String, dynamic>{
          'placementDraft': <String, dynamic>{
            'currentIndex': draft.currentIndex,
            'answers': <String, int?>{
              for (final e in draft.selectedAnswers.entries)
                e.key.toString(): e.value,
            },
            'timedOutIndices': draft.timedOutIndices.toList(),
            'questionIds': draft.questionIds,
            'updatedAt': DateTime.now().toIso8601String(),
          },
        },
        SetOptions(merge: true),
      );
    }
  }

  @override
  Future<void> clearPlacementDraft(String uid) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return;

    if (SupabaseBootstrap.isInitialized) {
      try {
        await SupabaseBootstrap.client
            .from('placement_progress')
            .delete()
            .eq('uid', uid);
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST205') rethrow;
      }
      try {
        await SupabaseBootstrap.client
            .from('tests')
            .delete()
            .eq('uid', uid)
            .eq('test_type', _draftTestType);
      } catch (_) {}
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db.collection('users').doc(uid).set(
        <String, dynamic>{'placementDraft': FieldValue.delete()},
        SetOptions(merge: true),
      );
    }
  }

  @override
  Future<DateTime?> fetchLastPlacementDate(String uid) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return null;

    if (SupabaseBootstrap.isInitialized) {
      final testRow = await SupabaseBootstrap.client
          .from('tests')
          .select('created_at')
          .eq('uid', uid)
          .eq('test_type', 'placement')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      final fromTests =
          DateTime.tryParse((testRow?['created_at'] as String?) ?? '');
      if (fromTests != null) return fromTests;

      try {
        final profileRow = await SupabaseBootstrap.client
            .from('profiles')
            .select('last_placement_at')
            .eq('id', uid)
            .maybeSingle();
        return DateTime.tryParse(
          (profileRow?['last_placement_at'] as String?) ?? '',
        );
      } catch (_) {
        return null;
      }
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('tests')
          .where('uid', isEqualTo: uid)
          .where('testType', isEqualTo: 'placement')
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();
      if (snap.docs.isEmpty) return null;
      final raw = snap.docs.first.data()['createdAt'];
      if (raw is Timestamp) return raw.toDate();
      if (raw is String) return DateTime.tryParse(raw);
      return null;
    }

    return null;
  }

  PlacementDraft _draftFromMap(Map<String, dynamic> map) {
    final rawAnswers =
        (map['answers'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final answers = <int, int?>{};
    for (final entry in rawAnswers.entries) {
      final idx = int.tryParse(entry.key);
      if (idx != null) {
        answers[idx] = (entry.value as num?)?.toInt();
      }
    }
    final rawTimedOut = (map['timed_out_indices'] as List<dynamic>?) ??
        (map['timedOutIndices'] as List<dynamic>?) ??
        const <dynamic>[];
    final rawQuestionIds = (map['question_ids'] as List<dynamic>?) ??
        (map['questionIds'] as List<dynamic>?) ??
        const <dynamic>[];
    return PlacementDraft(
      currentIndex:
          ((map['current_index'] ?? map['currentIndex']) as num?)?.toInt() ?? 0,
      selectedAnswers: answers,
      timedOutIndices: rawTimedOut.map((e) => (e as num).toInt()).toSet(),
      questionIds: rawQuestionIds.map((e) => e.toString()).toList(),
      updatedAt: DateTime.tryParse(
        ((map['updated_at'] ?? map['updatedAt']) as String?) ?? '',
      ),
    );
  }

  McqTestResult _parseTestRow({
    required String id,
    required String? testId,
    required String? title,
    required String? testType,
    required int? score,
    required int? totalMarks,
    required String? level,
    required Map<String, dynamic> rawSections,
    DateTime? createdAt,
  }) {
    final sections = <SectionScore>[];
    for (final section in McqSection.values) {
      final entry = rawSections[section.key] as Map<String, dynamic>?;
      if (entry != null) {
        sections.add(
          SectionScore(
            section: section,
            earnedMarks: (entry['earned'] as num?)?.toInt() ?? 0,
            totalMarks: (entry['total'] as num?)?.toInt() ?? 0,
            correctCount: (entry['correct'] as num?)?.toInt() ?? 0,
            questionCount: (entry['questions'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }

    return McqTestResult(
      testId: testId ?? id,
      title: title ?? 'Assessment',
      isPlacementTest: testType == 'placement',
      totalEarnedMarks: score ?? 0,
      totalPossibleMarks: totalMarks ?? 50,
      level: level ?? 'Unplaced',
      sectionScores: sections,
      attempts: const [],
      completedAt: createdAt ?? DateTime.now(),
    );
  }
}

final mcqRepositoryProvider = Provider<McqRepository>((ref) {
  return McqRepositoryImpl();
});

final placementQuestionsProvider = FutureProvider<List<McqQuestion>>((ref) {
  return ref.watch(mcqRepositoryProvider).loadPlacementQuestions();
});

final placementDraftProvider = FutureProvider<PlacementDraft?>((ref) async {
  final uid = ref.watch(authStateProvider).valueOrNull?.user.uid ?? '';
  if (uid.isEmpty) return null;
  return ref.watch(mcqRepositoryProvider).loadPlacementDraft(uid);
});

final lastPlacementDateProvider = FutureProvider<DateTime?>((ref) async {
  final user = ref.watch(authStateProvider).valueOrNull?.user;
  if (user == null || user.uid.isEmpty) return null;
  if (user.lastPlacementAt != null) return user.lastPlacementAt;
  return ref.watch(mcqRepositoryProvider).fetchLastPlacementDate(user.uid);
});
