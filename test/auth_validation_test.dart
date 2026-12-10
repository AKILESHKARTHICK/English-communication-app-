import 'package:flutter_test/flutter_test.dart';
import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/domain/auth_validators.dart';

void main() {
  group('AuthValidators unit checks', () {
    test('accepts valid email or phone and rejects malformed values', () {
      expect(AuthValidators.validateEmailOrPhone('user@university.edu'), isNull);
      expect(AuthValidators.validateEmailOrPhone('+91 9876543210'), isNull);
      expect(AuthValidators.validateEmailOrPhone(''), isNotNull);
      expect(AuthValidators.validateEmailOrPhone('not-an-id'), isNotNull);
    });

    test('enforces minimum 8-character password', () {
      expect(AuthValidators.validatePassword('1234567'), isNotNull);
      expect(AuthValidators.validatePassword('12345678'), isNull);
    });

    test('validates student age bounds', () {
      expect(AuthValidators.validateAge(''), isNotNull);
      expect(AuthValidators.validateAge('abc'), isNotNull);
      expect(AuthValidators.validateAge('5'), isNotNull);
      expect(AuthValidators.validateAge('19'), isNull);
    });
  });

  group('SpeakUpUser registration-to-login mapping', () {
    test('preserves registered profile fields across snake_case and camelCase',
        () {
      final unplaced = SpeakUpUser.fromMap({
        'uid': 'uid-1',
        'name': 'Ananya Rao',
        'age': 21,
        'college': 'IIT Madras',
        'native_language': 'Tamil',
        'goal': 'Job interviews',
        'daily_minutes': 45,
        'level': 'Unplaced',
        'streak': 0,
        'is_premium': false,
      });

      expect(unplaced.uid, 'uid-1');
      expect(unplaced.name, 'Ananya Rao');
      expect(unplaced.age, 21);
      expect(unplaced.college, 'IIT Madras');
      expect(unplaced.nativeLanguage, 'Tamil');
      expect(unplaced.goal, 'Job interviews');
      expect(unplaced.dailyMinutes, 45);
      expect(unplaced.level, 'Unplaced');
      expect(unplaced.hasCompletedPlacementTest, isFalse);

      final placed = SpeakUpUser.fromMap({
        'id': 'uid-1',
        'name': 'Ananya Rao',
        'age': 21,
        'college': 'IIT Madras',
        'nativeLanguage': 'Tamil',
        'goal': 'Job interviews',
        'dailyMinutes': 45,
        'level': 'Intermediate',
        'streak': 3,
      });

      expect(placed.uid, 'uid-1');
      expect(placed.dailyMinutes, 45);
      expect(placed.level, 'Intermediate');
      expect(placed.hasCompletedPlacementTest, isTrue);
      expect(placed.streak, 3);
    });
  });

  group('Password strength evaluator', () {
    test('scores weak, fair, good, and strong passwords', () {
      expect(AuthValidators.evaluatePasswordStrength('').score, 0);
      expect(AuthValidators.evaluatePasswordStrength('abc').score, 1);
      expect(AuthValidators.evaluatePasswordStrength('abcdefgh').score, 1);
      expect(AuthValidators.evaluatePasswordStrength('Abcdefgh').score, 2);
      expect(AuthValidators.evaluatePasswordStrength('Abcdefg1').score, 3);
      expect(AuthValidators.evaluatePasswordStrength('Abcdefg1234!').score, 4);
    });
  });
}
