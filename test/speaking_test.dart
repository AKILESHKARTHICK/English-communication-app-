import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:speakup/features/auth/presentation/auth_controller.dart';
import 'package:speakup/features/pronounce_compare/domain/pronounce_models.dart';
import 'package:speakup/features/pronounce_compare/domain/pronounce_word_scorer.dart';
import 'package:speakup/features/speaking/data/local_speech_scoring_service.dart';
import 'package:speakup/features/speaking/data/speech_services.dart';
import 'package:speakup/features/speaking/domain/speaking_repository.dart';
import 'package:speakup/features/speaking/domain/speaking_topic.dart';
import 'package:speakup/features/speaking/domain/speech_answer_evaluator.dart';
import 'package:speakup/features/speaking/domain/speech_recognition_service.dart';
import 'package:speakup/features/speaking/domain/speech_scoring_service.dart';
import 'package:speakup/features/speaking/presentation/speaking_controller.dart';
import 'package:speakup/features/speaking/presentation/speaking_screen.dart';

class _TestSpeakingRepo implements SpeakingRepository {
  final List<SpeechAssessmentResult> savedAttempts = <SpeechAssessmentResult>[];

  @override
  Future<List<SpeakingTopic>> fetchTopics() async => const <SpeakingTopic>[
        SpeakingTopic(
          id: 't1',
          title: 'Daily routine practice',
          level: 'Intermediate',
          estimatedMinutes: 2,
          targetSeconds: 60,
          referenceSentence: 'I read twenty one books every year.',
        ),
      ];

  @override
  Future<void> saveSpeechAttempt({
    required String uid,
    required SpeechAssessmentResult result,
  }) async {
    savedAttempts.add(result);
  }
}

class _TestMicPermissionService implements MicPermissionService {
  MicPermissionOutcome status = MicPermissionOutcome.granted;
  bool openedSettings = false;

  @override
  Future<MicPermissionOutcome> checkStatus() async => status;

  @override
  Future<MicPermissionOutcome> requestPermission() async => status;

  @override
  Future<bool> openSettings() async {
    openedSettings = true;
    return true;
  }
}

class _TestSpeechRecognizer implements SpeechRecognizerClient {
  SpeechLocaleOption? lastLocale;
  void Function(String status)? _onStatus;
  void Function(String errorMessage)? _onError;
  void Function(String transcript, double? confidence, bool isFinal)? _onResult;
  bool triggerBusyErrorNext = false;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMessage) onError,
  }) async {
    _onStatus = onStatus;
    _onError = onError;
    return true;
  }

  @override
  Future<void> startListening({
    required void Function(String transcript, double? confidence, bool isFinal)
        onResult,
    required void Function(double soundLevel) onSoundLevel,
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
    Duration silenceTimeout = const Duration(seconds: 8),
    Duration maxDuration = const Duration(seconds: 90),
  }) async {
    lastLocale = locale;
    _onResult = onResult;
    if (triggerBusyErrorNext) {
      triggerBusyErrorNext = false;
      _onError?.call('error_busy');
    }
  }

  void emitPartial(String transcript) {
    _onResult?.call(transcript, null, false);
  }

  void emitFinal(String transcript, {double? confidence}) {
    _onResult?.call(transcript, confidence, true);
  }

  @override
  Future<void> stopListening() async {
    _onStatus?.call('done');
  }

  @override
  Future<void> cancelListening() async {}
}

class _TestTtsClient implements PronunciationTtsClient {
  SpeechLocaleOption? lastLocale;
  String? lastSpoken;

