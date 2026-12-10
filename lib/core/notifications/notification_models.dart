/// Notification permission states returned by [NotificationService].
enum NotificationPermissionOutcome {
  granted,
  denied,
  permanentlyDenied,
}

/// Stable local notification IDs used across SpeakUp reminders.
abstract final class SpeakUpNotificationIds {
  static const int dailyReminder = 101;
  static const int streakDanger = 102;
  static const int lessonPending = 103;
  static const int fcmForegroundBase = 200;

  static const String channelId = 'speakup_reminders';
  static const String channelName = 'SpeakUp Study Reminders';
  static const String channelDescription =
      'Daily speaking reminders, evening streak alerts, and pending lessons.';
}

/// Snapshot of a user's schedule preferences & today's plan status.
class ReminderSyncRequest {
  const ReminderSyncRequest({
    required this.uid,
    required this.hour,
    required this.minute,
    required this.streak,
    required this.isPlanCompleteToday,
    this.pendingLessonTitle,
    this.pendingTaskCount = 0,
  });

  final String uid;
  final int hour;
  final int minute;
  final int streak;
  final bool isPlanCompleteToday;
  final String? pendingLessonTitle;
  final int pendingTaskCount;
}

/// Text payload for a local reminder notification.
class ReminderCopy {
  const ReminderCopy({
    required this.title,
    required this.body,
    required this.payloadRoute,
  });

  final String title;
  final String body;
  final String payloadRoute;
}

/// Pure, testable helper calculating exact reminder trigger times & copy.
abstract final class ReminderScheduleCalculator {
  /// Default evening hour (`20:00` / 8:00 PM) for streak-in-danger check.
  static const int streakDangerHour = 20;

  /// Default afternoon hour (`15:00` / 3:00 PM) for lesson-pending nudge.
  static const int lessonPendingHour = 15;

  /// Returns the next local [DateTime] for `(hour, minute)`.
  ///
  /// When [startTomorrow] is `true` or today's occurrence is already at/before
  /// [now], schedules for tomorrow at `(hour, minute)`.
  static DateTime nextInstanceOfTime(
    DateTime now,
    int hour,
    int minute, {
    bool startTomorrow = false,
  }) {
    final todayCandidate = DateTime(now.year, now.month, now.day, hour, minute);
    if (startTomorrow || !todayCandidate.isAfter(now)) {
      return DateTime(now.year, now.month, now.day + 1, hour, minute);
    }
    return todayCandidate;
  }

  /// Evening streak alert trigger (`20:00` today if plan incomplete & before
  /// 8 PM; otherwise `20:00` tomorrow so tonight stays quiet when done).
  static DateTime streakDangerTriggerTime(
    DateTime now, {
    required bool isPlanCompleteToday,
  }) {
    return nextInstanceOfTime(
      now,
      streakDangerHour,
      0,
      startTomorrow: isPlanCompleteToday,
    );
  }

  /// Lesson pending reminder trigger (`15:00` today if before 3 PM and plan is
  /// incomplete; otherwise `15:00` tomorrow).
  static DateTime lessonPendingTriggerTime(
    DateTime now, {
    required bool isPlanCompleteToday,
  }) {
    return nextInstanceOfTime(
      now,
      lessonPendingHour,
      0,
      startTomorrow: isPlanCompleteToday,
    );
  }

  static ReminderCopy dailyReminderContent({required int pendingTaskCount}) {
    final body = pendingTaskCount > 0
        ? 'You have $pendingTaskCount study task${pendingTaskCount == 1 ? '' : 's'} waiting in today\'s SpeakUp plan.'
        : 'Spend 10 minutes practicing English speaking today to build confidence.';
    return ReminderCopy(
      title: 'Time for your SpeakUp practice',
      body: body,
      payloadRoute: '/home',
    );
  }

  static ReminderCopy streakDangerContent({required int streak}) {
    final body = streak > 0
        ? 'Finish today\'s plan before midnight to save your $streak-day streak!'
        : 'Complete today\'s plan before midnight to start your SpeakUp streak!';
    return ReminderCopy(
      title: 'Your streak is in danger!',
      body: body,
      payloadRoute: '/home',
    );
  }

  static ReminderCopy lessonPendingContent({String? pendingLessonTitle}) {
    final body = pendingLessonTitle != null && pendingLessonTitle.isNotEmpty
        ? '$pendingLessonTitle is pending — complete it to unlock the next unit.'
        : 'You have a pending lesson in SpeakUp. Pick up right where you left off!';
    return ReminderCopy(
      title: 'Lesson pending',
      body: body,
      payloadRoute: '/home',
    );
  }
}

/// Notification manager contract abstracting FCM + local scheduled reminders.
abstract class NotificationService {
  Future<void> initialize({void Function(String route)? onNotificationTap});

  Future<NotificationPermissionOutcome> checkPermission();

  Future<NotificationPermissionOutcome> requestPermission();

  Future<void> openSettings();

  Future<void> syncUserToken(String uid);

  /// Cancels stale reminders and reschedules daily, streak-in-danger, and
  /// lesson-pending notifications based on [request].
  Future<void> syncReminders(
    ReminderSyncRequest request, {
    DateTime? nowOverride,
  });

  Future<void> cancelAllReminders();
}
