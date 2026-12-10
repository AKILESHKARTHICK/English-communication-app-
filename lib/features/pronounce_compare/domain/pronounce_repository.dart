import '../../auth/domain/auth_user.dart';
import 'pronounce_models.dart';

/// Repository handling Friends/College/All India leaderboards, 1v1 challenges,
/// word bank loading, and validated round score submission.
abstract class PronounceCompareRepository {
  Future<List<PronounceWord>> fetchWordBank();

  Future<List<PronounceLeaderboardEntry>> fetchLeaderboard({
    required SpeakUpUser user,
    required LeaderboardScope scope,
    required LeaderboardPeriod period,
  });

  Future<List<ChallengeMatch>> fetchChallenges(String uid);

  Future<ChallengeMatch> createChallenge({
    required SpeakUpUser user,
    String? friendUid,
    String? friendName,
  });

  Future<ChallengeMatch> joinChallengeByCode({
    required SpeakUpUser user,
    required String inviteCode,
  });

  Future<void> addFriend({
    required String uid,
    required String friendCodeOrUid,
  });

  Future<RoundSubmissionResult> submitRound({
    required SpeakUpUser user,
    required List<WordRoundResult> wordResults,
    String? challengeId,
  });
}
