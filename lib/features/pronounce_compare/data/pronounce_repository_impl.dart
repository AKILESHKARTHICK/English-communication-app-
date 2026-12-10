import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/pronounce_models.dart';
import '../domain/pronounce_repository.dart';

/// Production [PronounceCompareRepository] backed by Supabase or Firebase.
class PronounceCompareRepositoryImpl implements PronounceCompareRepository {
  PronounceCompareRepositoryImpl({
    bool? useFirebase,
    bool? useSupabase,
    DateTime Function()? nowProvider,
  }) : _useFirebase = useFirebase ?? FirebaseBootstrap.isInitialized,
       _useSupabase = useSupabase ?? SupabaseBootstrap.isInitialized,
       _now = nowProvider ?? DateTime.now;

  final bool _useFirebase;
  final bool _useSupabase;
  final DateTime Function() _now;

  void _ensureBackendConfigured() {
    if (!_useSupabase && !_useFirebase) {
      throw StateError('No database backend is configured.');
    }
  }

  @override
  Future<List<PronounceWord>> fetchWordBank() async {
    _ensureBackendConfigured();

    if (_useSupabase) {
      final rows = await SupabaseBootstrap.client
          .from('pronounce_words')
          .select()
          .order('order_index', ascending: true);
      return rows
          .map((row) => PronounceWord.fromMap(row))
          .toList(growable: false);
    }

    if (_useFirebase) {
      final snap = await FirebaseFirestore.instance
          .collection('pronounceWords')
          .orderBy('orderIndex')
          .get();
      return snap.docs
          .map((d) => PronounceWord.fromMap(<String, dynamic>{...d.data(), 'id': d.id}))
          .toList(growable: false);
    }

    return const <PronounceWord>[];
  }

  @override
  Future<List<PronounceLeaderboardEntry>> fetchLeaderboard({
    required SpeakUpUser user,
    required LeaderboardScope scope,
    required LeaderboardPeriod period,
  }) async {
    _ensureBackendConfigured();

    if (_useSupabase) {
      return _fetchSupabaseLeaderboard(
        user: user,
        scope: scope,
        period: period,
      );
    }
    if (_useFirebase) {
      return _fetchFirestoreLeaderboard(
        user: user,
        scope: scope,
        period: period,
      );
    }
    return const <PronounceLeaderboardEntry>[];
  }

  Future<List<PronounceLeaderboardEntry>> _fetchFirestoreLeaderboard({
    required SpeakUpUser user,
    required LeaderboardScope scope,
    required LeaderboardPeriod period,
  }) async {
    final db = FirebaseFirestore.instance;
    final todayKey = _utcDateKey(_now());
    final weekKey = _isoWeekKey(_now());

    final userSnap = await db.collection('users').doc(user.uid).get();
    final rawFriends = userSnap.data()?['friendUids'] as List<dynamic>? ??
        const <dynamic>[];
    final friendUids = rawFriends.map((e) => e.toString()).toSet();

    final orderField =
        period == LeaderboardPeriod.daily ? 'dailyScore' : 'weeklyScore';
    final snap = await db
        .collection('leaderboard')
        .orderBy(orderField, descending: true)
        .limit(100)
        .get();

    final entries = snap.docs
        .map(
          (doc) => PronounceLeaderboardEntry.fromMap(
            doc.data(),
            currentUid: user.uid,
            friendUids: friendUids,
            currentDailyKey: todayKey,
            currentWeekKey: weekKey,
          ),
        )
        .where((e) {
          switch (scope) {
            case LeaderboardScope.friends:
              return e.isFriend;
            case LeaderboardScope.college:
              return e.college.toLowerCase() == user.college.toLowerCase();
            case LeaderboardScope.allIndia:
              return true;
          }
        })
        .toList();

    entries.sort((a, b) => b.scoreFor(period).compareTo(a.scoreFor(period)));
    return entries;
  }

