import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/pronounce_models.dart';
import 'pronounce_compare_controller.dart';

/// Leaderboard (`Friends`, `College`, `All India`) + 1v1 Challenge Hub.
class PronounceLeaderboardScreen extends ConsumerWidget {
  const PronounceLeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lbState = ref.watch(pronounceLeaderboardProvider);
    final userUid = ref.watch(authStateProvider).valueOrNull?.user.uid ?? 'guest';
    final textTheme = Theme.of(context).textTheme;

    ref.listen<PronounceLeaderboardState>(pronounceLeaderboardProvider, (
      prev,
      next,
    ) {
      if (next.errorMessage != null &&
          next.errorMessage != prev?.errorMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(next.errorMessage!),
              backgroundColor: AppColors.error,
            ),
          );
        ref.read(pronounceLeaderboardProvider.notifier).clearMessages();
      } else if (next.statusMessage != null &&
          next.statusMessage != prev?.statusMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(next.statusMessage!),
              backgroundColor: AppColors.primary,
            ),
          );
        ref.read(pronounceLeaderboardProvider.notifier).clearMessages();
      }
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Pronounce and Compare',
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: AppColors.border),
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.accentTeal,
        onRefresh: () =>
            ref.read(pronounceLeaderboardProvider.notifier).load(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            _PlayHeroCard(
              onPlaySolo: () => context.push(AppRoutes.pronounceGame),
              onCreateChallenge: () => _handleCreateChallenge(context, ref),
              onJoinByCode: () => _showJoinChallengeDialog(context, ref),
            ),
            const SizedBox(height: 20),
            if (lbState.challenges.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '1v1 Challenges',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('join_challenge_code_button'),
                    onPressed: () => _showJoinChallengeDialog(context, ref),
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: const Text('Join by code'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final match in lbState.challenges) ...[
                _ChallengeCard(
                  match: match,
                  currentUid: userUid,
                  onPlayChallenge: () => context.push(
                    AppRoutes.pronounceGame,
                    extra: match,
                  ),
                  onShareInvite: () => SharePlus.instance.share(
                    ShareParams(
                      text:
                          'Challenge me on SpeakUp Pronounce & Compare! Use invite code ${match.inviteCode} to play the exact same 10 words.',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 12),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Leaderboard',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                _PeriodToggle(
                  period: lbState.period,
                  onChanged: (p) => ref
                      .read(pronounceLeaderboardProvider.notifier)
                      .setPeriod(p),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _ScopeTabs(
              selectedScope: lbState.scope,
              onSelectScope: (scope) => ref
                  .read(pronounceLeaderboardProvider.notifier)
                  .setScope(scope),
            ),
            const SizedBox(height: 14),
            if (lbState.scope == LeaderboardScope.friends)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('add_friend_button'),
                  onPressed: () => _showAddFriendDialog(context, ref),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('Add friend by ID'),
                ),
              ),
            _UserRankBanner(
              rank: lbState.currentUserRank,
              score: lbState.currentUserScore,
              scopeLabel: lbState.scope.label,
              periodLabel: lbState.period.label,
            ),
            const SizedBox(height: 12),
            if (lbState.isLoading && lbState.entries.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.accentTeal),
                ),
              )
            else if (lbState.errorMessage != null && lbState.entries.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Text(
                      lbState.errorMessage!,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => ref
                          .read(pronounceLeaderboardProvider.notifier)
                          .load(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (lbState.entries.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Text(
                  'No scores yet - be the first!',
                  textAlign: TextAlign.center,
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < lbState.entries.length; i++) ...[
                      if (i > 0)
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: AppColors.border,
                        ),
                      _LeaderboardEntryRow(
                        rank: i + 1,
                        entry: lbState.entries[i],
                        period: lbState.period,
                        onChallengePeer: lbState.entries[i].isCurrentUser
                            ? null
                            : () => _handleCreateChallenge(
                                  context,
                                  ref,
                                  friendUid: lbState.entries[i].uid,
                                  friendName: lbState.entries[i].name,
                                ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleCreateChallenge(
    BuildContext context,
    WidgetRef ref, {
    String? friendUid,
    String? friendName,
  }) async {
    final match = await ref
        .read(pronounceLeaderboardProvider.notifier)
        .createChallenge(friendUid: friendUid, friendName: friendName);
    if (match == null || !context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('1v1 Challenge Ready!'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              friendName != null
                  ? 'Challenge created for $friendName. Share code ${match.inviteCode} so you both speak the exact same 10 words.'
                  : 'Share invite code ${match.inviteCode} with a friend so both of you pronounce the exact same 10 words. Higher total wins!',
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.tealContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                match.inviteCode,
                textAlign: TextAlign.center,
                style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                  color: AppColors.onTealContainer,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              SharePlus.instance.share(
                ShareParams(
                  text:
                      'Beat my SpeakUp pronunciation score! Enter invite code ${match.inviteCode} in Pronounce & Compare.',
                ),
              );
            },
            icon: const Icon(Icons.share_rounded, size: 18),
            label: const Text('Invite friend'),
          ),
          FilledButton(
            key: const Key('start_created_challenge_button'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              context.push(AppRoutes.pronounceGame, extra: match);
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentTeal,
              foregroundColor: AppColors.onAccentTeal,
            ),
            child: const Text('Play my 10 words'),
          ),
        ],
      ),
    );
  }

  Future<void> _showJoinChallengeDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final codeController = TextEditingController();
    final joined = await showDialog<ChallengeMatch?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Join 1v1 Challenge'),
        content: TextField(
          key: const Key('join_code_input'),
          controller: codeController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Invite code',
            hintText: 'e.g. SPK-2026',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_join_code_button'),
            onPressed: () async {
              final match = await ref
                  .read(pronounceLeaderboardProvider.notifier)
                  .joinChallenge(codeController.text);
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop(match);
              }
            },
            child: const Text('Join & Play'),
          ),
        ],
      ),
    );
    if (joined != null && context.mounted) {
      await context.push(AppRoutes.pronounceGame, extra: joined);
    }
  }

  Future<void> _showAddFriendDialog(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final friendUid = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add a friend'),
        content: TextField(
          key: const Key('add_friend_uid_input'),
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Friend ID',
            hintText: 'Enter your friend\'s SpeakUp ID',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (friendUid != null && friendUid.isNotEmpty) {
      await ref
          .read(pronounceLeaderboardProvider.notifier)
          .addFriend(friendUid);
    }
  }
}

