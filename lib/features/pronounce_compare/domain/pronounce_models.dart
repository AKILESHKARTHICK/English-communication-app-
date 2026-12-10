import 'dart:math' as math;

/// Core rules enforced client- and server-side for Pronounce and Compare.
abstract final class PronounceRules {
  static const int wordsPerRound = 10;

  /// Each word allows 1 initial live attempt + 1 retry = 2 total attempts.
  static const int maxAttemptsPerWord = 2;
  static const int maxRetriesPerWord = maxAttemptsPerWord - 1;
}

/// Target pronunciation challenge word loaded from `pronounce_words`.
class PronounceWord {
  const PronounceWord({
    required this.id,
    required this.word,
    required this.phonetic,
    required this.tip,
    required this.example,
  });

  final String id;
  final String word;
  final String phonetic;
  final String tip;
  final String example;

  factory PronounceWord.fromMap(Map<String, dynamic> map) {
    return PronounceWord(
      id: (map['id'] ?? '').toString(),
      word: (map['word'] ?? '').toString(),
      phonetic: (map['phonetic'] ?? '').toString(),
      tip: (map['tip'] ?? '').toString(),
      example: (map['example'] ?? '').toString(),
    );
  }
}

/// Helper for selecting 10 words from a loaded database word bank.
abstract final class PronounceWordBank {
  /// Picks up to 10 words from [bank], matching explicit [wordIds] (for 1v1
  /// matches) or shuffled using [seed].
  static List<PronounceWord> pickRoundWords(
    List<PronounceWord> bank, {
    List<String>? wordIds,
    int? seed,
  }) {
    if (bank.isEmpty) return const <PronounceWord>[];

    if (wordIds != null && wordIds.isNotEmpty) {
      final byId = <String, PronounceWord>{
        for (final w in bank) w.id: w,
      };
      final resolved = wordIds
          .map((id) => byId[id])
          .whereType<PronounceWord>()
          .toList(growable: false);
      if (resolved.length == PronounceRules.wordsPerRound) {
        return resolved;
      }
    }

    final copy = List<PronounceWord>.from(bank);
    copy.shuffle(math.Random(seed));
    return copy.take(PronounceRules.wordsPerRound).toList(growable: false);
  }
}

/// Result recorded for a single word inside a 10-word round.
class WordRoundResult {
  const WordRoundResult({
    required this.wordId,
    required this.word,
    required this.transcript,
    required this.score,
    required this.retriesUsed,
    required this.durationMs,
    this.isLiveRecording = true,
  });

  final String wordId;
  final String word;
  final String transcript;
  final int score;
  final int retriesUsed;
  final int durationMs;
  final bool isLiveRecording;

  Map<String, dynamic> toCallableMap() {
    return <String, dynamic>{
      'wordId': wordId,
      'score': score,
      'retriesUsed': retriesUsed,
      'durationMs': durationMs,
      'isLiveRecording': isLiveRecording,
    };
  }
}

enum LeaderboardScope {
  friends('Friends'),
  college('College'),
  allIndia('All India');

  const LeaderboardScope(this.label);
  final String label;
}

enum LeaderboardPeriod {
  daily('Daily'),
  weekly('Weekly');

  const LeaderboardPeriod(this.label);
  final String label;
}

/// Leaderboard entry stored in Firestore collection `leaderboard`.
class PronounceLeaderboardEntry {
  const PronounceLeaderboardEntry({
    required this.uid,
    required this.name,
    required this.college,
    required this.dailyScore,
    required this.weeklyScore,
    required this.bestRoundScore,
    required this.gamesPlayed,
    this.isFriend = false,
    this.isCurrentUser = false,
  });

  final String uid;
  final String name;
  final String college;
  final int dailyScore;
  final int weeklyScore;
  final int bestRoundScore;
  final int gamesPlayed;
  final bool isFriend;
  final bool isCurrentUser;

  int scoreFor(LeaderboardPeriod period) =>
      period == LeaderboardPeriod.daily ? dailyScore : weeklyScore;

  PronounceLeaderboardEntry copyWith({
    int? dailyScore,
    int? weeklyScore,
    int? bestRoundScore,
    int? gamesPlayed,
    bool? isFriend,
    bool? isCurrentUser,
  }) {
    return PronounceLeaderboardEntry(
      uid: uid,
      name: name,
      college: college,
      dailyScore: dailyScore ?? this.dailyScore,
      weeklyScore: weeklyScore ?? this.weeklyScore,
      bestRoundScore: bestRoundScore ?? this.bestRoundScore,
      gamesPlayed: gamesPlayed ?? this.gamesPlayed,
      isFriend: isFriend ?? this.isFriend,
      isCurrentUser: isCurrentUser ?? this.isCurrentUser,
    );
  }

  factory PronounceLeaderboardEntry.fromMap(
    Map<String, dynamic> map, {
    required String currentUid,
    required Set<String> friendUids,
    required String currentDailyKey,
    required String currentWeekKey,
  }) {
    final uid = (map['uid'] as String?) ?? '';
    final dailyDate = map['dailyDate'] as String?;
    final weekKey = map['weekKey'] as String?;

    return PronounceLeaderboardEntry(
      uid: uid,
      name: (map['name'] as String?) ?? 'Student',
      college: (map['college'] as String?) ?? 'All India',
      dailyScore: dailyDate == currentDailyKey
          ? (map['dailyScore'] as num?)?.toInt() ?? 0
          : 0,
      weeklyScore: weekKey == currentWeekKey
          ? (map['weeklyScore'] as num?)?.toInt() ?? 0
          : 0,
      bestRoundScore: (map['bestRoundScore'] as num?)?.toInt() ?? 0,
      gamesPlayed: (map['gamesPlayed'] as num?)?.toInt() ?? 0,
      isFriend: friendUids.contains(uid) || uid == currentUid,
      isCurrentUser: uid == currentUid,
    );
  }
}

