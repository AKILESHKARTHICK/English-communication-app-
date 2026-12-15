import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../core/ads/ad_mob_service.dart';
import '../../core/constants/app_colors.dart';
import '../../core/network/connectivity_service.dart';
import '../../features/auth/presentation/auth_controller.dart';

/// Persistent Material 3 bottom navigation shell for SpeakUp's 5 core tabs,
/// non-blocking offline status banner, and large page-switch ads for free users.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({
    super.key,
    required this.navigationShell,
  });

  /// GoRouter shell controller preserving state across tab branches.
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  static const List<NavigationDestination> _destinations = [
    NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home_rounded),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.mic_none_rounded),
      selectedIcon: Icon(Icons.mic_rounded),
      label: 'Speaking',
    ),
    NavigationDestination(
      icon: Icon(Icons.assignment_outlined),
      selectedIcon: Icon(Icons.assignment_rounded),
      label: 'Test',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights_rounded),
      label: 'Progress',
    ),
    NavigationDestination(
      icon: Icon(Icons.person_outline_rounded),
      selectedIcon: Icon(Icons.person_rounded),
      label: 'Profile',
    ),
  ];

  bool _isAdModalOpen = false;

  @override
  void initState() {
    super.initState();
    AdMobService.preloadInterstitialAd();
  }

  Future<void> _onDestinationSelected(int index) async {
    final previousIndex = widget.navigationShell.currentIndex;
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == previousIndex,
    );

    if (index == previousIndex || _isAdModalOpen) return;
    final user = ref.read(authStateProvider).valueOrNull?.user;
    final isPremium = user?.isPremium ?? false;
    if (isPremium || user == null) return;

    await _showPageSwitchAd();
  }

  Future<void> _showPageSwitchAd() async {
    if (!mounted || _isAdModalOpen) return;
    _isAdModalOpen = true;
    try {
      final showedNativeInterstitial =
          await AdMobService.showInterstitialIfReady();
      if (showedNativeInterstitial || !mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.65),
        builder: (dialogContext) => _LargePageSwitchAdDialog(
          onUpgradeTap: () {
            Navigator.of(dialogContext).pop();
            if (mounted) {
              widget.navigationShell.goBranch(4);
            }
          },
          onCloseTap: () => Navigator.of(dialogContext).pop(),
        ),
      );
    } finally {
      _isAdModalOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.watch(isOnlineProvider).valueOrNull ?? true;
    final isPremium =
        ref.watch(authStateProvider).valueOrNull?.user.isPremium ?? false;
    if (!isPremium) {
      AdMobService.preloadInterstitialAd();
    }

    return Scaffold(
      body: Column(
        children: [
          if (!isOnline)
            Material(
              key: const Key('offline_status_banner'),
              color: AppColors.orangeContainer,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.wifi_off_rounded,
                        size: 18,
                        color: AppColors.onOrangeContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'You are offline. Local speaking & tests work; AI coach & leaderboard will sync when online.',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.onOrangeContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const Key('offline_retry_button'),
                        onPressed: () => ref.invalidate(isOnlineProvider),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.onOrangeContainer,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Retry',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: widget.navigationShell),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: _onDestinationSelected,
        destinations: _destinations,
      ),
    );
  }
}

class _LargePageSwitchAdDialog extends StatefulWidget {
  const _LargePageSwitchAdDialog({
    required this.onUpgradeTap,
    required this.onCloseTap,
  });

  final VoidCallback onUpgradeTap;
  final VoidCallback onCloseTap;

  @override
  State<_LargePageSwitchAdDialog> createState() =>
      _LargePageSwitchAdDialogState();
}

class _LargePageSwitchAdDialogState extends State<_LargePageSwitchAdDialog> {
  BannerAd? _mediumRectAd;
  bool _isAdLoaded = false;

  @override
  void initState() {
    super.initState();
    final ad = AdMobService.createChildSafeBannerAd(
      size: AdSize.mediumRectangle,
      onLoaded: () {
        if (mounted) setState(() => _isAdLoaded = true);
      },
      onFailed: () {
        if (mounted) {
          setState(() {
            _isAdLoaded = false;
            _mediumRectAd = null;
          });
        }
      },
    );
    if (ad != null) {
      _mediumRectAd = ad..load();
    }
  }

  @override
  void dispose() {
    _mediumRectAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Dialog(
      key: const Key('page_switch_ad_dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.orangeContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Sponsored Ad',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.onOrangeContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('page_switch_ad_close_button'),
                    tooltip: 'Close ad',
                    onPressed: widget.onCloseTap,
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.surfaceVariant,
                      foregroundColor: AppColors.primary,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 22),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_isAdLoaded && _mediumRectAd != null)
                Center(
                  child: SizedBox(
                    width: _mediumRectAd!.size.width.toDouble(),
                    height: _mediumRectAd!.size.height.toDouble(),
                    child: AdWidget(ad: _mediumRectAd!),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.primary, AppColors.tealText],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.workspace_premium_rounded,
                        color: AppColors.highlightOrange,
                        size: 40,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Go Ad-Free with SpeakUp Plus',
                        style: textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Remove page-switch ads, unlock unlimited AI Personal Assistant coaching 24/7, and download full PDF progress reports.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.90),
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              FilledButton(
                key: const Key('page_switch_ad_upgrade_button'),
                onPressed: widget.onUpgradeTap,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accentTeal,
                  foregroundColor: AppColors.onAccentTeal,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Remove Ads • Go Premium'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
