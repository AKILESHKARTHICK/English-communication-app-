/// Domain model representing the student's daily Home overview.
class HomeSummary {
  const HomeSummary({
    required this.studentName,
    required this.streakDays,
    required this.dailyGoalMinutes,
    required this.completedMinutes,
  });

  final String studentName;
  final int streakDays;
  final int dailyGoalMinutes;
  final int completedMinutes;
}