  Future<List<PronounceLeaderboardEntry>> _fetchSupabaseLeaderboard({
    required SpeakUpUser user,
    required LeaderboardScope scope,
    required LeaderboardPeriod period,
  }) async {
    final client = SupabaseBootstrap.client;
    final todayKey = _utcDateKey(_now());
    final weekKey = _isoWeekKey(_now());

    final profileRow = await client
        .from('profiles')
        .select('friend_uids')
        .eq('id', user.uid)
        .maybeSingle();
    final rawFriends =
        profileRow?['friend_uids'] as List<dynamic>? ?? const <dynamic>[];
    final friendUids = rawFriends.map((e) => e.toString()).toSet();

    final orderCol =
        period == LeaderboardPeriod.daily ? 'daily_score' : 'weekly_score';
    final rows = await client
        .from('leaderboard')
        .select()
        .order(orderCol, ascending: false)
        .limit(100);

    final entries = rows
        .map(
          (row) => PronounceLeaderboardEntry.fromMap(
            <String, dynamic>{
              'uid': row['uid'],
              'name': row['name'],
              'college': row['college'],
              'dailyDate': row['daily_date'],
              'dailyScore': row['daily_score'],
              'weekKey': row['week_key'],
              'weeklyScore': row['weekly_score'],
              'bestRoundScore': row['best_round_score'],
              'gamesPlayed': row['games_played'],
            },
            currentUid: user.uid,
            friendUids: friendUids,
            currentDailyKey: todayKey,
            currentWeekKey: weekKey,
          ),
        )
        .where((e) {
          switch (scope) {
            case LeaderboardScope.friends:
              return e.isFriend;
            case LeaderboardScope.college:
              return e.college.toLowerCase() == user.college.toLowerCase();
            case LeaderboardScope.allIndia:
              return true;
          }
        })
        .toList();

    entries.sort((a, b) => b.scoreFor(period).compareTo(a.scoreFor(period)));
    return entries;
  }

  ChallengeMatch _challengeFromSupabaseRow(Map<String, dynamic> row) {
    return ChallengeMatch.fromMap((row['id'] ?? '').toString(), <String, dynamic>{
      'inviteCode': row['invite_code'],
      'challengerUid': row['challenger_uid'],
      'challengerName': row['challenger_name'],
      'opponentUid': row['opponent_uid'],
      'opponentName': row['opponent_name'],
      'wordIds': row['word_ids'],
      'challengerWordScores': row['challenger_word_scores'],
      'opponentWordScores': row['opponent_word_scores'],
      'challengerTotal': row['challenger_total'],
      'opponentTotal': row['opponent_total'],
      'challengerSubmitted': row['challenger_submitted'],
      'opponentSubmitted': row['opponent_submitted'],
      'status': row['status'],
      'winnerUid': row['winner_uid'],
      'createdAt': row['created_at'],
    });
  }

  @override
  Future<List<ChallengeMatch>> fetchChallenges(String uid) async {
    _ensureBackendConfigured();
    if (uid.isEmpty) return const <ChallengeMatch>[];

    if (_useSupabase) {
      final rows = await SupabaseBootstrap.client
          .from('challenges')
          .select()
          .or('challenger_uid.eq.$uid,opponent_uid.eq.$uid')
          .order('created_at', ascending: false)
          .limit(20);
      return rows.map(_challengeFromSupabaseRow).toList();
    }

    if (_useFirebase) {
      final db = FirebaseFirestore.instance;
      final asChallenger = await db
          .collection('challenges')
          .where('challengerUid', isEqualTo: uid)
          .limit(15)
          .get();
      final asOpponent = await db
          .collection('challenges')
          .where('opponentUid', isEqualTo: uid)
          .limit(15)
          .get();

      final byId = <String, ChallengeMatch>{};
      for (final doc in [...asChallenger.docs, ...asOpponent.docs]) {
        byId[doc.id] = ChallengeMatch.fromMap(doc.id, doc.data());
      }
      final list = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    }

    return const <ChallengeMatch>[];
  }

