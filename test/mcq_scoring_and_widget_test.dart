import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/presentation/auth_controller.dart';
import 'package:speakup/features/test/data/mcq_repository_impl.dart';
import 'package:speakup/features/test/domain/mcq_question.dart';
import 'package:speakup/features/test/domain/mcq_repository.dart';
import 'package:speakup/features/test/domain/mcq_scorer.dart';
import 'package:speakup/features/test/presentation/placement_test_screen.dart';
import 'package:speakup/features/test/presentation/test_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('McqScorer unit tests', () {
    test('maps exact 0-50 score boundaries to correct levels', () {
      expect(McqScorer.levelFor50Score(0), 'Beginner');
      expect(McqScorer.levelFor50Score(15), 'Beginner');
      expect(McqScorer.levelFor50Score(16), 'Intermediate');
      expect(McqScorer.levelFor50Score(30), 'Intermediate');
      expect(McqScorer.levelFor50Score(31), 'Advanced');
      expect(McqScorer.levelFor50Score(40), 'Advanced');
      expect(McqScorer.levelFor50Score(41), 'Expert');
      expect(McqScorer.levelFor50Score(50), 'Expert');
    });

    test('normalizes shorter quiz scores onto 0-50 scale for level badge', () {
      expect(
        McqScorer.levelForScore(earnedMarks: 0, totalMarks: 10),
        'Beginner',
      );
      expect(
        McqScorer.levelForScore(earnedMarks: 5, totalMarks: 10),
        'Intermediate',
      );
      expect(
        McqScorer.levelForScore(earnedMarks: 7, totalMarks: 10),
        'Advanced',
      );
      expect(
        McqScorer.levelForScore(earnedMarks: 10, totalMarks: 10),
        'Expert',
      );
    });

    test('evaluates total marks, section-wise marks, and timed-out answers', () {
      const questions = [
        McqQuestion(
          id: 'g1',
          section: McqSection.grammar,
          question: 'She ___ to school every day.',
          options: ['go', 'goes', 'going', 'gone'],
          correctIndex: 1,
          explanation: 'Third-person singular takes -es: She goes.',
          marks: 2,
        ),
        McqQuestion(
          id: 'v1',
          section: McqSection.vocabulary,
          question: 'Closest synonym for "concise"?',
          options: ['Lengthy', 'Brief and clear', 'Confusing', 'Loud'],
          correctIndex: 1,
          explanation: '"Concise" means brief and clear.',
          marks: 1,
        ),
      ];
      final result = McqScorer.evaluate(
        questions: questions,
        selectedAnswers: const <int, int?>{
          0: 1,
          1: null,
        },
        timedOutIndices: const <int>{1},
        title: 'Quick Quiz',
        isPlacementTest: false,
      );

      expect(result.totalEarnedMarks, 2);
      expect(result.totalPossibleMarks, 3);
      expect(result.sectionScores.length, 2);

      final grammar = result.sectionScores
          .firstWhere((s) => s.section == McqSection.grammar);
      expect(grammar.earnedMarks, 2);
      expect(grammar.totalMarks, 2);

      final vocab = result.sectionScores
          .firstWhere((s) => s.section == McqSection.vocabulary);
      expect(vocab.earnedMarks, 0);
      expect(vocab.totalMarks, 1);
      expect(result.attempts[1].timedOut, isTrue);
    });
  });

  group('PlacementCooldown 30-day policy tests', () {
    test('enforces 30-day cooldown after placement test', () {
      final completed = DateTime(2026, 12, 1, 10, 0);
      expect(
        PlacementCooldown.remainingDays(
          completed,
          now: DateTime(2026, 12, 10, 10, 0),
        ),
        21,
      );
      expect(
        PlacementCooldown.remainingCooldown(
          completed,
          now: DateTime(2026, 12, 31, 10, 0),
        ),
        Duration.zero,
      );
    });
  });

  group('Test & Placement empty states', () {
    testWidgets('PlacementTestScreen shows empty state when no questions exist',
        (tester) async {
      final verifiedSession = AuthSession(
        user: SpeakUpUser(
          uid: 'u1',
          name: 'Student Tester',
          emailOrPhone: 'student@example.com',
          age: 20,
          college: 'MIT',
          nativeLanguage: 'Hindi',
          goal: 'Interview',
          dailyMinutes: 30,
          level: 'Unplaced',
          streak: 0,
          isPremium: false,
          createdAt: DateTime(2026, 12, 10),
        ),
        isNewUser: true,
        isEmailVerified: true,
        hasProfile: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(verifiedSession)),
            placementQuestionsProvider.overrideWith((ref) async => const []),
            placementDraftProvider.overrideWith((ref) async => null),
          ],
          child: const MaterialApp(home: PlacementTestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('No placement questions are available yet'),
          findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('TestScreen shows empty state when no questions exist',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            placementQuestionsProvider.overrideWith((ref) async => const []),
            lastPlacementDateProvider.overrideWith((ref) async => null),
          ],
          child: const MaterialApp(home: Scaffold(body: TestScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No questions published yet'), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);
    });
  });
}
