import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../../core/utils/server_clock.dart';
import '../domain/speaking_repository.dart';
import '../domain/speaking_topic.dart';

/// Speaking repository reading real prompts from Supabase `speaking_topics` (or
/// Firestore `"speakingTopics"`) and saving scored attempts to `speech_attempts` /
/// `"speechAttempts"`.
class SpeakingRepositoryImpl implements SpeakingRepository {
  SpeakingRepositoryImpl({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  void _ensureBackendConfigured() {
    if (!SupabaseBootstrap.isInitialized && !FirebaseBootstrap.isInitialized) {
      throw StateError('No database backend is configured.');
    }
  }

  @override
  Future<List<SpeakingTopic>> fetchTopics() async {
    _ensureBackendConfigured();

    if (SupabaseBootstrap.isInitialized) {
      final client = SupabaseBootstrap.client;
      final todayKey = ServerClock.formatIstDateKey(DateTime.now().toUtc());
      List<dynamic> rows;
      try {
        rows = await client
            .from('speaking_topics')
            .select()
            .order('order_index', ascending: true);
        final hasTodayTopics = rows.any(
          (row) =>
              (row['topic_date']?.toString() ?? '') == todayKey &&
              row['locale'] != null,
        );
        if (!hasTodayTopics) {
          try {
            await client.rpc<dynamic>('generate_daily_speakup_content');
            rows = await client
                .from('speaking_topics')
                .select()
                .order('order_index', ascending: true);
          } on PostgrestException catch (_) {
            // SQL generator function not installed yet; return existing topics cleanly.
          }
        }
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205') return const <SpeakingTopic>[];
        rethrow;
      }
      final mutable = List<Map<String, dynamic>>.from(
        rows.map((r) => Map<String, dynamic>.from(r as Map)),
      )..sort((a, b) {
          final da = (a['topic_date'] ?? '').toString();
          final db = (b['topic_date'] ?? '').toString();
          final byDate = db.compareTo(da);
          if (byDate != 0) return byDate;
          final oa = (a['order_index'] as num?)?.toInt() ?? 0;
          final ob = (b['order_index'] as num?)?.toInt() ?? 0;
          return oa.compareTo(ob);
        });
      return mutable
          .map(
            (row) => SpeakingTopic(
              id: (row['id'] ?? '').toString(),
              title: (row['title'] ?? '').toString(),
              level: (row['level'] ?? 'Intermediate').toString(),
              estimatedMinutes:
                  (row['estimated_minutes'] as num?)?.toInt() ?? 2,
              targetSeconds: (row['target_seconds'] as num?)?.toInt() ?? 90,
              referenceSentence: row['reference_sentence'] as String?,
              locale: (row['locale'] as String?) ?? 'All',
            ),
          )
          .toList(growable: false);
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      final snap =
          await db.collection('speakingTopics').orderBy('orderIndex').get();
      return snap.docs.map((doc) {
        final d = doc.data();
        return SpeakingTopic(
          id: doc.id,
          title: (d['title'] as String?) ?? '',
          level: (d['level'] as String?) ?? 'Intermediate',
          estimatedMinutes: (d['estimatedMinutes'] as num?)?.toInt() ?? 2,
          targetSeconds: (d['targetSeconds'] as num?)?.toInt() ?? 90,
          referenceSentence: d['referenceSentence'] as String?,
          locale: (d['locale'] as String?) ?? 'All',
        );
      }).toList(growable: false);
    }

    return const <SpeakingTopic>[];
  }

  @override
  Future<void> saveSpeechAttempt({
    required String uid,
    required SpeechAssessmentResult result,
  }) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return;

    if (SupabaseBootstrap.isInitialized) {
      final basePayload = <String, dynamic>{
        'uid': uid,
        'attempt_id': result.attemptId,
        'topic_id': result.topicId,
        'topic_prompt': result.topicPrompt,
        'overall_score': result.overallScore,
        'scores': <String, int>{
          'pronunciation': result.pronunciationScore,
          'fluency': result.fluencyScore,
          'grammar': result.grammarScore,
          'vocabulary': result.vocabularyScore,
          'confidence': result.confidenceScore,
        },
        'words_per_minute': result.wordsPerMinute,
        'pause_count': result.pauseCount,
        'filler_word_count': result.fillerWordCount,
        'duration_seconds': result.durationSeconds,
        'transcript': result.transcript,
        'flagged_words': result.flaggedWords,
      };
      final extendedPayload = <String, dynamic>{
        ...basePayload,
        'expected_text': result.expectedText ?? '',
        'recognized_text': result.transcript,
        if (result.accuracyPercentage != null)
          'accuracy_percentage': result.accuracyPercentage,
        'per_word_results': result.perWordResults.map((w) => w.toMap()).toList(),
      };

      try {
        await SupabaseBootstrap.client
            .from('speech_attempts')
            .insert(extendedPayload);
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST204' || e.message.contains('column')) {
          await SupabaseBootstrap.client
              .from('speech_attempts')
              .insert(basePayload);
        } else {
          rethrow;
        }
      }
      return;
    }

    if (FirebaseBootstrap.isInitialized) {
      final db = _firestore ?? FirebaseFirestore.instance;
      await db.collection('speechAttempts').add(
            result.toFirestore(
              uid: uid,
              serverTimestamp: FieldValue.serverTimestamp(),
            ),
          );
    }
  }
}