  @override
  Future<ChallengeMatch> createChallenge({
    required SpeakUpUser user,
    String? friendUid,
    String? friendName,
  }) async {
    _ensureBackendConfigured();
    final bank = await fetchWordBank();
    if (bank.length < PronounceRules.wordsPerRound) {
      throw StateError(
        'At least ${PronounceRules.wordsPerRound} pronunciation words must be published before creating a challenge.',
      );
    }

    final now = _now();
    final words = PronounceWordBank.pickRoundWords(
      bank,
      seed: now.microsecondsSinceEpoch,
    );
    final code = _generateInviteCode(now.microsecondsSinceEpoch);

    final match = ChallengeMatch(
      id: '',
      inviteCode: code,
      challengerUid: user.uid,
      challengerName: user.name,
      opponentUid: friendUid,
      opponentName: friendName,
      wordIds: words.map((w) => w.id).toList(growable: false),
      status: 'waiting',
      createdAt: now,
    );

    if (_useSupabase) {
      final inserted = await SupabaseBootstrap.client
          .from('challenges')
          .insert(<String, dynamic>{
            'invite_code': match.inviteCode,
            'challenger_uid': match.challengerUid,
            'challenger_name': match.challengerName,
            'opponent_uid': match.opponentUid,
            'opponent_name': match.opponentName,
            'word_ids': match.wordIds,
            'status': 'waiting',
          })
          .select()
          .single();
      return _challengeFromSupabaseRow(inserted);
    }

    final doc = await FirebaseFirestore.instance
        .collection('challenges')
        .add(match.toCreateMap());
    return ChallengeMatch(
      id: doc.id,
      inviteCode: match.inviteCode,
      challengerUid: match.challengerUid,
      challengerName: match.challengerName,
      opponentUid: match.opponentUid,
      opponentName: match.opponentName,
      wordIds: match.wordIds,
      status: match.status,
      createdAt: match.createdAt,
    );
  }