class _PlayHeroCard extends StatelessWidget {
  const _PlayHeroCard({
    required this.onPlaySolo,
    required this.onCreateChallenge,
    required this.onJoinByCode,
  });

  final VoidCallback onPlaySolo;
  final VoidCallback onCreateChallenge;
  final VoidCallback onJoinByCode;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.tealText],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '10-Word Pronunciation Battle',
            style: textTheme.titleLarge?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Live microphone scoring (0–100 per word) with max 1 retry per word.',
            style: textTheme.bodySmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('start_solo_round_button'),
                  onPressed: onPlaySolo,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.highlightOrange,
                    foregroundColor: const Color(0xFF2F1400),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.mic_rounded, size: 20),
                  label: const Text(
                    'Play Round',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('create_1v1_challenge_button'),
                  onPressed: onCreateChallenge,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white70, width: 1.4),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.sports_mma_rounded, size: 19),
                  label: const Text(
                    '1v1 Invite',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({
    required this.match,
    required this.currentUid,
    required this.onPlayChallenge,
    required this.onShareInvite,
  });

  final ChallengeMatch match;
  final String currentUid;
  final VoidCallback onPlayChallenge;
  final VoidCallback onShareInvite;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final iSubmitted = match.hasUserSubmitted(currentUid);
    final opponentLabel = match.challengerUid == currentUid
        ? (match.opponentName ?? 'Open invite (${match.inviteCode})')
        : match.challengerName;

    String statusText;
    Color statusBg;
    Color statusFg;

    if (match.isCompleted) {
      if (match.winnerUid == 'tie') {
        statusText =
            'Tie match · ${match.challengerTotal} - ${match.opponentTotal}';
        statusBg = AppColors.primaryContainer;
        statusFg = AppColors.primary;
      } else if (match.winnerUid == currentUid) {
        statusText =
            'You won! ${match.challengerTotal} vs ${match.opponentTotal}';
        statusBg = AppColors.tealContainer;
        statusFg = AppColors.onTealContainer;
      } else {
        statusText =
            '$opponentLabel won · ${match.challengerTotal} vs ${match.opponentTotal}';
        statusBg = AppColors.orangeContainer;
        statusFg = AppColors.onOrangeContainer;
      }
    } else if (!iSubmitted) {
      statusText = 'Your turn · Same 10 words (${match.inviteCode})';
      statusBg = AppColors.orangeContainer;
      statusFg = AppColors.onOrangeContainer;
    } else {
      statusText = 'Waiting for $opponentLabel (${match.inviteCode})';
      statusBg = AppColors.surfaceVariant;
      statusFg = AppColors.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.tealContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.people_alt_rounded,
              color: AppColors.tealText,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '1v1 vs $opponentLabel',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    statusText,
                    style: textTheme.labelSmall?.copyWith(
                      color: statusFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!iSubmitted && !match.isCompleted)
            FilledButton(
              key: Key('accept_challenge_${match.inviteCode}'),
              onPressed: onPlayChallenge,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentTeal,
                foregroundColor: AppColors.onAccentTeal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: const Text('Play'),
            )
          else if (!match.isCompleted)
            IconButton(
              onPressed: onShareInvite,
              icon: const Icon(Icons.share_rounded, color: AppColors.primary),
              tooltip: 'Share invite code',
            ),
        ],
      ),
    );
  }
}

