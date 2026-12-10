import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../../core/ads/ad_mob_service.dart';
import '../../../../core/constants/app_colors.dart';

/// Child-safe, non-personalized Google AdMob banner slot for free users.
///
/// Renders only when a live [BannerAd] loads on Android/iOS (no fake
/// placeholder banner is shown on unsupported platforms).
class AdBannerSlot extends StatefulWidget {
  const AdBannerSlot({
    super.key,
    required this.onRemoveAdsTap,
  });

  final VoidCallback onRemoveAdsTap;

  @override
  State<AdBannerSlot> createState() => _AdBannerSlotState();
}

class _AdBannerSlotState extends State<AdBannerSlot> {
  BannerAd? _bannerAd;
  bool _isAdLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadBannerAd();
  }

  void _loadBannerAd() {
    final ad = AdMobService.createChildSafeBannerAd(
      onLoaded: () {
        if (mounted) {
          setState(() => _isAdLoaded = true);
        }
      },
      onFailed: () {
        if (mounted) {
          setState(() {
            _isAdLoaded = false;
            _bannerAd = null;
          });
        }
      },
    );
    if (ad != null) {
      _bannerAd = ad..load();
    }
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    if (!_isAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }

    return Column(
      key: const Key('home_banner_ad_slot'),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: _bannerAd!.size.width.toDouble(),
          height: _bannerAd!.size.height.toDouble(),
          child: AdWidget(ad: _bannerAd!),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          key: const Key('remove_ads_button'),
          onTap: widget.onRemoveAdsTap,
          child: Text(
            'Remove ads',
            style: textTheme.labelSmall?.copyWith(
              color: AppColors.tealText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
