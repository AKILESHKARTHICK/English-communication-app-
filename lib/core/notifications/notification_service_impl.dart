import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../firebase/firebase_bootstrap.dart';
import 'notification_models.dart';

/// Top-level Firebase Cloud Messaging background isolate handler.
@pragma('vm:entry-point')
Future<void> speakUpFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  // Firebase initializes automatically in background isolates when configured.
  debugPrint('FCM background message received: ${message.messageId}');
}

/// Production notification service powered by `firebase_messaging` and
/// `flutter_local_notifications`.
class SpeakUpNotificationService implements NotificationService {
  SpeakUpNotificationService({
    FlutterLocalNotificationsPlugin? localPlugin,
  }) : _localPlugin = localPlugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _localPlugin;
  bool _initialized = false;
  bool _timeZonesReady = false;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;
  void Function(String route)? _onNotificationTap;

  @override
  Future<void> initialize({
    void Function(String route)? onNotificationTap,
  }) async {
    _onNotificationTap = onNotificationTap;
    if (_initialized) return;
    if (kIsWeb) {
      _initialized = true;
      return;
    }
    _ensureTimeZones();

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinInit = DarwinInitializationSettings(
      // Permission is requested explicitly with rationale UI, never on cold boot.
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
    );

    try {
      await _localPlugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final route = response.payload;
          if (route != null && route.isNotEmpty) {
            _onNotificationTap?.call(route);
          }
        },
      );