class _ScopeTabs extends StatelessWidget {
  const _ScopeTabs({
    required this.selectedScope,
    required this.onSelectScope,
  });

  final LeaderboardScope selectedScope;
  final ValueChanged<LeaderboardScope> onSelectScope;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: LeaderboardScope.values
            .map((scope) {
              final selected = scope == selectedScope;
              return Expanded(
                child: InkWell(
                  key: Key('scope_tab_${scope.name}'),
                  onTap: () => onSelectScope(scope),
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: selected ? AppColors.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      scope.label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected ? Colors.white : AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}

class _PeriodToggle extends StatelessWidget {
  const _PeriodToggle({
    required this.period,
    required this.onChanged,
  });

  final LeaderboardPeriod period;
  final ValueChanged<LeaderboardPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<LeaderboardPeriod>(
      segments: const [
        ButtonSegment(value: LeaderboardPeriod.daily, label: Text('Daily')),
        ButtonSegment(value: LeaderboardPeriod.weekly, label: Text('Weekly')),
      ],
      selected: <LeaderboardPeriod>{period},
      onSelectionChanged: (set) {
        if (set.isNotEmpty) onChanged(set.first);
      },
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        textStyle: WidgetStatePropertyAll(
          Theme.of(context).textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _UserRankBanner extends StatelessWidget {
  const _UserRankBanner({
    required this.rank,
    required this.score,
    required this.scopeLabel,
    required this.periodLabel,
  });

  final int? rank;
  final int score;
  final String scopeLabel;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final rankLabel = rank != null ? '#$rank' : 'Unranked';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.tealContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '$scopeLabel · $periodLabel rank: $rankLabel',
            style: textTheme.labelLarge?.copyWith(
              color: AppColors.onTealContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '$score pts',
            style: textTheme.labelLarge?.copyWith(
              color: AppColors.tealText,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _LeaderboardEntryRow extends StatelessWidget {
  const _LeaderboardEntryRow({
    required this.rank,
    required this.entry,
    required this.period,
    this.onChallengePeer,
  });

  final int rank;
  final PronounceLeaderboardEntry entry;
  final LeaderboardPeriod period;
  final VoidCallback? onChallengePeer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (badgeBg, badgeFg) = switch (rank) {
      1 => (AppColors.highlightOrange, const Color(0xFF2F1400)),
      2 => (AppColors.primaryContainer, AppColors.primary),
      3 => (AppColors.orangeContainer, AppColors.onOrangeContainer),
      _ => (AppColors.surfaceVariant, AppColors.textSecondary),
    };

    return Container(
      color: entry.isCurrentUser
          ? AppColors.tealContainer.withValues(alpha: 0.35)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: badgeBg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              '$rank',
              style: textTheme.labelMedium?.copyWith(
                color: badgeFg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.name,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    if (entry.isCurrentUser) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentTeal,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'You',
                          style: textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  entry.college,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${entry.scoreFor(period)} pts',
            style: textTheme.titleSmall?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (onChallengePeer != null) ...[
            const SizedBox(width: 4),
            IconButton(
              onPressed: onChallengePeer,
              icon: const Icon(
                Icons.sports_mma_outlined,
                size: 20,
                color: AppColors.tealText,
              ),
              tooltip: 'Challenge ${entry.name} (1v1)',
            ),
          ],
        ],
      ),
    );
  }
}
