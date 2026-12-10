/// Time-range filter toggled on the Progress screen header.
enum ProgressRange { week, month }

/// Single data point on the Score Trend line chart.
class ScoreTrendPoint {
  const ScoreTrendPoint({
    required this.label,
    required this.score,
  });

  final String label;
  final double score;
}

/// Skill proficiency metric displayed under Strengths and weak areas.
class SkillAreaMetric {
  const SkillAreaMetric({
    required this.label,
    required this.percent,
  });

  final String label;
  final int percent;

  /// Scores below 70% are highlighted as focus areas in orange.
  bool get isFocusArea => percent < 70;
}

/// Single day cell inside the 14-day streak calendar grid.
class StreakCalendarDay {
  const StreakCalendarDay({
    required this.dayNumber,
    required this.isActive,
    this.isToday = false,
  });

  final int dayNumber;
  final bool isActive;
  final bool isToday;
}

/// Achievement badge displayed beneath the streak calendar.
class ProgressBadge {
  const ProgressBadge({
    required this.id,
    required this.label,
    required this.isEarned,
  });

  final String id;
  final String label;
  final bool isEarned;
}

/// Complete state rendered on the Progress page and exported to PDF.
class ProgressReportData {
  const ProgressReportData({
    required this.studentName,
    required this.level,
    required this.weeklyTrend,
    required this.monthlyTrend,
    required this.speakingMinutesTotal,
    required this.lessonsCompleted,
    required this.currentStreakDays,
    required this.skillAreas,
    required this.mispronouncedWords,
    required this.calendarDays,
    required this.badges,
    required this.nextWeekFocus,
  });

  final String studentName;
  final String level;
  final List<ScoreTrendPoint> weeklyTrend;
  final List<ScoreTrendPoint> monthlyTrend;
  final int speakingMinutesTotal;
  final int lessonsCompleted;
  final int currentStreakDays;
  final List<SkillAreaMetric> skillAreas;
  final List<String> mispronouncedWords;
  final List<StreakCalendarDay> calendarDays;
  final List<ProgressBadge> badges;
  final String nextWeekFocus;

  List<ScoreTrendPoint> trendForRange(ProgressRange range) =>
      range == ProgressRange.week ? weeklyTrend : monthlyTrend;

  String get formattedSpeakingTime {
    final hours = speakingMinutesTotal ~/ 60;
    final mins = speakingMinutesTotal % 60;
    if (hours <= 0) return '${mins}m';
    return '${hours}h ${mins}m';
  }
}