      final androidPlugin = _localPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            SpeakUpNotificationIds.channelId,
            SpeakUpNotificationIds.channelName,
            description: SpeakUpNotificationIds.channelDescription,
            importance: Importance.high,
          ),
        );
      }

      if (FirebaseBootstrap.isInitialized) {
        await _setupFirebaseMessaging();
      }
      _initialized = true;
    } catch (error) {
      debugPrint('Notification initialization skipped: $error');
    }
  }

  Future<void> _setupFirebaseMessaging() async {
    final messaging = FirebaseMessaging.instance;
    FirebaseMessaging.onBackgroundMessage(
      speakUpFirebaseMessagingBackgroundHandler,
    );

    await messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    await _foregroundMessageSubscription?.cancel();
    _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen((
      message,
    ) async {
      final notification = message.notification;
      if (notification == null) return;
      final route = message.data['route'] as String? ?? '/home';
      await _localPlugin.show(
        id:
            SpeakUpNotificationIds.fcmForegroundBase +
            (message.messageId?.hashCode.abs() ?? 0) % 1000,
        title: notification.title ?? 'SpeakUp',
        body: notification.body ?? '',
        notificationDetails: _notificationDetails(),
        payload: route,
      );
    });

    await _openedAppSubscription?.cancel();
    _openedAppSubscription = FirebaseMessaging.onMessageOpenedApp.listen((
      message,
    ) {
      final route = message.data['route'] as String? ?? '/home';
      _onNotificationTap?.call(route);
    });

    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      final route = initialMessage.data['route'] as String? ?? '/home';
      _onNotificationTap?.call(route);
    }
  }

  @override
  Future<NotificationPermissionOutcome> checkPermission() async {
    if (kIsWeb) return NotificationPermissionOutcome.denied;
    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isProvisional) {
        return NotificationPermissionOutcome.granted;
      }
      if (status.isPermanentlyDenied) {
        return NotificationPermissionOutcome.permanentlyDenied;
      }
      return NotificationPermissionOutcome.denied;
    } catch (_) {
      return NotificationPermissionOutcome.denied;
    }
  }

  @override
  Future<NotificationPermissionOutcome> requestPermission() async {
    if (kIsWeb) return NotificationPermissionOutcome.denied;
    try {
      final status = await Permission.notification.request();

      if (FirebaseBootstrap.isInitialized) {
        await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _localPlugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true);
      }

      if (status.isGranted || status.isProvisional) {
        return NotificationPermissionOutcome.granted;
      }
      if (status.isPermanentlyDenied) {
        return NotificationPermissionOutcome.permanentlyDenied;
      }
      return NotificationPermissionOutcome.denied;
    } catch (_) {
      return NotificationPermissionOutcome.denied;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await openAppSettings();
    } catch (_) {
      // Ignore in test/unsupported desktop bindings.
    }
  }

  @override
  Future<void> syncUserToken(String uid) async {
    if (kIsWeb || !FirebaseBootstrap.isInitialized || uid.isEmpty) return;
    try {
      final messaging = FirebaseMessaging.instance;
      await _tokenRefreshSubscription?.cancel();
      _tokenRefreshSubscription = messaging.onRegistered.listen((newToken) {
        if (newToken.isNotEmpty) {
          _saveTokenToFirestore(uid, newToken);
        }
      });
      await messaging.register();
    } catch (error) {
      debugPrint('FCM token sync skipped: $error');
    }
  }

  Future<void> _saveTokenToFirestore(String uid, String token) async {
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'fcmToken': token,
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // Non-fatal if offline or permissions deny.
    }
  }

  @override
  Future<void> syncReminders(
    ReminderSyncRequest request, {
    DateTime? nowOverride,
  }) async {
    if (kIsWeb) return;
    if (!_initialized) {
      await initialize();
    }
    _ensureTimeZones();

    // Always cancel existing scheduled slots before computing fresh schedule.
    await _cancelReminderIds();

    final permission = await checkPermission();
    if (permission != NotificationPermissionOutcome.granted) {
      return;
    }

    final now = nowOverride ?? DateTime.now();
    final scheduleMode = await _resolveAndroidScheduleMode();
    final details = _notificationDetails();

    // 1) Daily practice reminder at user's chosen Profile time.
    final todayDailyCandidate = DateTime(
      now.year,
      now.month,
      now.day,
      request.hour,
      request.minute,
    );
    final skipTodayDaily =
        request.isPlanCompleteToday && todayDailyCandidate.isAfter(now);
    final dailyWhen = ReminderScheduleCalculator.nextInstanceOfTime(
      now,
      request.hour,
      request.minute,
      startTomorrow: request.isPlanCompleteToday,
    );
    final dailyCopy = ReminderScheduleCalculator.dailyReminderContent(
      pendingTaskCount: request.pendingTaskCount,
    );

    await _localPlugin.zonedSchedule(
      id: SpeakUpNotificationIds.dailyReminder,
      title: dailyCopy.title,
      body: dailyCopy.body,
      scheduledDate: _toTzDateTime(dailyWhen),
      notificationDetails: details,
      androidScheduleMode: scheduleMode,
      payload: dailyCopy.payloadRoute,
      // When today's plan is complete before today's chosen reminder hour,
      // avoid DateTimeComponents.time firing today anyway; schedule tomorrow once.
      matchDateTimeComponents:
          skipTodayDaily ? null : DateTimeComponents.time,
    );

    // 2) Evening "Your streak is in danger" check (20:00).
    // Tonight's alert was cancelled above; if today's plan is already complete,
    // push the one-shot alert to tomorrow 20:00 so tonight stays silent.
    final streakWhen = ReminderScheduleCalculator.streakDangerTriggerTime(
      now,
      isPlanCompleteToday: request.isPlanCompleteToday,
    );
    final streakCopy = ReminderScheduleCalculator.streakDangerContent(
      streak: request.streak,
    );

    await _localPlugin.zonedSchedule(
      id: SpeakUpNotificationIds.streakDanger,
      title: streakCopy.title,
      body: streakCopy.body,
      scheduledDate: _toTzDateTime(streakWhen),
      notificationDetails: details,
      androidScheduleMode: scheduleMode,
      payload: streakCopy.payloadRoute,
    );

    // 3) Afternoon "Lesson pending" nudge (15:00) only when lessons/plan remain.
    if (!request.isPlanCompleteToday && request.pendingLessonTitle != null) {
      final lessonWhen = ReminderScheduleCalculator.lessonPendingTriggerTime(
        now,
        isPlanCompleteToday: false,
      );
      final lessonCopy = ReminderScheduleCalculator.lessonPendingContent(
        pendingLessonTitle: request.pendingLessonTitle,
      );

      await _localPlugin.zonedSchedule(
        id: SpeakUpNotificationIds.lessonPending,
        title: lessonCopy.title,
        body: lessonCopy.body,
        scheduledDate: _toTzDateTime(lessonWhen),
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
        payload: lessonCopy.payloadRoute,
      );
    }
  }

  @override
  Future<void> cancelAllReminders() async {
    await _cancelReminderIds();
  }

  Future<void> _cancelReminderIds() async {
    try {
      await _localPlugin.cancel(id: SpeakUpNotificationIds.dailyReminder);
      await _localPlugin.cancel(id: SpeakUpNotificationIds.streakDanger);
      await _localPlugin.cancel(id: SpeakUpNotificationIds.lessonPending);
    } catch (_) {
      // Safe no-op on unsupported desktop/headless bindings.
    }
  }

  Future<AndroidScheduleMode> _resolveAndroidScheduleMode() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
    try {
      final androidPlugin = _localPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final canExact =
          await androidPlugin?.canScheduleExactNotifications() ?? false;
      return canExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
    } catch (_) {
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
  }

  NotificationDetails _notificationDetails() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        SpeakUpNotificationIds.channelId,
        SpeakUpNotificationIds.channelName,
        channelDescription: SpeakUpNotificationIds.channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  void _ensureTimeZones() {
    if (_timeZonesReady) return;
    tz_data.initializeTimeZones();
    final localOffset = DateTime.now().timeZoneOffset;
    tz.Location resolved = tz.UTC;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.currentTimeZone.offset == localOffset) {
        resolved = loc;
        break;
      }
    }
    tz.setLocalLocation(resolved);
    _timeZonesReady = true;
  }

  tz.TZDateTime _toTzDateTime(DateTime localTime) {
    return tz.TZDateTime(
      tz.local,
      localTime.year,
      localTime.month,
      localTime.day,
      localTime.hour,
      localTime.minute,
    );
  }
}