/// 1v1 Pronounce and Compare challenge where both players speak the same
/// 10 words and the higher total score wins.
class ChallengeMatch {
  const ChallengeMatch({
    required this.id,
    required this.inviteCode,
    required this.challengerUid,
    required this.challengerName,
    this.opponentUid,
    this.opponentName,
    required this.wordIds,
    this.challengerWordScores = const <String, int>{},
    this.opponentWordScores = const <String, int>{},
    this.challengerTotal = 0,
    this.opponentTotal = 0,
    this.challengerSubmitted = false,
    this.opponentSubmitted = false,
    required this.status,
    this.winnerUid,
    required this.createdAt,
  });

  final String id;
  final String inviteCode;
  final String challengerUid;
  final String challengerName;
  final String? opponentUid;
  final String? opponentName;
  final List<String> wordIds;
  final Map<String, int> challengerWordScores;
  final Map<String, int> opponentWordScores;
  final int challengerTotal;
  final int opponentTotal;
  final bool challengerSubmitted;
  final bool opponentSubmitted;

  /// `'waiting'`, `'in_progress'`, or `'completed'`.
  final String status;

  /// Winner UID, `'tie'`, or `null` while incomplete.
  final String? winnerUid;
  final DateTime createdAt;

  bool get isCompleted => status == 'completed';

  bool hasUserSubmitted(String uid) {
    if (uid == challengerUid) return challengerSubmitted;
    if (uid == opponentUid) return opponentSubmitted;
    return false;
  }

  ChallengeMatch copyWith({
    String? opponentUid,
    String? opponentName,
    Map<String, int>? challengerWordScores,
    Map<String, int>? opponentWordScores,
    int? challengerTotal,
    int? opponentTotal,
    bool? challengerSubmitted,
    bool? opponentSubmitted,
    String? status,
    String? winnerUid,
  }) {
    return ChallengeMatch(
      id: id,
      inviteCode: inviteCode,
      challengerUid: challengerUid,
      challengerName: challengerName,
      opponentUid: opponentUid ?? this.opponentUid,
      opponentName: opponentName ?? this.opponentName,
      wordIds: wordIds,
      challengerWordScores: challengerWordScores ?? this.challengerWordScores,
      opponentWordScores: opponentWordScores ?? this.opponentWordScores,
      challengerTotal: challengerTotal ?? this.challengerTotal,
      opponentTotal: opponentTotal ?? this.opponentTotal,
      challengerSubmitted: challengerSubmitted ?? this.challengerSubmitted,
      opponentSubmitted: opponentSubmitted ?? this.opponentSubmitted,
      status: status ?? this.status,
      winnerUid: winnerUid ?? this.winnerUid,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'inviteCode': inviteCode,
      'challengerUid': challengerUid,
      'challengerName': challengerName,
      'opponentUid': opponentUid,
      'opponentName': opponentName,
      'wordIds': wordIds,
      'challengerWordScores': challengerWordScores,
      'opponentWordScores': opponentWordScores,
      'challengerTotal': 0,
      'opponentTotal': 0,
      'challengerSubmitted': false,
      'opponentSubmitted': false,
      'status': 'waiting',
      'winnerUid': null,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory ChallengeMatch.fromMap(String id, Map<String, dynamic> map) {
    final rawWords = map['wordIds'] as List<dynamic>? ?? const <dynamic>[];
    final cScores = <String, int>{};
    final rawC = map['challengerWordScores'];
    if (rawC is Map) {
      rawC.forEach((k, v) {
        if (k is String && v is num) cScores[k] = v.toInt();
      });
    }
    final oScores = <String, int>{};
    final rawO = map['opponentWordScores'];
    if (rawO is Map) {
      rawO.forEach((k, v) {
        if (k is String && v is num) oScores[k] = v.toInt();
      });
    }

    return ChallengeMatch(
      id: id,
      inviteCode: (map['inviteCode'] as String?) ?? '',
      challengerUid: (map['challengerUid'] as String?) ?? '',
      challengerName: (map['challengerName'] as String?) ?? 'Player 1',
      opponentUid: map['opponentUid'] as String?,
      opponentName: map['opponentName'] as String?,
      wordIds: rawWords.map((e) => e.toString()).toList(growable: false),
      challengerWordScores: cScores,
      opponentWordScores: oScores,
      challengerTotal: (map['challengerTotal'] as num?)?.toInt() ?? 0,
      opponentTotal: (map['opponentTotal'] as num?)?.toInt() ?? 0,
      challengerSubmitted: (map['challengerSubmitted'] as bool?) ?? false,
      opponentSubmitted: (map['opponentSubmitted'] as bool?) ?? false,
      status: (map['status'] as String?) ?? 'waiting',
      winnerUid: map['winnerUid'] as String?,
      createdAt:
          DateTime.tryParse((map['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// Summary returned after submitting a 10-word round to the backend.
class RoundSubmissionResult {
  const RoundSubmissionResult({
    required this.roundTotal,
    required this.averageScore,
    required this.dailyScore,
    required this.weeklyScore,
    this.updatedChallenge,
  });

  final int roundTotal;
  final int averageScore;
  final int dailyScore;
  final int weeklyScore;
  final ChallengeMatch? updatedChallenge;
}
