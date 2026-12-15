import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Google AdMob banner configuration using official test ad unit IDs and
/// child-safe, non-personalized targeting for students.
abstract final class AdMobService {
  static bool _initialized = false;
  static InterstitialAd? _interstitialAd;
  static bool _isLoadingInterstitial = false;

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

  /// Official Google AdMob test interstitial unit IDs for page switches.
  static String get interstitialAdUnitId {
    if (kIsWeb) return '';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'ca-app-pub-3940256099942544/1033173712';
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return 'ca-app-pub-3940256099942544/4411468910';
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
    AdSize size = AdSize.banner,
    required VoidCallback onLoaded,
    required VoidCallback onFailed,
  }) {
    if (!_initialized || bannerAdUnitId.isEmpty) return null;

    return BannerAd(
      adUnitId: bannerAdUnitId,
      size: size,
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

  /// Preloads a child-safe interstitial ad for tab/page transitions.
  static void preloadInterstitialAd() {
    if (!_initialized ||
        interstitialAdUnitId.isEmpty ||
        _interstitialAd != null ||
        _isLoadingInterstitial) {
      return;
    }
    _isLoadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: interstitialAdUnitId,
      request: const AdRequest(nonPersonalizedAds: true),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _isLoadingInterstitial = false;
          _interstitialAd = ad;
        },
        onAdFailedToLoad: (_) {
          _isLoadingInterstitial = false;
          _interstitialAd = null;
        },
      ),
    );
  }

  /// Shows a preloaded full-screen interstitial ad if ready and preloads the next.
  static Future<bool> showInterstitialIfReady() async {
    final ad = _interstitialAd;
    if (ad == null) {
      preloadInterstitialAd();
      return false;
    }
    _interstitialAd = null;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        dismissedAd.dispose();
        preloadInterstitialAd();
      },
      onAdFailedToShowFullScreenContent: (failedAd, _) {
        failedAd.dispose();
        preloadInterstitialAd();
      },
    );
    await ad.show();
    return true;
  }
}
