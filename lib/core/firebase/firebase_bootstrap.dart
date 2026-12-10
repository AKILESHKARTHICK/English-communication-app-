import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Safe Firebase initializer that skips initialization when Firebase platform
/// config files (`google-services.json`, `GoogleService-Info.plist`, or
/// `firebase_options.dart`) are not present.
abstract final class FirebaseBootstrap {
  static bool _isInitialized = false;

  /// Whether Firebase initialized successfully in the current environment.
  static bool get isInitialized => _isInitialized;

  /// Attempts to initialize Firebase Core, Crashlytics, Analytics, and Messaging.
  static Future<bool> initialize() async {
    try {
      await Firebase.initializeApp();

      // Forward Flutter framework errors to Crashlytics when initialized.
      FlutterError.onError =
          FirebaseCrashlytics.instance.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };

      // Enable local Firestore persistence so cached plans & progress work offline.
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
      );

      // Touch Analytics and Messaging instances so default setup is verified.
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(!kDebugMode);
      await FirebaseMessaging.instance.setAutoInitEnabled(true);

      _isInitialized = true;
      return true;
    } catch (error) {
      debugPrint('Firebase initialization skipped (not configured): $error');
      _isInitialized = false;
      return false;
    }
  }
}
