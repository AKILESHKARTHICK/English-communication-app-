/// Domain entity matching the Supabase `profiles` / Firestore `users` schema.
class SpeakUpUser {
  const SpeakUpUser({
    required this.uid,
    required this.name,
    this.emailOrPhone = '',
    required this.age,
    required this.college,
    required this.nativeLanguage,
    required this.goal,
    required this.dailyMinutes,
    required this.level,
    required this.streak,
    required this.isPremium,
    required this.createdAt,
    this.hasCompletedPlacementTest = false,
    this.lastPlacementAt,
    this.photoUrl,
    this.notificationHour = 8,
    this.notificationMinute = 0,
  });

  final String uid;
  final String name;
  final String emailOrPhone;
  final int age;
  final String college;
  final String nativeLanguage;
  final String goal;
  final int dailyMinutes;
  final String level;
  final int streak;
  final bool isPremium;
  final DateTime createdAt;

  /// Tracks whether the user has finished the initial MCQ placement test.
  final bool hasCompletedPlacementTest;

  /// Timestamp of the student's most recent completed placement test (30-day cooldown).
  final DateTime? lastPlacementAt;

  /// Optional Storage download URL for the student's avatar.
  final String? photoUrl;

  /// Daily reminder hour (0–23) and minute (0–59).
  final int notificationHour;
  final int notificationMinute;

  SpeakUpUser copyWith({
    String? uid,
    String? name,
    String? emailOrPhone,
    int? age,
    String? college,
    String? nativeLanguage,
    String? goal,
    int? dailyMinutes,
    String? level,
    int? streak,
    bool? isPremium,
    DateTime? createdAt,
    bool? hasCompletedPlacementTest,
    DateTime? lastPlacementAt,
    String? photoUrl,
    int? notificationHour,
    int? notificationMinute,
  }) {
    return SpeakUpUser(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      emailOrPhone: emailOrPhone ?? this.emailOrPhone,
      age: age ?? this.age,
      college: college ?? this.college,
      nativeLanguage: nativeLanguage ?? this.nativeLanguage,
      goal: goal ?? this.goal,
      dailyMinutes: dailyMinutes ?? this.dailyMinutes,
      level: level ?? this.level,
      streak: streak ?? this.streak,
      isPremium: isPremium ?? this.isPremium,
      createdAt: createdAt ?? this.createdAt,
      hasCompletedPlacementTest:
          hasCompletedPlacementTest ?? this.hasCompletedPlacementTest,
      lastPlacementAt: lastPlacementAt ?? this.lastPlacementAt,
      photoUrl: photoUrl ?? this.photoUrl,
      notificationHour: notificationHour ?? this.notificationHour,
      notificationMinute: notificationMinute ?? this.notificationMinute,
    );
  }

  /// Serializes profile fields for the Firestore `users` collection.
  Map<String, dynamic> toFirestore({Object? serverTimestamp}) {
    return <String, dynamic>{
      'uid': uid,
      'name': name,
      if (emailOrPhone.isNotEmpty) 'emailOrPhone': emailOrPhone,
      'age': age,
      'college': college,
      'nativeLanguage': nativeLanguage,
      'goal': goal,
      'dailyMinutes': dailyMinutes,
      'level': level,
      'testCompleted': hasCompletedPlacementTest,
      if (lastPlacementAt != null)
        'lastPlacementAt': lastPlacementAt!.toIso8601String(),
      'streak': streak,
      'isPremium': isPremium,
      if (photoUrl != null) 'photoUrl': photoUrl,
      'notificationHour': notificationHour,
      'notificationMinute': notificationMinute,
      'createdAt': serverTimestamp ?? createdAt.toIso8601String(),
    };
  }

