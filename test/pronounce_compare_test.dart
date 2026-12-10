import 'package:flutter_test/flutter_test.dart';
import 'package:speakup/features/pronounce_compare/domain/pronounce_models.dart';
import 'package:speakup/features/pronounce_compare/domain/pronounce_word_scorer.dart';
import 'package:speakup/features/speaking/data/local_speech_scoring_service.dart';

void main() {
  group('PronounceWordScorer unit tests', () {
    const scorer = PronounceWordScorer(LocalSpeechScoringService());
    const word = PronounceWord(
      id: 'schedule',
      word: 'Schedule',
      phonetic: '/ˈskedʒ.uːl/',
      tip: 'Start with a crisp "sk" followed by "jool".',
      example: 'Let us check our interview schedule for tomorrow.',
    );

    test('scores exact match high, empty 0, and unrelated speech low', () async {
      final exact = await scorer.scoreWordAttempt(
        target: word,
        transcript: 'schedule',
        durationMs: 900,
        confidence: 0.94,
      );
      expect(exact, greaterThanOrEqualTo(80));
      expect(exact, lessThanOrEqualTo(100));

      final empty = await scorer.scoreWordAttempt(
        target: word,
        transcript: '   ',
        durationMs: 900,
      );
      expect(empty, 0);

      final wrong = await scorer.scoreWordAttempt(
        target: word,
        transcript: 'banana potato',
        durationMs: 900,
        confidence: 0.9,
      );
      expect(wrong, lessThanOrEqualTo(28));
    });

    test('PronounceWordBank.pickRoundWords handles empty bank cleanly', () {
      expect(PronounceWordBank.pickRoundWords(const []), isEmpty);
    });
  });
}
