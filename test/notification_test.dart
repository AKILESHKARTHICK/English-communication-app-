import 'package:flutter_test/flutter_test.dart';
import 'package:speakup/core/notifications/notification_models.dart';

void main() {
  group('ReminderScheduleCalculator unit tests', () {
    test('schedules today when target time is still ahead, tomorrow when past',
        () {
      final morning = DateTime(2026, 12, 8, 7, 30);
      expect(
        ReminderScheduleCalculator.nextInstanceOfTime(morning, 8, 0),
        DateTime(2026, 12, 8, 8, 0),
      );

      final midday = DateTime(2026, 12, 8, 12, 0);
      expect(
        ReminderScheduleCalculator.nextInstanceOfTime(midday, 8, 0),
        DateTime(2026, 12, 9, 8, 0),
      );

      expect(
        ReminderScheduleCalculator.nextInstanceOfTime(
          morning,
          8,
          0,
          startTomorrow: true,
        ),
        DateTime(2026, 12, 9, 8, 0),
      );
    });

    test('streakDanger pushes to tomorrow 20:00 once today plan is complete',
        () {
      final afternoon = DateTime(2026, 12, 8, 16, 0);
      expect(
        ReminderScheduleCalculator.streakDangerTriggerTime(
          afternoon,
          isPlanCompleteToday: false,
        ),
        DateTime(2026, 12, 8, 20, 0),
      );

      expect(
        ReminderScheduleCalculator.streakDangerTriggerTime(
          afternoon,
          isPlanCompleteToday: true,
        ),
        DateTime(2026, 12, 9, 20, 0),
      );
    });

    test('copy helpers include streak count and pending lesson title', () {
      final streakCopy = ReminderScheduleCalculator.streakDangerContent(
        streak: 7,
      );
      expect(streakCopy.title, 'Your streak is in danger!');
      expect(streakCopy.body, contains('7-day streak'));

      final lessonCopy = ReminderScheduleCalculator.lessonPendingContent(
        pendingLessonTitle: 'Vowel Clarity',
      );
      expect(lessonCopy.title, 'Lesson pending');
      expect(lessonCopy.body, contains('Vowel Clarity'));
    });
  });
}