  factory SpeakUpUser.fromMap(Map<String, dynamic> map) {
    final rawCreatedAt = map['createdAt'] ?? map['created_at'];
    DateTime parsedCreatedAt;
    if (rawCreatedAt is DateTime) {
      parsedCreatedAt = rawCreatedAt;
    } else if (rawCreatedAt is String) {
      parsedCreatedAt = DateTime.tryParse(rawCreatedAt) ?? DateTime.now();
    } else {
      // Handles Firestore Timestamp dynamically without importing cloud_firestore into domain.
      try {
        parsedCreatedAt = (rawCreatedAt as dynamic).toDate() as DateTime;
      } catch (_) {
        parsedCreatedAt = DateTime.now();
      }
    }

    final rawLastPlacement = map['lastPlacementAt'] ?? map['last_placement_at'];
    DateTime? parsedLastPlacement;
    if (rawLastPlacement is DateTime) {
      parsedLastPlacement = rawLastPlacement;
    } else if (rawLastPlacement is String) {
      parsedLastPlacement = DateTime.tryParse(rawLastPlacement);
    }

    final levelValue = (map['level'] as String?) ?? 'Unplaced';
    final explicitCompleted =
        (map['testCompleted'] as bool?) ?? (map['test_completed'] as bool?);
    final completed = explicitCompleted ?? (levelValue != 'Unplaced');

    return SpeakUpUser(
      uid: (map['uid'] as String?) ?? (map['id'] as String?) ?? '',
      name: (map['name'] as String?) ?? 'Student',
      emailOrPhone: (map['emailOrPhone'] as String?) ??
          (map['email_or_phone'] as String?) ??
          '',
      age: (map['age'] as num?)?.toInt() ?? 18,
      college: (map['college'] as String?) ?? '',
      nativeLanguage: (map['nativeLanguage'] as String?) ??
          (map['native_language'] as String?) ??
          'Other',
      goal: (map['goal'] as String?) ?? 'General speaking',
      dailyMinutes:
          ((map['dailyMinutes'] ?? map['daily_minutes']) as num?)?.toInt() ??
              15,
      level: levelValue,
      streak: (map['streak'] as num?)?.toInt() ?? 0,
      isPremium:
          (map['isPremium'] as bool?) ?? (map['is_premium'] as bool?) ?? false,
      createdAt: parsedCreatedAt,
      hasCompletedPlacementTest: completed,
      lastPlacementAt: parsedLastPlacement,
      photoUrl: (map['photoUrl'] as String?) ?? (map['photo_url'] as String?),
      notificationHour:
          ((map['notificationHour'] ?? map['notification_hour']) as num?)
                  ?.toInt() ??
              8,
      notificationMinute:
          ((map['notificationMinute'] ?? map['notification_minute']) as num?)
                  ?.toInt() ??
              0,
    );
  }
}

/// Authenticated session carrying the user profile and verification/onboarding flags.
class AuthSession {
  const AuthSession({
    required this.user,
    required this.isNewUser,
    this.isEmailVerified = true,
    this.hasProfile = true,
  });

  final SpeakUpUser user;

  /// True when the user just registered or has not yet completed placement test.
  final bool isNewUser;

  /// Whether the user's email address is confirmed.
  final bool isEmailVerified;

  /// Whether a saved profile row/document exists in the database.
  final bool hasProfile;

  AuthSession copyWith({
    SpeakUpUser? user,
    bool? isNewUser,
    bool? isEmailVerified,
    bool? hasProfile,
  }) {
    return AuthSession(
      user: user ?? this.user,
      isNewUser: isNewUser ?? this.isNewUser,
      isEmailVerified: isEmailVerified ?? this.isEmailVerified,
      hasProfile: hasProfile ?? this.hasProfile,
    );
  }
}

/// Payload collected from the Register form.
class RegisterRequest {
  const RegisterRequest({
    required this.fullName,
    required this.identifier,
    required this.password,
    required this.age,
    required this.college,
    required this.nativeLanguage,
    required this.goal,
    required this.dailyMinutes,
  });

  final String fullName;
  final String identifier;
  final String password;
  final int age;
  final String college;
  final String nativeLanguage;
  final String goal;
  final int dailyMinutes;
}