  @override
  Future<ChallengeMatch> joinChallengeByCode({
    required SpeakUpUser user,
    required String inviteCode,
  }) async {
    _ensureBackendConfigured();
    final normalized = inviteCode.trim().toUpperCase();
    if (normalized.isEmpty) {
      throw StateError('Please enter a valid challenge invite code.');
    }

    if (_useSupabase) {
      final client = SupabaseBootstrap.client;
      final row = await client
          .from('challenges')
          .select()
          .eq('invite_code', normalized)
          .maybeSingle();
      if (row == null) {
        throw StateError('No challenge found with code $normalized.');
      }
      final match = _challengeFromSupabaseRow(row);
      if (match.challengerUid != user.uid && match.opponentUid == null) {
        final updated = await client
            .from('challenges')
            .update(<String, dynamic>{
              'opponent_uid': user.uid,
              'opponent_name': user.name,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', match.id)
            .select()
            .single();
        return _challengeFromSupabaseRow(updated);
      }
      return match;
    }

    final snap = await FirebaseFirestore.instance
        .collection('challenges')
        .where('inviteCode', isEqualTo: normalized)
        .limit(1)
        .get();
    if (snap.docs.isEmpty) {
      throw StateError('No challenge found with code $normalized.');
    }
    final doc = snap.docs.first;
    return ChallengeMatch.fromMap(doc.id, doc.data());
  }

  @override
  Future<void> addFriend({
    required String uid,
    required String friendCodeOrUid,
  }) async {
    _ensureBackendConfigured();
    final trimmed = friendCodeOrUid.trim();
    if (trimmed.isEmpty || trimmed == uid) return;

    if (_useSupabase) {
      final client = SupabaseBootstrap.client;
      final row = await client
          .from('profiles')
          .select('friend_uids')
          .eq('id', uid)
          .maybeSingle();
      final current =
          (row?['friend_uids'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toSet()
            ..add(trimmed);
      await client
          .from('profiles')
          .update(<String, dynamic>{
            'friend_uids': current.toList(),
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', uid);
      return;
    }

    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'friendUids': FieldValue.arrayUnion([trimmed]),
    }, SetOptions(merge: true));
  }

  @override
  Future<RoundSubmissionResult> submitRound({
    required SpeakUpUser user,
    required List<WordRoundResult> wordResults,
    String? challengeId,
  }) async {
    _ensureBackendConfigured();
    _validateRoundClientInvariants(wordResults);

    if (_useSupabase) {
      return _submitRoundToSupabase(
        user: user,
        wordResults: wordResults,
        challengeId: challengeId,
      );
    }

    final callable = FirebaseFunctions.instance.httpsCallable(
      'submitPronounceScore',
    );
    final response = await callable.call<Map<String, dynamic>>({
      'wordResults': wordResults.map((w) => w.toCallableMap()).toList(),
      if (challengeId != null && challengeId.isNotEmpty)
        'challengeId': challengeId,
    });

    final data = response.data;
    ChallengeMatch? updatedChallenge;
    if (challengeId != null && challengeId.isNotEmpty) {
      final doc = await FirebaseFirestore.instance
          .collection('challenges')
          .doc(challengeId)
          .get();
      if (doc.exists && doc.data() != null) {
        updatedChallenge = ChallengeMatch.fromMap(doc.id, doc.data()!);
      }
    }

    return RoundSubmissionResult(
      roundTotal: (data['roundTotal'] as num?)?.toInt() ?? 0,
      averageScore: (data['averageScore'] as num?)?.toInt() ?? 0,
      dailyScore: (data['dailyScore'] as num?)?.toInt() ?? 0,
      weeklyScore: (data['weeklyScore'] as num?)?.toInt() ?? 0,
      updatedChallenge: updatedChallenge,
    );
  }

  void _validateRoundClientInvariants(List<WordRoundResult> wordResults) {
    if (wordResults.length != PronounceRules.wordsPerRound) {
      throw ArgumentError(
        'A round must contain exactly ${PronounceRules.wordsPerRound} words.',
      );
    }
    for (final w in wordResults) {
      if (!w.isLiveRecording) {
        throw ArgumentError('Only live recordings are permitted.');
      }
      if (w.score < 0 || w.score > 100) {
        throw ArgumentError('Word score must be between 0 and 100.');
      }
      if (w.retriesUsed < 0 || w.retriesUsed > PronounceRules.maxRetriesPerWord) {
        throw ArgumentError('Exceeded allowed retries per word.');
      }
    }
  }

  Future<RoundSubmissionResult> _submitRoundToSupabase({
    required SpeakUpUser user,
    required List<WordRoundResult> wordResults,
    String? challengeId,
  }) async {
    final client = SupabaseBootstrap.client;
    final now = _now();
    final todayKey = _utcDateKey(now);
    final weekKey = _isoWeekKey(now);
    final roundTotal = wordResults.fold<int>(0, (acc, w) => acc + w.score);
    final avg = (roundTotal / PronounceRules.wordsPerRound).round();
    final scoreMap = <String, int>{
      for (final w in wordResults) w.wordId: w.score,
    };

    final lbRow = await client
        .from('leaderboard')
        .select()
        .eq('uid', user.uid)
        .maybeSingle();

    final prevDaily =
        lbRow != null && lbRow['daily_date'] == todayKey
            ? (lbRow['daily_score'] as num?)?.toInt() ?? 0
            : 0;
    final prevWeekly =
        lbRow != null && lbRow['week_key'] == weekKey
            ? (lbRow['weekly_score'] as num?)?.toInt() ?? 0
            : 0;
    final prevBest = (lbRow?['best_round_score'] as num?)?.toInt() ?? 0;
    final prevGames = (lbRow?['games_played'] as num?)?.toInt() ?? 0;

    final nextDaily = prevDaily + roundTotal;
    final nextWeekly = prevWeekly + roundTotal;

    await client.from('leaderboard').upsert(<String, dynamic>{
      'uid': user.uid,
      'name': user.name,
      'college': user.college.trim(),
      'daily_date': todayKey,
      'daily_score': nextDaily,
      'week_key': weekKey,
      'weekly_score': nextWeekly,
      'best_round_score': math.max(prevBest, roundTotal),
      'games_played': prevGames + 1,
      'updated_at': now.toUtc().toIso8601String(),
    });

    await client.from('pronounce_rounds').insert(<String, dynamic>{
      'uid': user.uid,
      if (challengeId != null && challengeId.isNotEmpty)
        'challenge_id': challengeId,
      'word_scores': scoreMap,
      'round_total': roundTotal,
      'average_score': avg,
      'daily_date': todayKey,
      'week_key': weekKey,
    });

    ChallengeMatch? updatedChallenge;
    if (challengeId != null && challengeId.isNotEmpty) {
      final row = await client
          .from('challenges')
          .select()
          .eq('id', challengeId)
          .maybeSingle();
      if (row != null) {
        final current = _challengeFromSupabaseRow(row);
        final isChallenger = current.challengerUid == user.uid;
        final updates = <String, dynamic>{
          'updated_at': now.toUtc().toIso8601String(),
        };
        if (isChallenger) {
          updates['challenger_word_scores'] = scoreMap;
          updates['challenger_total'] = roundTotal;
          updates['challenger_submitted'] = true;
        } else {
          updates['opponent_uid'] = user.uid;
          updates['opponent_name'] = user.name;
          updates['opponent_word_scores'] = scoreMap;
          updates['opponent_total'] = roundTotal;
          updates['opponent_submitted'] = true;
        }

        final cSubmitted = isChallenger ? true : current.challengerSubmitted;
        final oSubmitted = !isChallenger ? true : current.opponentSubmitted;
        final cTotal = isChallenger ? roundTotal : current.challengerTotal;
        final oTotal = !isChallenger ? roundTotal : current.opponentTotal;

        if (cSubmitted && oSubmitted) {
          updates['status'] = 'completed';
          updates['winner_uid'] = cTotal > oTotal
              ? current.challengerUid
              : oTotal > cTotal
                  ? (current.opponentUid ?? user.uid)
                  : 'tie';
        } else {
          updates['status'] = 'in_progress';
        }

        final updatedRow = await client
            .from('challenges')
            .update(updates)
            .eq('id', challengeId)
            .select()
            .single();
        updatedChallenge = _challengeFromSupabaseRow(updatedRow);
      }
    }

    return RoundSubmissionResult(
      roundTotal: roundTotal,
      averageScore: avg,
      dailyScore: nextDaily,
      weeklyScore: nextWeekly,
      updatedChallenge: updatedChallenge,
    );
  }

  String _generateInviteCode(int seed) {
    final rng = math.Random(seed);
    final numPart = 1000 + rng.nextInt(9000);
    return 'SPK-$numPart';
  }

  String _utcDateKey(DateTime dt) {
    final u = dt.toUtc();
    return '${u.year.toString().padLeft(4, '0')}-'
        '${u.month.toString().padLeft(2, '0')}-'
        '${u.day.toString().padLeft(2, '0')}';
  }

  String _isoWeekKey(DateTime dt) {
    final u = DateTime.utc(dt.toUtc().year, dt.toUtc().month, dt.toUtc().day);
    final dayNum = u.weekday;
    final thursday = u.add(Duration(days: 4 - dayNum));
    final yearStart = DateTime.utc(thursday.year, 1, 1);
    final weekNo = ((thursday.difference(yearStart).inDays + 1) / 7).ceil();
    return '${thursday.year}-W${weekNo.toString().padLeft(2, '0')}';
  }
}
