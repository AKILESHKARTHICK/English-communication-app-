/// Domain model representing a SpeakUp student profile.
class StudentProfile {
  const StudentProfile({
    required this.displayName,
    required this.email,
    required this.targetLevel,
  });

  final String displayName;
  final String email;
  final String targetLevel;
}
