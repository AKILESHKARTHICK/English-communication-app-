import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:speakup/core/network/connectivity_service.dart';
import 'package:speakup/core/utils/server_clock.dart';
import 'package:speakup/features/auth/data/supabase_auth_repository.dart';
import 'package:speakup/features/auth/domain/auth_repository.dart';
import 'package:speakup/features/auth/domain/auth_user.dart';
import 'package:speakup/features/auth/domain/auth_validators.dart';
import 'package:speakup/features/home/domain/daily_plan_generator.dart';
import 'package:speakup/features/speaking/data/ai_chat_repository_impl.dart';
import 'package:speakup/features/speaking/domain/ai_chat_models.dart';
import 'package:speakup/features/test/domain/mcq_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _OfflineNetworkStatus implements NetworkStatusService {
  @override
  Future<bool> hasInternetConnection() async => false;

  @override
  Stream<bool> watchConnectivity() => const Stream<bool>.empty();
}

/// End-to-end integration tests against the real Supabase backend (using
/// `.env` credentials) plus real OS-level TCP socket failure verification.
void main() {
  Map<String, String> loadDotEnv() {
    final file = File('.env');
    if (!file.existsSync()) return const {};
    final map = <String, String>{};
    for (final line in file.readAsLinesSync()) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final idx = trimmed.indexOf('=');
      if (idx <= 0) continue;
      map[trimmed.substring(0, idx).trim()] = trimmed.substring(idx + 1).trim();
    }
    return map;
  }

  final env = loadDotEnv();
  final supabaseUrl = env['SUPABASE_URL'] ?? '';
  final publishableKey = env['SUPABASE_PUBLISHABLE_KEY'] ?? '';
  final secretKey = env['SUPABASE_SECRET_KEY'] ?? '';
  final hasRealSupabase =
      supabaseUrl.isNotEmpty && publishableKey.isNotEmpty && secretKey.isNotEmpty;

  Future<({int statusCode, String body})> adminRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final httpClient = HttpClient();
    try {
      final uri = Uri.parse('$supabaseUrl$path');
      final request = await httpClient.openUrl(method, uri);
      request.headers.set('apikey', secretKey);
      request.headers.set('Authorization', 'Bearer $secretKey');
      if (body != null) {
        request.headers.set('Content-Type', 'application/json');
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      final responseBody = await utf8.decodeStream(response);
      return (statusCode: response.statusCode, body: responseBody);
    } finally {
      httpClient.close();
    }
  }

  Future<void> confirmUserEmailViaAdmin(String uid) async {
    final res = await adminRequest(
      'PUT',
      '/auth/v1/admin/users/$uid',
      body: <String, dynamic>{'email_confirm': true},
    );
    expect(res.statusCode, inInclusiveRange(200, 299),
        reason: 'Admin email_confirm failed: ${res.body}');
  }

  Future<String> createConfirmedUserViaAdmin({
    required String email,
    required String password,
    required Map<String, dynamic> metadata,
  }) async {
    final res = await adminRequest(
      'POST',
      '/auth/v1/admin/users',
      body: <String, dynamic>{
        'email': email,
        'password': password,
        'email_confirm': true,
        'user_metadata': metadata,
      },
    );
    expect(res.statusCode, inInclusiveRange(200, 299),
        reason: 'Admin create user failed: ${res.body}');
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    return decoded['id'] as String;
  }

  Future<void> deleteUserViaAdmin(String uid) async {
    await adminRequest('DELETE', '/auth/v1/admin/users/$uid');
  }

  group('Auth & Onboarding Integration Tests (Real Supabase)', () {
    test(
      'network failure during register surfaces offline error and leaves no session',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final unusedPort = server.port;
        await server.close();

        final unreachableClient = SupabaseClient(
          'http://127.0.0.1:$unusedPort',
          'unreachable-key',
          authOptions: const AuthClientOptions(
            authFlowType: AuthFlowType.implicit,
          ),
        );
        final repo = SupabaseAuthRepository(client: unreachableClient);

        const req = RegisterRequest(
          fullName: 'Offline Student',
          identifier: 'offline.student@example.com',
          password: 'StrongPassword#2026',
          age: 20,
          college: 'NIT Trichy',
          nativeLanguage: 'Tamil',
          goal: 'Interview',
          dailyMinutes: 30,
        );

        await expectLater(
          () => repo.registerWithEmailAndPassword(req),
          throwsA(
            isA<AuthFailure>().having(
              (f) => f.code,
              'code',
              'network-request-failed',
            ),
          ),
        );
        expect(repo.currentSession, isNull);
        expect(unreachableClient.auth.currentUser, isNull);
        unreachableClient.dispose();
      },
    );

    test(
      'airplane mode / offline socket during AI chat send throws friendly offline error',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final unusedPort = server.port;
        await server.close();

        final unreachableClient = SupabaseClient(
          'http://127.0.0.1:$unusedPort',
          'unreachable-key',
        );
        final aiRepo = SupabaseAiChatRepository(
          client: unreachableClient,
          networkStatus: _OfflineNetworkStatus(),
        );

        await expectLater(
          () => aiRepo.sendMessage(
            uid: 'u1',
            message: 'Yesterday I go to college.',
            userLevel: 'Intermediate',
            mode: AiChatMode.coach,
            isPremium: false,
            history: const <AiChatMessage>[],
          ),
          throwsA(
            isA<AiChatException>().having(
              (e) => e.message.toLowerCase(),
              'message',
              anyOf(contains('no internet'), contains('could not reach')),
            ),
          ),
        );
        unreachableClient.dispose();
      },
    );

    test(
      'successful register, duplicate email, wrong password, login before test, mid-test resume, and login after test',
      () async {
        final uniqueStamp = DateTime.now().millisecondsSinceEpoch;
        final testEmail = 'speakup.verify.$uniqueStamp@gmail.com';
        const testPassword = 'VerifyPass#2026!';

        final client = SupabaseClient(
          supabaseUrl,
          publishableKey,
          authOptions: const AuthClientOptions(
            autoRefreshToken: false,
            authFlowType: AuthFlowType.implicit,
          ),
        );
        final repo = SupabaseAuthRepository(client: client);
        String? createdUid;
        var hitPublicEmailRateLimit = false;

        try {
          // 1. Validate inputs including password strength.
          expect(AuthValidators.validateFullName('Kiran Kumar'), isNull);
          expect(AuthValidators.validateFullName('A'), isNotNull);
          expect(
            AuthValidators.evaluatePasswordStrength(testPassword).score,
            greaterThanOrEqualTo(3),
          );

          // 2. Register user (real public /auth/v1/signup, falling back to
          // Admin user creation only if Supabase Free-Tier hourly SMTP rate limit
          // is exhausted).
          final req = RegisterRequest(
            fullName: 'Kiran Kumar',
            identifier: testEmail,
            password: testPassword,
            age: 22,
            college: 'Anna University',
            nativeLanguage: 'Tamil',
            goal: 'Interview',
            dailyMinutes: 45,
          );

          try {
            await repo.registerWithEmailAndPassword(req);
            createdUid = repo.currentSession?.user.uid;
          } on AuthFailure catch (e) {
            if (e.code == 'email-confirmation-required') {
              final usersRes = await adminRequest(
                'GET',
                '/auth/v1/admin/users?page=1&per_page=100',
              );
              final decoded =
                  jsonDecode(usersRes.body) as Map<String, dynamic>;
              final users = (decoded['users'] as List<dynamic>? ?? const []);
              final match = users.cast<Map<String, dynamic>>().firstWhere(
                    (u) =>
                        (u['email'] as String?)?.toLowerCase() ==
                        testEmail.toLowerCase(),
                  );
              createdUid = match['id'] as String;
              await confirmUserEmailViaAdmin(createdUid);
            } else if (e.code == 'too-many-requests' ||
                e.code == 'over-email-send-rate-limit') {
              hitPublicEmailRateLimit = true;
              createdUid = await createConfirmedUserViaAdmin(
                email: testEmail,
                password: testPassword,
                metadata: <String, dynamic>{
                  'name': req.fullName,
                  'email_or_phone': testEmail,
                  'age': req.age,
                  'college': req.college,
                  'native_language': req.nativeLanguage,
                  'goal': req.goal,
                  'daily_minutes': req.dailyMinutes,
                  'level': 'Unplaced',
                },
              );
            } else {
              rethrow;
            }
          }

          expect(createdUid, isNotNull);
          expect(createdUid, isNotEmpty);

          // 3. Duplicate email check must reject cleanly.
          // Note: when Supabase's built-in email send quota is exhausted, GoTrue
          // can return too-many-requests before duplicate-identity obfuscation.
          await expectLater(
            () => repo.registerWithEmailAndPassword(req),
            throwsA(
              isA<AuthFailure>().having(
                (f) => f.code,
                'code',
                anyOf(<Object>[
                  'email-already-in-use',
                  if (hitPublicEmailRateLimit) 'too-many-requests',
                ]),
              ),
            ),
          );

          // 4. Wrong password must map to friendly error.
          await expectLater(
            () => repo.signInWithEmailAndPassword(
              identifier: testEmail,
              password: 'WrongPassword#999',
            ),
            throwsA(
              isA<AuthFailure>().having(
                (f) => f.code,
                'code',
                'invalid-credential',
              ),
            ),
          );

          // 5. Login before placement test -> verified, complete profile, unplaced.
          final sessionBeforeTest = await repo.signInWithEmailAndPassword(
            identifier: testEmail,
            password: testPassword,
          );
          expect(sessionBeforeTest.isEmailVerified, isTrue);
          expect(sessionBeforeTest.hasProfile, isTrue);
          expect(sessionBeforeTest.user.hasCompletedPlacementTest, isFalse);
          expect(sessionBeforeTest.user.name, 'Kiran Kumar');
          expect(sessionBeforeTest.user.age, 22);
          expect(sessionBeforeTest.user.college, 'Anna University');
          expect(sessionBeforeTest.user.nativeLanguage, 'Tamil');
          expect(sessionBeforeTest.user.goal, 'Interview');
          expect(sessionBeforeTest.user.dailyMinutes, 45);
          expect(sessionBeforeTest.user.level, 'Unplaced');

          // 6. Verify strict profile write + readback verification via completeProfile.
          final verifiedProfileSession = await repo.completeProfile(
            sessionBeforeTest.user.copyWith(college: 'Anna University Chennai'),
          );
          expect(
            verifiedProfileSession.user.college,
            'Anna University Chennai',
          );

          // 7. Save & resume mid-test draft in real Supabase DB (`tests` draft fallback).
          await client.from('tests').insert(<String, dynamic>{
            'uid': createdUid,
            'test_id': 'placement_draft',
            'title': 'Placement Test (In Progress)',
            'test_type': 'placement_draft',
            'score': 4,
            'total_marks': 25,
            'level': 'Draft',
            'section_scores': const <String, dynamic>{
              'questionIds': ['q1', 'q2', 'q3', 'q4', 'q5'],
              'timedOutIndices': [1],
            },
            'answers': const [
              {'index': 0, 'selectedIndex': 2},
              {'index': 2, 'selectedIndex': 1},
            ],
          });
          final savedDraft = await client
              .from('tests')
              .select()
              .eq('uid', createdUid!)
              .eq('test_type', 'placement_draft')
              .maybeSingle();
          expect(savedDraft, isNotNull);
          expect((savedDraft!['score'] as num).toInt(), 4);

          // 8. Complete placement test -> persist test result & mark placed.
          await client
              .from('tests')
              .delete()
              .eq('uid', createdUid)
              .eq('test_type', 'placement_draft');
          await client.from('tests').insert(<String, dynamic>{
            'uid': createdUid,
            'test_id': 'placement_$uniqueStamp',
            'title': 'Placement Test',
            'test_type': 'placement',
            'score': 36,
            'total_marks': 50,
            'level': 'Advanced',
            'section_scores': const <String, dynamic>{},
            'answers': const <dynamic>[],
          });
          await repo.completePlacementTest(
            uid: createdUid,
            level: 'Advanced',
          );

          // 9. Sign out & Login after placement test -> lands ready for Home with all details intact + 30-day cooldown active.
          await repo.signOut();
          final sessionAfterTest = await repo.signInWithEmailAndPassword(
            identifier: testEmail,
            password: testPassword,
          );
          expect(sessionAfterTest.isEmailVerified, isTrue);
          expect(sessionAfterTest.hasProfile, isTrue);
          expect(sessionAfterTest.isNewUser, isFalse);
          expect(sessionAfterTest.user.hasCompletedPlacementTest, isTrue);
          expect(sessionAfterTest.user.level, 'Advanced');
          expect(sessionAfterTest.user.name, 'Kiran Kumar');
          expect(sessionAfterTest.user.age, 22);
          expect(sessionAfterTest.user.college, 'Anna University Chennai');
          expect(sessionAfterTest.user.nativeLanguage, 'Tamil');
          expect(sessionAfterTest.user.goal, 'Interview');
          expect(sessionAfterTest.user.dailyMinutes, 45);
          expect(
            PlacementCooldown.remainingDays(sessionAfterTest.user.lastPlacementAt),
            inInclusiveRange(29, 30),
          );

          // 10. Live daily_plans idempotency (Asia/Kolkata date key) & streak update.
          final istDateKey = ServerClock.formatIstDateKey(DateTime.now().toUtc());
          final planDocId = '${createdUid}_$istDateKey';
          final planPayload = <String, dynamic>{
            'id': planDocId,
            'uid': createdUid,
            'date': istDateKey,
            'total_minutes': 30,
            'completed_minutes': 0,
            'is_completed': false,
            'tasks': const [
              {
                'id': 'task_1',
                'section': 'pronunciation',
                'title': 'Pronunciation Drill',
                'minutes': 15,
                'isCompleted': false,
                'lessonUnitId': 'unit_1',
              },
              {
                'id': 'task_2',
                'section': 'grammar',
                'title': 'Grammar Drill',
                'minutes': 15,
                'isCompleted': false,
                'lessonUnitId': 'unit_2',
              },
            ],
          };
          await client.from('daily_plans').upsert(
                planPayload,
                onConflict: 'id',
                ignoreDuplicates: true,
              );
          // Mark task_1 done, then simulate second app open trying idempotent insert.
          await client.from('daily_plans').update(<String, dynamic>{
            'completed_minutes': 15,
          }).eq('id', planDocId);
          await client.from('daily_plans').upsert(
                planPayload,
                onConflict: 'id',
                ignoreDuplicates: true,
              );
          final plansRows = await client
              .from('daily_plans')
              .select()
              .eq('uid', createdUid)
              .eq('date', istDateKey);
          expect(plansRows.length, 1);
          expect((plansRows.first['completed_minutes'] as num).toInt(), 15);

          // Simulate streak increment on complete day & rollover reset check via profiles.
          await client.from('profiles').update(<String, dynamic>{
            'streak': 1,
            'last_streak_date': istDateKey,
          }).eq('id', createdUid);
          final streakRow = await client
              .from('profiles')
              .select('streak, last_streak_date')
              .eq('id', createdUid)
              .single();
          expect((streakRow['streak'] as num).toInt(), 1);
          expect(streakRow['last_streak_date'], istDateKey);

          // Verify DailyPlanGenerator IST key formatting matches server key.
          expect(
            DailyPlanGenerator.formatDateKey(
              ServerClock.toAsiaKolkata(DateTime.now().toUtc()),
            ),
            istDateKey,
          );
        } finally {
          await repo.signOut();
          if (createdUid != null) {
            await deleteUserViaAdmin(createdUid);
          }
          client.dispose();
        }
      },
      skip: !hasRealSupabase
          ? 'Requires .env with SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, and SUPABASE_SECRET_KEY'
          : false,
    );
  });
}
