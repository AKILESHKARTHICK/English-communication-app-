/// Domain model summarizing student communication progress metrics.
class ProgressStats {
  const ProgressStats({
    required this.sessionsCompleted,
    required this.averageFluencyPercent,
    required this.weeklyMinutes,
  });

  final int sessionsCompleted;
  final int averageFluencyPercent;
  final int weeklyMinutes;
}
