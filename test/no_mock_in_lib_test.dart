import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('production code in lib/ never imports or defines mock repositories or demo data', () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue);

    final forbiddenFileNames = <String>[
      'mock_auth_repository.dart',
      'home_mock_repository.dart',
      'profile_mock_repository.dart',
      'progress_mock_repository.dart',
      'speaking_mock_repository.dart',
      'test_mock_repository.dart',
      'placeholder_screen_body.dart',
    ];

    final forbiddenPatterns = <RegExp>[
      RegExp(r'\bMockAuthRepository\b'),
      RegExp(r'\bHomeMockRepository\b'),
      RegExp(r'\bProfileMockRepository\b'),
      RegExp(r'\bProgressMockRepository\b'),
      RegExp(r'\bSpeakingMockRepository\b'),
      RegExp(r'\bTestMockRepository\b'),
      RegExp(r'\bMockAiChatRepository\b'),
      RegExp(r'\bMockBillingService\b'),
      RegExp(r'\bMockProfilePhotoService\b'),
      RegExp(r'\bMockNotificationService\b'),
      RegExp(r'\bMockNetworkStatusService\b'),
      RegExp(r'\bPlaceholderScreenBody\b'),
      RegExp(r'\bbuildMockReport\b'),
      RegExp(r'placement_questions\.json'),
      RegExp(r'Maya Patel'),
      RegExp(r'Alex Student'),
      RegExp(r'Aarav K\.'),
      RegExp(r'Rohan Verma'),
      RegExp(r'Meera Nair'),
      RegExp(r'Ananya Rao'),
      RegExp(r'Vikram Iyer'),
      RegExp(r'Kabir Sen'),
      RegExp(r'Divya Sharma'),
      RegExp(r'Sofia M\.'),
      RegExp(r'Liam T\.'),
      RegExp(r'\bPriya\b'),
      RegExp(r'lorem ipsum', caseSensitive: false),
    ];

    final violations = <String>[];

    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalizedPath = entity.path.replaceAll('\\', '/');
      for (final banned in forbiddenFileNames) {
        if (normalizedPath.endsWith('/$banned')) {
          violations.add('Forbidden mock file present: $normalizedPath');
        }
      }

      final content = entity.readAsStringSync();
      for (final pattern in forbiddenPatterns) {
        if (pattern.hasMatch(content)) {
          violations.add(
            'Forbidden pattern "${pattern.pattern}" found in $normalizedPath',
          );
        }
      }
    }

    expect(
      File('assets/data/placement_questions.json').existsSync(),
      isFalse,
      reason: 'Sample placement_questions.json must be deleted.',
    );

    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