  @override
  Future<void> speak(
    String text, {
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
  }) async {
    lastSpoken = text;
    lastLocale = locale;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('SpeechAnswerEvaluator word-level alignment unit tests', () {
    test('exact match produces 100% accuracy and all correct statuses', () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: 'She speaks English clearly',
        recognizedText: 'She speaks English clearly',
        durationSeconds: 3,
      );

      expect(res.accuracyPercentage, 100);
      expect(res.correctCount, 4);
      expect(res.wrongCount, 0);
      expect(res.missingCount, 0);
      expect(res.extraCount, 0);
      expect(
        res.wordResults.every((w) => w.status == WordAlignmentStatus.correct),
        isTrue,
      );
    });

    test('one wrong word marks substitution accurately', () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: 'I enjoy quiet libraries',
        recognizedText: 'I enjoy quite libraries',
        durationSeconds: 3,
      );

      expect(res.accuracyPercentage, 75);
      expect(res.correctCount, 3);
      expect(res.wrongCount, 1);
      final wrongItem =
          res.wordResults.firstWhere((w) => w.status == WordAlignmentStatus.wrong);
      expect(wrongItem.expectedWord, 'quiet');
      expect(wrongItem.heardWord, 'quite');
    });

    test('missing word marks deletion accurately', () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: 'The quick brown fox',
        recognizedText: 'The quick fox',
        durationSeconds: 2,
      );

      expect(res.accuracyPercentage, 75);
      expect(res.missingCount, 1);
      final missing = res.wordResults
          .firstWhere((w) => w.status == WordAlignmentStatus.missing);
      expect(missing.expectedWord, 'brown');
    });

    test('extra word marks insertion accurately', () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: 'Good morning everyone',
        recognizedText: 'Good very morning everyone',
        durationSeconds: 2,
      );

      expect(res.correctCount, 3);
      expect(res.extraCount, 1);
      expect(res.accuracyPercentage, 92);
      final extra =
          res.wordResults.firstWhere((w) => w.status == WordAlignmentStatus.extra);
      expect(extra.heardWord, 'very');
    });

    test('normalizes capitalization, punctuation, and contractions', () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: "Hello! I don't think it's raining.",
        recognizedText: 'hello i do not think it is raining',
        durationSeconds: 3,
      );

      expect(res.accuracyPercentage, 100);
      expect(res.wrongCount, 0);
      expect(res.missingCount, 0);
      expect(res.extraCount, 0);
    });

    test('normalizes numbers and ordinals between digits and spoken words', () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: 'I read 21 books on the 1st day',
        recognizedText: 'i read twenty one books on the first day',
        durationSeconds: 4,
      );

      expect(res.accuracyPercentage, 100);
      expect(res.correctCount, 9);
    });

    test('empty speech produces 0 accuracy, 0 fluency, and marks all words missing',
        () {
      final res = SpeechAnswerEvaluator.evaluate(
        expectedText: 'Practice makes progress',
        recognizedText: '   ',
        durationSeconds: 5,
      );

      expect(res.accuracyPercentage, 0);
      expect(res.fluencyScore, 0);
      expect(res.missingCount, 3);
      expect(
        res.wordResults.every((w) => w.status == WordAlignmentStatus.missing),
        isTrue,
      );
    });

    test('single-word evaluation accepts valid homophones and UK/US variants',
        () async {
      expect(
        SpeechAnswerEvaluator.isSingleWordAccepted(
          expectedWord: 'favourite',
          recognizedText: 'favorite',
        ),
        isTrue,
      );
      expect(
        SpeechAnswerEvaluator.isSingleWordAccepted(
          expectedWord: 'write',
          recognizedText: 'right',
        ),
        isTrue,
      );

      const wordScorer = PronounceWordScorer(LocalSpeechScoringService());
      final score = await wordScorer.scoreWordAttempt(
        target: const PronounceWord(
          id: 'w_col',
          word: 'Colour',
          phonetic: '/ˈkʌl.ər/',
          tip: 'Rounded vowel',
          example: 'Red colour',
        ),
        transcript: 'color',
        durationMs: 700,
        confidence: 0.9,
      );
      expect(score, greaterThanOrEqualTo(85));
    });
  });

  group('LocalSpeechScoringService unit tests', () {
    const service = LocalSpeechScoringService();

    test('counts filler words (um, uh, like), WPM, and 5 skill scores',
        () async {
      final result = await service.scoreSpeech(
        const SpeechScoringRequest(
          topicId: 'fav_place',
          topicPrompt: 'Talk about your favourite place',
          transcript:
              'Um my favourite place is the quiet library near my college, like I uh usually go there to study.',
          durationSeconds: 15,
          pauseCount: 2,
          overallConfidence: 0.78,
          wordConfidences: <String, double>{
            'favourite': 0.55,
            'library': 0.62,
          },
        ),
      );

      expect(result.fillerWordCount, 3);
      expect(result.pauseCount, 2);
      expect(result.wordsPerMinute, greaterThan(60));
      expect(result.overallScore, inInclusiveRange(1, 100));
      expect(result.pronunciationScore, inInclusiveRange(1, 100));
      expect(result.fluencyScore, inInclusiveRange(1, 100));
      expect(result.grammarScore, inInclusiveRange(1, 100));
      expect(result.vocabularyScore, inInclusiveRange(1, 100));
      expect(result.confidenceScore, inInclusiveRange(1, 100));
      expect(result.flaggedWords, containsAll(['favourite', 'library']));
    });

    test('handles empty transcript cleanly', () async {
      final result = await service.scoreSpeech(
        const SpeechScoringRequest(
          topicId: 'fav_place',
          topicPrompt: 'Topic',
          transcript: '   ',
          durationSeconds: 10,
          pauseCount: 0,
        ),
      );

      expect(result.overallScore, 0);
      expect(result.fillerWordCount, 0);
      expect(result.flaggedWords, isEmpty);
    });
  });

  group('SpeakingScreen locale, partial-vs-final scoring, error retry & permissions',
      () {
    testWidgets(
        'selects locale, shows partial transcript live, scores only final result, renders word diff + TTS, and saves attempt',
        (tester) async {
      final repo = _TestSpeakingRepo();
      final mic = _TestMicPermissionService();
      final stt = _TestSpeechRecognizer();
      final tts = _TestTtsClient();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            speakingRepositoryProvider.overrideWithValue(repo),
            speechScoringServiceProvider
                .overrideWithValue(const LocalSpeechScoringService()),
            micPermissionServiceProvider.overrideWithValue(mic),
            speechRecognizerClientProvider.overrideWithValue(stt),
            pronunciationTtsClientProvider.overrideWithValue(tts),
          ],
          child: const MaterialApp(home: Scaffold(body: SpeakingScreen())),
        ),
      );
      await tester.pumpAndSettle();

      // Switch locale from default en-IN -> en-GB.
      await tester.ensureVisible(find.byKey(const Key('locale_chip_enGb')));
      await tester.tap(find.byKey(const Key('locale_chip_enGb')));
      await tester.pumpAndSettle();

      // Start recording and emit partial vs final transcript.
      await tester.ensureVisible(find.byKey(const Key('speaking_mic_button')));
      await tester.tap(find.byKey(const Key('speaking_mic_button')));
      await tester.pump();
      expect(stt.lastLocale, SpeechLocaleOption.enGb);

      stt.emitPartial('I read...');
      await tester.pump();
      expect(find.text('I read...'), findsOneWidget);

      stt.emitFinal('I read twenty one magazines every year.', confidence: 0.9);
      await tester.pump();

      await tester.tap(find.byKey(const Key('speaking_stop_button')));
      await tester.pumpAndSettle();

      // Word diff + what was heard + Try again + TTS button are rendered.
      expect(find.byKey(const Key('expected_word_diff_wrap')), findsOneWidget);
      expect(
        find.text('I read twenty one magazines every year.'),
        findsOneWidget,
      );
      expect(find.textContaining('books (heard: magazines)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('speaking_tts_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('speaking_tts_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('speaking_tts_button')));
      await tester.pump();
      expect(tts.lastLocale, SpeechLocaleOption.enGb);
      expect(tts.lastSpoken, 'I read twenty one books every year.');
      expect(repo.savedAttempts.length, 1);
      expect(repo.savedAttempts.first.accuracyPercentage, 86);
    });

    testWidgets('shows friendly error with Retry button on recognizer busy error',
        (tester) async {
      final stt = _TestSpeechRecognizer()..triggerBusyErrorNext = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            speakingRepositoryProvider.overrideWithValue(_TestSpeakingRepo()),
            speechScoringServiceProvider
                .overrideWithValue(const LocalSpeechScoringService()),
            micPermissionServiceProvider
                .overrideWithValue(_TestMicPermissionService()),
            speechRecognizerClientProvider.overrideWithValue(stt),
            pronunciationTtsClientProvider.overrideWithValue(_TestTtsClient()),
          ],
          child: const MaterialApp(home: Scaffold(body: SpeakingScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('speaking_mic_button')));
      await tester.tap(find.byKey(const Key('speaking_mic_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('speaking_error_banner')), findsOneWidget);
      expect(
        find.byKey(const Key('speaking_error_retry_button')),
        findsOneWidget,
      );
    });

    testWidgets('opens system settings when microphone is permanently denied',
        (tester) async {
      final mic = _TestMicPermissionService()
        ..status = MicPermissionOutcome.permanentlyDenied;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            speakingRepositoryProvider.overrideWithValue(_TestSpeakingRepo()),
            micPermissionServiceProvider.overrideWithValue(mic),
            speechRecognizerClientProvider
                .overrideWithValue(_TestSpeechRecognizer()),
            pronunciationTtsClientProvider.overrideWithValue(_TestTtsClient()),
          ],
          child: const MaterialApp(home: Scaffold(body: SpeakingScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('speaking_mic_button')));
      await tester.tap(find.byKey(const Key('speaking_mic_button')));
      await tester.pumpAndSettle();

      expect(find.text('Open Settings'), findsOneWidget);
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(mic.openedSettings, isTrue);
    });
  });
}
