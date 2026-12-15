import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/presentation/auth_controller.dart';
import 'package:speakup/features/speaking/data/ai_chat_repository_impl.dart';
import 'package:speakup/features/speaking/data/speech_services.dart';
import 'package:speakup/features/speaking/domain/ai_chat_models.dart';
import 'package:speakup/features/speaking/domain/ai_chat_repository.dart';
import 'package:speakup/features/speaking/domain/speech_recognition_service.dart';
import 'package:speakup/features/speaking/presentation/ai_chat_controller.dart';
import 'package:speakup/features/speaking/presentation/speaking_controller.dart';
import 'package:speakup/features/speaking/presentation/widgets/ai_assistant_chat_sheet.dart';

class _TestAiChatRepository implements AiChatRepository {
  _TestAiChatRepository({
    this.initialMessages = const <AiChatMessage>[],
    this.initialRemaining = AiChatRepository.freeDailyLimit,
  });

  final List<AiChatMessage> initialMessages;
  final List<AiChatMessage> savedMessages = <AiChatMessage>[];
  int initialRemaining;
  bool failNextCallWithNetwork = false;
  int callsMade = 0;

  @override
  Future<int> fetchRemainingFreeMessages({
    required String uid,
    required bool isPremium,
  }) async {
    return isPremium ? -1 : initialRemaining;
  }

  @override
  Future<List<AiChatMessage>> loadRecentMessages({
    required String uid,
    int limit = AiChatRepository.maxPersistedHistoryToLoad,
  }) async {
    return initialMessages.take(limit).toList(growable: false);
  }

  @override
  Future<void> saveMessage({
    required String uid,
    required AiChatMessage message,
  }) async {
    savedMessages.add(message);
  }

  @override
  Future<AiAssistantReply> sendMessage({
    required String uid,
    required String message,
    required String userLevel,
    required AiChatMode mode,
    required bool isPremium,
    required List<AiChatMessage> history,
  }) async {
    callsMade += 1;
    if (failNextCallWithNetwork) {
      failNextCallWithNetwork = false;
      throw const AiChatException(
        'No internet connection. Connect to the internet and tap Retry.',
        isRetryable: true,
      );
    }

    if (!isPremium && initialRemaining <= 0) {
      throw const AiChatException(
        'Daily limit reached (5/5 free messages). Pay for SpeakUp Plus to unlock unlimited chats.',
        isLimitReached: true,
        isRetryable: false,
      );
    }

    if (!isPremium) {
      initialRemaining -= 1;
    }

    return AiAssistantReply(
      tag: 'Correction',
      correctedSentence: 'I went to school yesterday.',
      explanation: 'Use past tense "went" instead of "go" for yesterday.',
      followUp: 'What did you study at school?',
      remainingFreeMessages: isPremium ? -1 : initialRemaining,
      isPremium: isPremium,
    );
  }
}

class _FakeMicPermissionService implements MicPermissionService {
  @override
  Future<MicPermissionOutcome> checkStatus() async =>
      MicPermissionOutcome.granted;

  @override
  Future<MicPermissionOutcome> requestPermission() async =>
      MicPermissionOutcome.granted;

  @override
  Future<bool> openSettings() async => true;
}

class _FakeSpeechRecognizer implements SpeechRecognizerClient {
  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String error) onError,
  }) async =>
      true;

  @override
  Future<void> startListening({
    required void Function(String transcript, double? confidence, bool isFinal)
        onResult,
    required void Function(double level) onSoundLevel,
    SpeechLocaleOption locale = SpeechLocaleOption.enIn,
    Duration silenceTimeout = const Duration(seconds: 8),
    Duration maxDuration = const Duration(seconds: 90),
  }) async {
    onResult('Yesterday I go to school', 0.92, true);
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}
}

