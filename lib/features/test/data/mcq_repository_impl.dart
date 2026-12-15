import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../../core/utils/server_clock.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/mcq_question.dart';
import '../domain/mcq_repository.dart';
import '../domain/mcq_test_result.dart';
import 'placement_question_cache.dart';

/// Production [McqRepository] backed by Supabase `questions`/`tests`/`placement_progress`
/// or Cloud Firestore `"questions"`/`"tests"`.
class McqRepositoryImpl implements McqRepository {
  McqRepositoryImpl({
    FirebaseFirestore? firestore,
    PlacementQuestionCache? cache,
    Random? random,
  })  : _firestore = firestore,
        _cache = cache ?? PlacementQuestionCache(),
        _random = random;

  final FirebaseFirestore? _firestore;
  final PlacementQuestionCache _cache;
  final Random? _random;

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
        final loaded = rows.map(_questionFromSupabaseRow).toList(growable: false);
        if (loaded.isNotEmpty) {
          await _cache.save(loaded);
        }
        return PlacementQuestionOrderer.orderAndShuffleBySection(
          loaded,
          random: _random,
        );
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205') {
          return const <McqQuestion>[];
        }
        final cached = await _cache.load();
        if (cached.isNotEmpty) {
          return PlacementQuestionOrderer.orderAndShuffleBySection(
            cached,
            random: _random,
          );
        }
        rethrow;
      } catch (_) {
        final cached = await _cache.load();
        if (cached.isNotEmpty) {
          return PlacementQuestionOrderer.orderAndShuffleBySection(
            cached,
            random: _random,
          );
        }
        rethrow;
      }
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      try {
        final snap = await db.collection('questions').get();
        final loaded = snap.docs
            .where((d) => d.data()['isPlacement'] != false)
            .map(
              (d) => McqQuestion.fromJson(
                <String, dynamic>{...d.data(), 'id': d.id},
              ),
            )
            .toList(growable: false);
        if (loaded.isNotEmpty) {
          await _cache.save(loaded);
        }
        return PlacementQuestionOrderer.orderAndShuffleBySection(
          loaded,
          random: _random,
        );
      } catch (_) {
        final cached = await _cache.load();
        if (cached.isNotEmpty) {
          return PlacementQuestionOrderer.orderAndShuffleBySection(
            cached,
            random: _random,
          );
        }
        rethrow;
      }
    }

    return const <McqQuestion>[];
  }

  @override
  Future<List<McqQuestion>> loadDailyTestQuestions(DateTime dateIst) async {
    _ensureBackendConfigured();
    final dateKey = ServerClock.formatIstDateKey(dateIst);

    if (SupabaseBootstrap.isInitialized) {
      final client = SupabaseBootstrap.client;
      try {
        var rows = await client
            .from('questions')
            .select()
            .eq('test_category', 'daily_placement')
            .eq('question_date', dateKey)
            .order('order_index', ascending: true);

        if (rows.length < 50) {
          try {
            await client.rpc<dynamic>(
              'generate_daily_placement_questions',
              params: <String, dynamic>{'target_date': dateKey},
            );
            rows = await client
                .from('questions')
                .select()
                .eq('test_category', 'daily_placement')
                .eq('question_date', dateKey)
                .order('order_index', ascending: true);
          } on PostgrestException catch (_) {
            // Try Edge Function fallback if RPC wasn't directly callable.
            try {
              await client.functions.invoke('generate-daily-content');
              rows = await client
                  .from('questions')
                  .select()
                  .eq('test_category', 'daily_placement')
                  .eq('question_date', dateKey)
                  .order('order_index', ascending: true);
            } catch (_) {}
          }
        }

        final loaded = rows.map(_questionFromSupabaseRow).toList(growable: false);
        if (loaded.isNotEmpty) {
          return PlacementQuestionOrderer.orderAndShuffleBySection(
            loaded,
            random: _random,
          );
        }
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST205' && e.code != '42703') rethrow;
      }
      return const <McqQuestion>[];
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('questions')
          .where('questionDate', isEqualTo: dateKey)
          .get();
      final loaded = snap.docs
          .where((d) => d.data()['testCategory'] == 'daily_placement')
          .map(
            (d) => McqQuestion.fromJson(
              <String, dynamic>{...d.data(), 'id': d.id},
            ),
          )
          .toList(growable: false);
      return PlacementQuestionOrderer.orderAndShuffleBySection(
        loaded,
        random: _random,
      );
    }

    return const <McqQuestion>[];
  }

  @override
  Future<McqTestResult?> fetchDailyTestResult(
    String uid,
    DateTime dateIst,
  ) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return null;
    final dateKey = ServerClock.formatIstDateKey(dateIst);
    final dailyTestId = 'daily_$dateKey';

    if (SupabaseBootstrap.isInitialized) {
      final row = await SupabaseBootstrap.client
          .from('tests')
          .select()
          .eq('uid', uid)
          .eq('test_type', 'daily_test')
          .eq('test_id', dailyTestId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return null;
      return _parseTestRow(
        id: (row['id'] ?? '').toString(),
        testId: row['test_id'] as String?,
        title: row['title'] as String?,
        testType: row['test_type'] as String?,
        score: (row['score'] as num?)?.toInt(),
        totalMarks: (row['total_marks'] as num?)?.toInt(),
        level: row['level'] as String?,
        rawSections:
            row['section_scores'] as Map<String, dynamic>? ?? const {},
        rawAnswers: row['answers'] as List<dynamic>?,
        createdAt: DateTime.tryParse((row['created_at'] as String?) ?? ''),
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('tests')
          .where('uid', isEqualTo: uid)
          .get();
      final matching = snap.docs.where((d) {
        final data = d.data();
        return data['testType'] == 'daily_test' && data['testId'] == dailyTestId;
      }).toList()
        ..sort((a, b) {
          final aDate = _readTimestamp(a.data()['createdAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final bDate = _readTimestamp(b.data()['createdAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return bDate.compareTo(aDate);
        });
      if (matching.isEmpty) return null;
      final doc = matching.first;
      final data = doc.data();
      return _parseTestRow(
        id: doc.id,
        testId: data['testId'] as String?,
        title: data['title'] as String?,
        testType: data['testType'] as String?,
        score: (data['score'] as num?)?.toInt(),
        totalMarks: (data['totalMarks'] as num?)?.toInt(),
        level: data['level'] as String?,
        rawSections:
            data['sectionScores'] as Map<String, dynamic>? ?? const {},
        rawAnswers: data['answers'] as List<dynamic>?,
        createdAt: _readTimestamp(data['createdAt']),
      );
    }

    return null;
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
          .get();
      final docs = List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
        snap.docs,
      )..sort((a, b) {
          final oa = (a.data()['orderIndex'] as num?)?.toInt() ?? 0;
          final ob = (b.data()['orderIndex'] as num?)?.toInt() ?? 0;
          return oa.compareTo(ob);
        });
      return docs
          .take(limit)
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
    final rawAudio =
        (row['audio_text'] ?? row['audioText'])?.toString().trim();
    return McqQuestion(
      id: (row['id'] ?? '').toString(),
      section: McqSection.fromKey((row['section'] ?? 'grammar').toString()),
      question: (row['question'] ?? '').toString(),
      options: rawOptions.map((e) => e.toString()).toList(growable: false),
      correctIndex: (row['correct_index'] as num?)?.toInt() ?? 0,
      explanation: (row['explanation'] ?? '').toString(),
      marks: (row['marks'] as num?)?.toInt() ?? 1,
      audioText: (rawAudio != null && rawAudio.isNotEmpty) ? rawAudio : null,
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
        'test_type': result.effectiveTestType,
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
                'section': a.question.section.key,
                'question': a.question.question,
                'options': a.question.options,
                'explanation': a.question.explanation,
                'marks': a.question.marks,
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
      final batch = db.batch();
      // Deterministic document ID prevents duplicate writes on retries or double-taps.
      final firestoreDocId = result.effectiveTestType == 'daily_test'
          ? '${uid}_${result.testId}'
          : result.testId;
      final testRef = db.collection('tests').doc(firestoreDocId);
      batch.set(
        testRef,
        result.toFirestore(
          uid: uid,
          serverTimestamp: FieldValue.serverTimestamp(),
        ),
      );

      if (result.isPlacementTest) {
        final userRef = db.collection('users').doc(uid);
        batch.set(
          userRef,
          <String, dynamic>{
            'level': result.level,
            'testCompleted': true,
            'lastPlacementAt': FieldValue.serverTimestamp(),
            'placementDraft': FieldValue.delete(),
          },
          SetOptions(merge: true),
        );
      }

      await batch.commit();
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
        rawAnswers: row['answers'] as List<dynamic>?,
        createdAt: DateTime.tryParse((row['created_at'] as String?) ?? ''),
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snapshot = await db
          .collection('tests')
          .where('uid', isEqualTo: uid)
          .get();

      if (snapshot.docs.isEmpty) return null;
      final sorted = List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
        snapshot.docs,
      )..sort((a, b) {
          final aDate = _readTimestamp(a.data()['createdAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final bDate = _readTimestamp(b.data()['createdAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return bDate.compareTo(aDate);
        });
      final doc = sorted.first;
      final data = doc.data();
      final rawSections =
          data['sectionScores'] as Map<String, dynamic>? ?? const {};
      return _parseTestRow(
        id: doc.id,
        testId: data['testId'] as String?,
        title: data['title'] as String?,
        testType: data['testType'] as String?,
        score: (data['score'] as num?)?.toInt(),
        totalMarks: (data['totalMarks'] as num?)?.toInt(),
        level: data['level'] as String?,
        rawSections: rawSections,
        rawAnswers: data['answers'] as List<dynamic>?,
        createdAt: _readTimestamp(data['createdAt']),
      );
    }

    return null;
  }

  @override
  Future<McqTestResult?> fetchLatestPlacementResult(String uid) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return null;

    if (SupabaseBootstrap.isInitialized) {
      final row = await SupabaseBootstrap.client
          .from('tests')
          .select()
          .eq('uid', uid)
          .eq('test_type', 'placement')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return null;
      return _parseTestRow(
        id: (row['id'] ?? '').toString(),
        testId: row['test_id'] as String?,
        title: row['title'] as String?,
        testType: row['test_type'] as String?,
        score: (row['score'] as num?)?.toInt(),
        totalMarks: (row['total_marks'] as num?)?.toInt(),
        level: row['level'] as String?,
        rawSections:
            row['section_scores'] as Map<String, dynamic>? ?? const {},
        rawAnswers: row['answers'] as List<dynamic>?,
        createdAt: DateTime.tryParse((row['created_at'] as String?) ?? ''),
      );
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snapshot = await db
          .collection('tests')
          .where('uid', isEqualTo: uid)
          .get();
      if (snapshot.docs.isEmpty) return null;

      final placementDocs = snapshot.docs.where((d) {
        final type = (d.data()['testType'] as String?)?.trim();
        return type == null || type == 'placement';
      }).toList()
        ..sort((a, b) {
          final aDate = _readTimestamp(a.data()['createdAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final bDate = _readTimestamp(b.data()['createdAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return bDate.compareTo(aDate);
        });
      if (placementDocs.isEmpty) return null;

      final doc = placementDocs.first;
      final data = doc.data();
      return _parseTestRow(
        id: doc.id,
        testId: data['testId'] as String?,
        title: data['title'] as String?,
        testType: (data['testType'] as String?) ?? 'placement',
        score: (data['score'] as num?)?.toInt(),
        totalMarks: (data['totalMarks'] as num?)?.toInt(),
        level: data['level'] as String?,
        rawSections:
            data['sectionScores'] as Map<String, dynamic>? ?? const {},
        rawAnswers: data['answers'] as List<dynamic>?,
        createdAt: _readTimestamp(data['createdAt']),
      );
    }

    return null;
  }

  DateTime? _readTimestamp(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is String) return DateTime.tryParse(raw);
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
          .get();
      if (snap.docs.isEmpty) return null;
      DateTime? latest;
      for (final doc in snap.docs) {
        final data = doc.data();
        if (data['testType'] != 'placement') continue;
        final dt = _readTimestamp(data['createdAt']);
        if (dt != null && (latest == null || dt.isAfter(latest))) {
          latest = dt;
        }
      }
      return latest;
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
    List<dynamic>? rawAnswers,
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
      } else if (testType == 'placement') {
        sections.add(
          SectionScore(
            section: section,
            earnedMarks: 0,
            totalMarks: 0,
            correctCount: 0,
            questionCount: 0,
          ),
        );
      }
    }

    final attempts = <QuestionAttempt>[];
    for (final item in rawAnswers ?? const <dynamic>[]) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final rawOptions = (map['options'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => e.toString())
          .toList();
      final correctIdx = (map['correctIndex'] as num?)?.toInt() ?? 0;
      if (rawOptions.isEmpty ||
          correctIdx < 0 ||
          correctIdx >= rawOptions.length) {
        continue;
      }
      final q = McqQuestion(
        id: (map['questionId'] ?? '').toString(),
        section: McqSection.fromKey((map['section'] ?? 'grammar').toString()),
        question: (map['question'] ?? '').toString(),
        options: rawOptions,
        correctIndex: correctIdx,
        explanation: (map['explanation'] ?? '').toString(),
        marks: (map['marks'] as num?)?.toInt() ?? 1,
      );
      attempts.add(
        QuestionAttempt(
          question: q,
          selectedIndex: (map['selectedIndex'] as num?)?.toInt(),
          isCorrect: (map['isCorrect'] as bool?) ?? false,
          timedOut: (map['timedOut'] as bool?) ?? false,
        ),
      );
    }

    return McqTestResult(
      testId: testId ?? id,
      title: title ?? 'Assessment',
      isPlacementTest: testType == 'placement',
      testType: testType ?? 'placement',
      totalEarnedMarks: score ?? 0,
      totalPossibleMarks: totalMarks ?? 50,
      level: level ?? 'Unplaced',
      sectionScores: sections,
      attempts: attempts,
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

final dailyTestQuestionsProvider = FutureProvider<List<McqQuestion>>((ref) async {
  final nowIst = ServerClock.toAsiaKolkata(DateTime.now().toUtc());
  return ref.watch(mcqRepositoryProvider).loadDailyTestQuestions(nowIst);
});

final dailyTestResultProvider = FutureProvider<McqTestResult?>((ref) async {
  final uid = ref.watch(authStateProvider).valueOrNull?.user.uid ?? '';
  if (uid.isEmpty) return null;
  final nowIst = ServerClock.toAsiaKolkata(DateTime.now().toUtc());
  return ref.watch(mcqRepositoryProvider).fetchDailyTestResult(uid, nowIst);
});

final placementDraftProvider = FutureProvider<PlacementDraft?>((ref) async {
  final uid = ref.watch(authStateProvider).valueOrNull?.user.uid ?? '';
  if (uid.isEmpty) return null;
  return ref.watch(mcqRepositoryProvider).loadPlacementDraft(uid);
});

final latestPlacementResultProvider =
    FutureProvider<McqTestResult?>((ref) async {
  final uid = ref.watch(authStateProvider).valueOrNull?.user.uid ?? '';
  if (uid.isEmpty) return null;
  return ref.watch(mcqRepositoryProvider).fetchLatestPlacementResult(uid);
});

final lastPlacementDateProvider = FutureProvider<DateTime?>((ref) async {
  final user = ref.watch(authStateProvider).valueOrNull?.user;
  if (user == null || user.uid.isEmpty) return null;
  if (user.lastPlacementAt != null) return user.lastPlacementAt;
  return ref.watch(mcqRepositoryProvider).fetchLastPlacementDate(user.uid);
});
