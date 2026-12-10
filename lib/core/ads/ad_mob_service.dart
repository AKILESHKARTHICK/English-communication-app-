import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Google AdMob banner configuration using official test ad unit IDs and
/// child-safe, non-personalized targeting for students.
abstract final class AdMobService {
  static bool _initialized = false;

  /// Official Google AdMob test banner unit IDs.
  /// Replace with production unit IDs before Play Store / App Store release.
  static String get bannerAdUnitId {
    if (kIsWeb) return '';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'ca-app-pub-3940256099942544/6300978111';
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return 'ca-app-pub-3940256099942544/2934735716';
    }
    return '';
  }

  /// Whether Google Mobile Ads is supported and initialized on this platform.
  static bool get isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Initializes AdMob with child-directed, G-rated, non-personalized settings.
  static Future<void> initialize() async {
    if (_initialized || !isSupportedPlatform) return;
    try {
      await MobileAds.instance.updateRequestConfiguration(
        RequestConfiguration(
          maxAdContentRating: MaxAdContentRating.g,
          ageRestrictedTreatment: AgeRestrictedTreatment.child,
        ),
      );
      await MobileAds.instance.initialize();
      _initialized = true;
    } catch (error) {
      debugPrint('AdMob initialization skipped: $error');
    }
  }

  /// Creates a non-personalized, child-safe [BannerAd] for free users.
  static BannerAd? createChildSafeBannerAd({
    required VoidCallback onLoaded,
    required VoidCallback onFailed,
  }) {
    if (!_initialized || bannerAdUnitId.isEmpty) return null;

    return BannerAd(
      adUnitId: bannerAdUnitId,
      size: AdSize.banner,
      request: const AdRequest(nonPersonalizedAds: true),
      listener: BannerAdListener(
        onAdLoaded: (_) => onLoaded(),
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          onFailed();
        },
      ),
    );
  }
}