SpeakUpUser _makeUser({required bool isPremium}) => SpeakUpUser(
      uid: 'u_ai_1',
      name: 'Kiran Kumar',
      emailOrPhone: 'kiran@example.com',
      age: 20,
      college: 'PSG Tech',
      nativeLanguage: 'Tamil',
      goal: 'Interview',
      dailyMinutes: 30,
      level: 'Intermediate',
      streak: 1,
      isPremium: isPremium,
      createdAt: DateTime(2026, 12, 10),
    );

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AiChatMessage persistence checks', () {
    test('serializes and restores AiChatMessage cleanly', () {
      final msg = AiChatMessage(
        id: 'm1',
        isUser: false,
        rawText: '',
        tag: 'Correction',
        correctedSentence: 'I went to college.',
        explanation: 'Past tense for completed actions.',
        followUp: 'Which subjects do you enjoy?',
        createdAt: DateTime.utc(2026, 12, 10, 5, 0),
      );
      final map = msg.toStorageMap();
      final decoded = AiChatMessage.fromStorageMap(map);

      expect(decoded.id, 'm1');
      expect(decoded.isUser, isFalse);
      expect(decoded.correctedSentence, 'I went to college.');
      expect(decoded.explanation, 'Past tense for completed actions.');
      expect(decoded.followUp, 'Which subjects do you enjoy?');
    });
  });

  group('AiAssistantChatSheet UI, Retry, Quota, Premium & Voice tests', () {
    testWidgets(
        'loads history, recovers via Retry after failure, enforces 5-message free limit with Pay & Upgrade CTA, and supports voice input',
        (tester) async {
      final repo = _TestAiChatRepository(
        initialRemaining: 1,
        initialMessages: <AiChatMessage>[
          AiChatMessage(
            id: 'hist_1',
            isUser: true,
            rawText: 'How are you?',
            createdAt: DateTime(2026, 12, 10, 7, 50),
          ),
        ],
      );
      final session = AuthSession(
        user: _makeUser(isPremium: false),
        isNewUser: false,
        isEmailVerified: true,
        hasProfile: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(session)),
            aiChatRepositoryProvider.overrideWithValue(repo),
            micPermissionServiceProvider
                .overrideWithValue(_FakeMicPermissionService()),
            speechRecognizerClientProvider
                .overrideWithValue(_FakeSpeechRecognizer()),
          ],
          child: const MaterialApp(home: Scaffold(body: AiAssistantChatSheet())),
        ),
      );
      await tester.pumpAndSettle();

      // Persisted message loaded on open + free quota shown.
      expect(find.text('How are you?'), findsOneWidget);
      expect(find.text('1 free messages left today - '), findsOneWidget);

      // Voice input populates text field using shared SpeechRecognizerClient.
      await tester.tap(find.byKey(const Key('ai_chat_mic_button')));
      await tester.pumpAndSettle();
      final tf =
          tester.widget<TextField>(find.byKey(const Key('ai_chat_text_field')));
      expect(tf.controller?.text, 'Yesterday I go to school');

      // Simulate airplane-mode failure -> inline Retry button appears.
      repo.failNextCallWithNetwork = true;
      await tester.tap(find.byKey(const Key('ai_chat_send_button')));
      await tester.pumpAndSettle();

      final failedUserMsgs = find.text('Failed to send • Tap to Retry');
      expect(failedUserMsgs, findsOneWidget);

      // Tap Retry -> succeeds and saves both turns without duplicating user bubble.
      await tester.tap(failedUserMsgs);
      await tester.pumpAndSettle();

      expect(find.text('"I went to school yesterday."'), findsOneWidget);
      expect(find.text('What did you study at school?'), findsOneWidget);
      expect(find.text('0 free messages left today - '), findsOneWidget);
      expect(repo.savedMessages.length, 2);

      // Next message hits daily free limit -> Pay & Upgrade dialog + banner CTA appear.
      await tester.enterText(
          find.byKey(const Key('ai_chat_text_field')), 'Another sentence');
      await tester.tap(find.byKey(const Key('ai_chat_send_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai_dialog_pay_upgrade_button')), findsOneWidget);
      expect(find.text('Go to Premium & Pay'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_limit_upgrade_button')), findsOneWidget);
    });

    testWidgets('allows 5 free AI messages per day and asks to pay premium on the 6th',
        (tester) async {
      final repo = _TestAiChatRepository();
      final session = AuthSession(
        user: _makeUser(isPremium: false),
        isNewUser: false,
        isEmailVerified: true,
        hasProfile: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(session)),
            aiChatRepositoryProvider.overrideWithValue(repo),
            micPermissionServiceProvider
                .overrideWithValue(_FakeMicPermissionService()),
            speechRecognizerClientProvider
                .overrideWithValue(_FakeSpeechRecognizer()),
          ],
          child: const MaterialApp(home: Scaffold(body: AiAssistantChatSheet())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('5 free messages left today - '), findsOneWidget);

      for (var i = 1; i <= 5; i++) {
        await tester.enterText(
          find.byKey(const Key('ai_chat_text_field')),
          'Practice sentence $i',
        );
        await tester.tap(find.byKey(const Key('ai_chat_send_button')));
        await tester.pumpAndSettle();
      }

      expect(repo.callsMade, 5);
      expect(find.text('0 free messages left today - '), findsOneWidget);

      // Trying a 6th message triggers the premium payment prompt immediately.
      await tester.enterText(
        find.byKey(const Key('ai_chat_text_field')),
        'Sixth message should ask to pay',
      );
      await tester.tap(find.byKey(const Key('ai_chat_send_button')));
      await tester.pumpAndSettle();

      expect(repo.callsMade, 5);
      expect(find.byKey(const Key('ai_dialog_pay_upgrade_button')), findsOneWidget);
      expect(find.text('Go to Premium & Pay'), findsOneWidget);
    });

    testWidgets('premium user sees Unlimited messages badge and can send past 5',
        (tester) async {
      final repo = _TestAiChatRepository(initialRemaining: 0);
      final session = AuthSession(
        user: _makeUser(isPremium: true),
        isNewUser: false,
        isEmailVerified: true,
        hasProfile: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(session)),
            aiChatRepositoryProvider.overrideWithValue(repo),
            micPermissionServiceProvider
                .overrideWithValue(_FakeMicPermissionService()),
            speechRecognizerClientProvider
                .overrideWithValue(_FakeSpeechRecognizer()),
          ],
          child: const MaterialApp(home: Scaffold(body: AiAssistantChatSheet())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unlimited messages • SpeakUp Plus'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('ai_chat_text_field')),
          'Yesterday I go to school.');
      await tester.tap(find.byKey(const Key('ai_chat_send_button')));
      await tester.pumpAndSettle();

      expect(find.text('"I went to school yesterday."'), findsOneWidget);
      expect(repo.callsMade, 1);
    });

    testWidgets(
        'upgrading to premium after hitting 5-message limit unlocks unlimited AI immediately',
        (tester) async {
      final repo = _TestAiChatRepository(initialRemaining: 0);
      final authStream = StreamController<AuthSession?>.broadcast();
      final freeSession = AuthSession(
        user: _makeUser(isPremium: false),
        isNewUser: false,
        isEmailVerified: true,
        hasProfile: true,
      );
      final paidSession = AuthSession(
        user: _makeUser(isPremium: true),
        isNewUser: false,
        isEmailVerified: true,
        hasProfile: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) async* {
              yield freeSession;
              yield* authStream.stream;
            }),
            aiChatRepositoryProvider.overrideWithValue(repo),
            micPermissionServiceProvider
                .overrideWithValue(_FakeMicPermissionService()),
            speechRecognizerClientProvider
                .overrideWithValue(_FakeSpeechRecognizer()),
          ],
          child: const MaterialApp(home: Scaffold(body: AiAssistantChatSheet())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 free messages left today - '), findsOneWidget);

      // Simulate completing payment -> session flips to isPremium == true.
      authStream.add(paidSession);
      await tester.pumpAndSettle();

      expect(find.text('Unlimited messages • SpeakUp Plus'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('ai_chat_text_field')),
        'Yesterday I go to school.',
      );
      await tester.tap(find.byKey(const Key('ai_chat_send_button')));
      await tester.pumpAndSettle();

      expect(find.text('"I went to school yesterday."'), findsOneWidget);
      expect(repo.callsMade, 1);
      await authStream.close();
    });
  });

  group('FirebaseAiChatRepository error mapping checks', () {
    test('maps resource-exhausted to quota limit dialog state', () {
      final err = FirebaseAiChatRepository.mapFirebaseFunctionsError(
        code: 'resource-exhausted',
        isOnline: true,
      );
      expect(err.isLimitReached, isTrue);
      expect(err.isRetryable, isFalse);
    });
  });
}
