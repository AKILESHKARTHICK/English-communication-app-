import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/supabase_bootstrap.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_user.dart';
import '../domain/auth_validators.dart';

/// Supabase Auth + PostgREST `profiles` implementation of [AuthRepository].
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({SupabaseClient? client})
      : _client = client ?? SupabaseBootstrap.client;

  final SupabaseClient _client;
  final StreamController<AuthSession?> _sessionUpdates =
      StreamController<AuthSession?>.broadcast();
  AuthSession? _latestSession;

  String? get _webRedirectUrl => kIsWeb ? Uri.base.origin : null;

  @override
  AuthSession? get currentSession => _latestSession;

  @override
  Stream<AuthSession?> authStateChanges() {
    late StreamController<AuthSession?> controller;
    StreamSubscription<AuthState>? authSub;
    StreamSubscription<AuthSession?>? updateSub;

    Future<void> emitForUser(User? authUser) async {
      if (authUser == null) {
        _latestSession = null;
        if (!controller.isClosed) controller.add(null);
        return;
      }

      var effectiveUser = authUser;
      try {
        final refreshed = await _client.auth.getUser();
        if (refreshed.user != null) {
          effectiveUser = refreshed.user!;
        }
      } on AuthException catch (e) {
        final lower = e.message.toLowerCase();
        final code = e.code?.toLowerCase() ?? '';
        final missingAccount = code == 'user_not_found' ||
            code == 'session_not_found' ||
            e.statusCode == '401' ||
            e.statusCode == '403' ||
            e.statusCode == '404' ||
            lower.contains('does not exist') ||
            lower.contains('sub claim') ||
            lower.contains('user not found');
        if (missingAccount) {
          try {
            await _client.auth.signOut();
          } catch (_) {}
          _latestSession = null;
          if (!controller.isClosed) controller.add(null);
          return;
        }
      } catch (_) {
        // Keep cached session if network/server is temporarily unreachable.
      }

      try {
        final session = await _loadOrSeedUserSession(effectiveUser);
        _latestSession = session;
        if (!controller.isClosed) controller.add(session);
      } catch (_) {
        final fallback = _sessionFromMetadata(effectiveUser, hasProfile: false);
        _latestSession = fallback;
        if (!controller.isClosed) controller.add(fallback);
      }
    }

    controller = StreamController<AuthSession?>(
      onListen: () {
        unawaited(emitForUser(_client.auth.currentUser));
        authSub = _client.auth.onAuthStateChange.listen((data) {
          unawaited(emitForUser(data.session?.user ?? _client.auth.currentUser));
        });
        updateSub = _sessionUpdates.stream.listen((session) {
          if (!controller.isClosed) controller.add(session);
        });
      },
      onCancel: () async {
        await authSub?.cancel();
        await updateSub?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Future<AuthSession> signInWithEmailAndPassword({
    required String identifier,
    required String password,
  }) async {
    final trimmed = identifier.trim();
    if (!AuthValidators.isValidEmail(trimmed) &&
        !AuthValidators.isValidPhone(trimmed)) {
      throw const AuthFailure(
        'Please enter a valid email address or phone number.',
        code: 'invalid-email',
      );
    }

    try {
      final response = AuthValidators.isValidEmail(trimmed)
          ? await _client.auth.signInWithPassword(
              email: trimmed,
              password: password,
            )
          : await _client.auth.signInWithPassword(
              phone: _normalizePhone(trimmed),
              password: password,
            );
      final user = response.user;
      if (user == null) {
        throw const AuthFailure('Sign-in failed. Please try again.');
      }

      final session = await _loadOrSeedUserSession(user);
      _latestSession = session;
      _sessionUpdates.add(session);
      unawaited(_recordLoginEvent(session.user, loginMethod: 'password'));
      return session;
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (e is AuthFailure) rethrow;
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Please check your network and try again.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Sign-in failed: $e');
    }
  }

  @override
  Future<AuthSession> registerWithEmailAndPassword(
    RegisterRequest request,
  ) async {
    final trimmedIdentifier = request.identifier.trim();
    final isEmail = AuthValidators.isValidEmail(trimmedIdentifier);
    final isPhone = AuthValidators.isValidPhone(trimmedIdentifier);

    if (!isEmail && !isPhone) {
      throw const AuthFailure(
        'Please enter a valid email address or phone number.',
        code: 'invalid-email',
      );
    }

    try {
      final metadata = <String, dynamic>{
        'name': request.fullName.trim(),
        'email_or_phone': trimmedIdentifier,
        'age': request.age,
        'college': request.college.trim(),
        'native_language': request.nativeLanguage,
        'goal': request.goal,
        'daily_minutes': request.dailyMinutes,
        'level': 'Unplaced',
        'test_completed': false,
      };

      final response = isEmail
          ? await _client.auth.signUp(
              email: trimmedIdentifier,
              password: request.password,
              data: metadata,
              emailRedirectTo: _webRedirectUrl,
            )
          : await _client.auth.signUp(
              phone: _normalizePhone(trimmedIdentifier),
              password: request.password,
              data: metadata,
            );

      final authUser = response.user;
      if (authUser == null) {
        throw const AuthFailure('Could not create account. Please try again.');
      }

      // Supabase returns an obfuscated User with empty identities when an
      // already-confirmed account signs up again while autoconfirm is disabled.
      if (authUser.identities != null && authUser.identities!.isEmpty) {
        throw const AuthFailure(
          'An account already exists with this email or phone. Please log in instead.',
          code: 'email-already-in-use',
        );
      }

      if (response.session == null) {
        throw AuthFailure(
          'We sent a verification link to $trimmedIdentifier. Confirm your email to continue.',
          code: 'email-confirmation-required',
        );
      }

      final newUser = SpeakUpUser(
        uid: authUser.id,
        name: request.fullName.trim(),
        emailOrPhone: trimmedIdentifier,
        age: request.age,
        college: request.college.trim(),
        nativeLanguage: request.nativeLanguage,
        goal: request.goal,
        dailyMinutes: request.dailyMinutes,
        level: 'Unplaced',
        streak: 0,
        isPremium: false,
        createdAt: DateTime.now(),
        hasCompletedPlacementTest: false,
      );

      final verifiedUser = await _writeAndVerifyProfileWithRollback(
        newUser,
        deleteAuthOnFailure: true,
      );
      unawaited(
        _upsertRegisteredRecord(
          verifiedUser,
          authProvider: isEmail ? 'email' : 'phone',
        ),
      );
      unawaited(
        _recordLoginEvent(
          verifiedUser,
          loginMethod: isEmail ? 'register_email' : 'register_phone',
        ),
      );

      final isVerified = !isEmail || _isUserEmailVerified(authUser);
      final session = AuthSession(
        user: verifiedUser,
        isNewUser: true,
        isEmailVerified: isVerified,
        hasProfile: true,
      );
      _latestSession = session;
      _sessionUpdates.add(session);
      return session;
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (e is AuthFailure) rethrow;
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Registration could not be completed. Please try again.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Could not create account: $e');
    }
  }

  @override
  Future<AuthSession> signInWithGoogle() async {
    try {
      final launched = await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: _webRedirectUrl,
      );
      if (!launched) {
        throw const AuthFailure(
          'Could not start Google Sign-In. Check Supabase OAuth settings.',
          code: 'oauth-failed',
        );
      }
      final currentUser = _client.auth.currentUser;
      if (currentUser == null) {
        throw const AuthFailure(
          'Complete Google Sign-In in the opened window to continue.',
          code: 'canceled',
        );
      }
      final session = await _loadOrSeedUserSession(currentUser);
      _latestSession = session;
      _sessionUpdates.add(session);
      unawaited(_upsertRegisteredRecord(session.user, authProvider: 'google'));
      unawaited(_recordLoginEvent(session.user, loginMethod: 'google'));
      return session;
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (e is AuthFailure) rethrow;
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Could not connect to Google Sign-In.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Google sign-in failed: $e');
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: _webRedirectUrl,
      );
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Could not send password reset email.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Unable to send reset email right now: $e');
    }
  }

  @override
  Future<void> resendVerificationEmail(String email) async {
    final trimmed = email.trim();
    if (!AuthValidators.isValidEmail(trimmed)) {
      throw const AuthFailure(
        'Please enter a valid email address to resend verification.',
        code: 'invalid-email',
      );
    }
    try {
      await _client.auth.resend(
        type: OtpType.signup,
        email: trimmed,
        emailRedirectTo: _webRedirectUrl,
      );
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Could not resend verification email.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Could not resend verification email: $e');
    }
  }

  @override
  Future<AuthSession> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    final trimmedEmail = email.trim();
    final cleanCode = code.trim().replaceAll(RegExp(r'\s+'), '');
    if (!AuthValidators.isValidEmail(trimmedEmail)) {
      throw const AuthFailure(
        'Please enter a valid email address.',
        code: 'invalid-email',
      );
    }
    if (cleanCode.length < 6) {
      throw const AuthFailure(
        'Enter the 6-digit verification code from your email.',
        code: 'invalid-otp',
      );
    }

    try {
      AuthResponse response;
      try {
        response = await _client.auth.verifyOTP(
          type: OtpType.signup,
          email: trimmedEmail,
          token: cleanCode,
        );
      } on AuthException {
        response = await _client.auth.verifyOTP(
          type: OtpType.email,
          email: trimmedEmail,
          token: cleanCode,
        );
      }
      final user = response.user ?? _client.auth.currentUser;
      if (user == null) {
        throw const AuthFailure(
          'Invalid or expired verification code. Try resending.',
          code: 'invalid-otp',
        );
      }
      final session = await _loadOrSeedUserSession(user);
      _latestSession = session;
      _sessionUpdates.add(session);
      return session;
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (e is AuthFailure) rethrow;
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Check your network and try again.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Verification failed: $e');
    }
  }

  @override
  Future<void> sendLoginOtp(String email) async {
    final trimmed = email.trim();
    if (!AuthValidators.isValidEmail(trimmed)) {
      throw const AuthFailure(
        'Please enter a valid email address.',
        code: 'invalid-email',
      );
    }
    try {
      await _client.auth.signInWithOtp(
        email: trimmed,
        emailRedirectTo: _webRedirectUrl,
        shouldCreateUser: false,
      );
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Check your network and try again.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Could not send login code: $e');
    }
  }

  @override
  Future<AuthSession> verifyLoginOtp({
    required String email,
    required String code,
  }) async {
    final trimmedEmail = email.trim();
    final cleanCode = code.trim().replaceAll(RegExp(r'\s+'), '');
    if (!AuthValidators.isValidEmail(trimmedEmail)) {
      throw const AuthFailure(
        'Please enter a valid email address.',
        code: 'invalid-email',
      );
    }
    if (cleanCode.length < 6) {
      throw const AuthFailure(
        'Enter the 6-digit login code sent to your email.',
        code: 'invalid-otp',
      );
    }
    try {
      final response = await _client.auth.verifyOTP(
        type: OtpType.email,
        email: trimmedEmail,
        token: cleanCode,
      );
      final cleanUser = response.user ?? _client.auth.currentUser;
      if (cleanUser == null) {
        throw const AuthFailure(
          'Invalid or expired login code. Request a new code.',
          code: 'invalid-otp',
        );
      }
      final session = await _loadOrSeedUserSession(cleanUser);
      _latestSession = session;
      _sessionUpdates.add(session);
      unawaited(_recordLoginEvent(session.user, loginMethod: 'email_otp'));
      return session;
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    } catch (e) {
      if (e is AuthFailure) rethrow;
      if (_isNetworkError(e)) {
        throw const AuthFailure(
          'No internet connection. Check your network and try again.',
          code: 'network-request-failed',
        );
      }
      throw AuthFailure('Code login failed: $e');
    }
  }

  @override
  Future<AuthSession?> refreshVerificationStatus({
    String? email,
    String? password,
  }) async {
    final currentUser = _client.auth.currentUser;
    if (currentUser != null) {
      try {
        final refreshed = await _client.auth.getUser();
        final user = refreshed.user ?? currentUser;
        final session = await _loadOrSeedUserSession(user);
        _latestSession = session;
        _sessionUpdates.add(session);
        return session;
      } on AuthException catch (e) {
        throw _mapSupabaseAuthException(e);
      } catch (e) {
        if (_isNetworkError(e)) {
          throw const AuthFailure(
            'No internet connection. Check your network and try again.',
            code: 'network-request-failed',
          );
        }
        rethrow;
      }
    }

    if (email != null &&
        email.trim().isNotEmpty &&
        password != null &&
        password.isNotEmpty) {
      return signInWithEmailAndPassword(
        identifier: email.trim(),
        password: password,
      );
    }

    return null;
  }

  @override
  Future<AuthSession> completeProfile(SpeakUpUser profile) async {
    final verifiedUser = await _writeAndVerifyProfileWithRollback(
      profile,
      deleteAuthOnFailure: false,
    );
    unawaited(_upsertRegisteredRecord(verifiedUser, authProvider: 'email'));

    try {
      await _client.auth.updateUser(
        UserAttributes(
          data: <String, dynamic>{
            'name': verifiedUser.name,
            if (verifiedUser.emailOrPhone.isNotEmpty)
              'email_or_phone': verifiedUser.emailOrPhone,
            'age': verifiedUser.age,
            'college': verifiedUser.college,
            'native_language': verifiedUser.nativeLanguage,
            'goal': verifiedUser.goal,
            'daily_minutes': verifiedUser.dailyMinutes,
            'level': verifiedUser.level,
            'test_completed': verifiedUser.hasCompletedPlacementTest,
          },
        ),
      );
    } catch (_) {}

    final authUser = _client.auth.currentUser;
    final session = AuthSession(
      user: verifiedUser,
      isNewUser: !verifiedUser.hasCompletedPlacementTest,
      isEmailVerified:
          authUser == null ? true : _isUserEmailVerified(authUser),
      hasProfile: true,
    );
    _latestSession = session;
    _sessionUpdates.add(session);
    return session;
  }

  @override
  Future<void> completePlacementTest({
    required String uid,
    required String level,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    try {
      final updatedRow = await _safeProfileUpdate(
        uid: uid,
        extendedFields: <String, dynamic>{
          'level': level,
          'test_completed': true,
          'last_placement_at': nowIso,
          'updated_at': nowIso,
        },
        coreFields: <String, dynamic>{
          'level': level,
          'updated_at': nowIso,
        },
      );

      if (updatedRow == null) {
        final authUser = _client.auth.currentUser;
        if (authUser != null && authUser.id == uid) {
          final base = _sessionFromMetadata(authUser).user.copyWith(
            level: level,
            hasCompletedPlacementTest: true,
            lastPlacementAt: DateTime.now(),
          );
          await _upsertProfileBestEffort(base);
        }
      }
    } catch (_) {
      // Fall through so metadata + session update still succeed.
    }

    try {
      await _client.auth.updateUser(
        UserAttributes(
          data: <String, dynamic>{
            'level': level,
            'test_completed': true,
            'last_placement_at': nowIso,
          },
        ),
      );
    } catch (_) {}

    final current = _latestSession;
    if (current != null && current.user.uid == uid) {
      _latestSession = AuthSession(
        user: current.user.copyWith(
          level: level,
          hasCompletedPlacementTest: true,
          lastPlacementAt: DateTime.now(),
        ),
        isNewUser: false,
        isEmailVerified: current.isEmailVerified,
        hasProfile: true,
      );
      _sessionUpdates.add(_latestSession);
      return;
    }

    final authUser = _client.auth.currentUser;
    if (authUser != null && authUser.id == uid) {
      final loaded = await _loadOrSeedUserSession(authUser);
      _latestSession = AuthSession(
        user: loaded.user.copyWith(
          level: level,
          hasCompletedPlacementTest: true,
          lastPlacementAt: loaded.user.lastPlacementAt ?? DateTime.now(),
        ),
        isNewUser: false,
        isEmailVerified: loaded.isEmailVerified,
        hasProfile: true,
      );
      _sessionUpdates.add(_latestSession);
    }
  }

  @override
  Future<void> updateUserProfile(SpeakUpUser updatedUser) async {
    await _upsertProfileBestEffort(updatedUser);
    unawaited(_upsertRegisteredRecord(updatedUser, authProvider: 'email'));

    try {
      await _client.auth.updateUser(
        UserAttributes(
          data: <String, dynamic>{
            'name': updatedUser.name,
            if (updatedUser.emailOrPhone.isNotEmpty)
              'email_or_phone': updatedUser.emailOrPhone,
            'age': updatedUser.age,
            'college': updatedUser.college,
            'native_language': updatedUser.nativeLanguage,
            'goal': updatedUser.goal,
            'daily_minutes': updatedUser.dailyMinutes,
            'level': updatedUser.level,
            'test_completed': updatedUser.hasCompletedPlacementTest,
            if (updatedUser.photoUrl != null) 'photo_url': updatedUser.photoUrl,
          },
        ),
      );
    } catch (_) {}

    final current = _latestSession;
    if (current != null && current.user.uid == updatedUser.uid) {
      _latestSession = current.copyWith(user: updatedUser, hasProfile: true);
      _sessionUpdates.add(_latestSession);
    }
  }

  @override
  Future<void> changePassword(String newPassword) async {
    if (_client.auth.currentUser == null) {
      throw const AuthFailure('Please sign in again to change your password.');
    }
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
    } on AuthException catch (e) {
      throw _mapSupabaseAuthException(e);
    }
  }

  @override
  Future<void> deleteAccount() async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    final uid = user.id;

    try {
      await _client.storage.from('avatars').remove(<String>[
        '$uid/profile_photo.jpg',
      ]);
    } catch (_) {}

    for (final table in const <String>[
      'placement_progress',
      'daily_plans',
      'tests',
      'speech_attempts',
      'progress',
      'leaderboard',
      'pronounce_rounds',
    ]) {
      try {
        await _client.from(table).delete().eq('uid', uid);
      } catch (_) {}
    }

    try {
      await _client.from('profiles').delete().eq('id', uid);
    } catch (_) {}

    try {
      await _client.rpc<void>('delete_my_account');
    } catch (_) {}

    await signOut();
  }

  @override
  Future<void> signOut() async {
    _latestSession = null;
    await _client.auth.signOut();
    _sessionUpdates.add(null);
  }

  Future<SpeakUpUser> _writeAndVerifyProfileWithRollback(
    SpeakUpUser expected, {
    required bool deleteAuthOnFailure,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _upsertProfileStrict(expected);
        final readBack = await _client
            .from('profiles')
            .select()
            .eq('id', expected.uid)
            .maybeSingle();

        if (readBack != null && _profileRowMatches(readBack, expected)) {
          return SpeakUpUser.fromMap(<String, dynamic>{
            ...readBack,
            if ((readBack['email_or_phone'] as String?)?.isNotEmpty != true &&
                expected.emailOrPhone.isNotEmpty)
              'email_or_phone': expected.emailOrPhone,
          });
        }
      } catch (e) {
        if (attempt == 1) {
          if (deleteAuthOnFailure) {
            await _rollbackHalfCreatedUser();
          }
          if (_isNetworkError(e)) {
            throw const AuthFailure(
              'Network error while saving and verifying your profile. Account creation was rolled back.',
              code: 'network-request-failed',
            );
          }
          throw const AuthFailure(
            'Could not save and verify your profile in the database. Please try again.',
            code: 'profile-verification-failed',
          );
        }
      }
    }

    if (deleteAuthOnFailure) {
      await _rollbackHalfCreatedUser();
    }
    throw const AuthFailure(
      'Saved profile did not match your entered details after retry. Please try again.',
      code: 'profile-verification-failed',
    );
  }

  Future<void> _rollbackHalfCreatedUser() async {
    try {
      await _client.rpc<void>('delete_my_account');
    } catch (_) {}
    try {
      await _client.auth.signOut();
    } catch (_) {}
    _latestSession = null;
    _sessionUpdates.add(null);
  }

  bool _profileRowMatches(Map<String, dynamic> row, SpeakUpUser expected) {
    return (row['name'] as String?)?.trim() == expected.name.trim() &&
        (row['age'] as num?)?.toInt() == expected.age &&
        (row['college'] as String?)?.trim() == expected.college.trim() &&
        (row['native_language'] as String?)?.trim() ==
            expected.nativeLanguage.trim() &&
        (row['goal'] as String?)?.trim() == expected.goal.trim() &&
        (row['daily_minutes'] as num?)?.toInt() == expected.dailyMinutes &&
        (row['level'] as String?)?.trim() == expected.level.trim();
  }

  Future<AuthSession> _loadOrSeedUserSession(User authUser) async {
    final isVerified = _isUserEmailVerified(authUser);

    Map<String, dynamic>? row;
    var profileFetchFailed = false;
    try {
      row = await _client
          .from('profiles')
          .select()
          .eq('id', authUser.id)
          .maybeSingle();
    } catch (_) {
      profileFetchFailed = true;
      row = null;
    }

    String? placedLevelFromTests;
    DateTime? latestPlacementAt;
    try {
      final placementTest = await _client
          .from('tests')
          .select('level, created_at')
          .eq('uid', authUser.id)
          .eq('test_type', 'placement')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      final raw = placementTest?['level'] as String?;
      if (raw != null && raw.isNotEmpty && raw != 'Unplaced') {
        placedLevelFromTests = raw;
      }
      final rawDate = placementTest?['created_at'] as String?;
      if (rawDate != null) {
        latestPlacementAt = DateTime.tryParse(rawDate);
      }
    } catch (_) {}

    if (row != null) {
      var reconciled = _userFromProfileRow(
        row,
        authUser,
        placedLevelFromTests: placedLevelFromTests,
        latestPlacementAt: latestPlacementAt,
      );
      if (!reconciled.isPremium) {
        try {
          final paidOrder = await _client
              .from('payment_orders')
              .select('id')
              .eq('uid', authUser.id)
              .eq('status', 'paid')
              .limit(1)
              .maybeSingle();
          if (paidOrder != null) {
            reconciled = reconciled.copyWith(isPremium: true);
          }
        } catch (_) {}
      }
      if (_needsProfileRepair(row, reconciled)) {
        await _upsertProfileBestEffort(reconciled);
      }
      final complete = _isProfileComplete(reconciled);
      return AuthSession(
        user: reconciled,
        isNewUser: !reconciled.hasCompletedPlacementTest,
        isEmailVerified: isVerified,
        hasProfile: complete,
      );
    }

    if (_hasRegistrationMetadata(authUser)) {
      final seeded = _sessionFromMetadata(
        authUser,
        placedLevelFromTests: placedLevelFromTests,
        latestPlacementAt: latestPlacementAt,
        hasProfile: true,
      );
      if (!profileFetchFailed) {
        await _upsertProfileBestEffort(seeded.user);
      }
      return seeded;
    }

    return _sessionFromMetadata(
      authUser,
      placedLevelFromTests: placedLevelFromTests,
      latestPlacementAt: latestPlacementAt,
      hasProfile: false,
    );
  }

  bool _isUserEmailVerified(User authUser) {
    final hasEmail = authUser.email != null && authUser.email!.trim().isNotEmpty;
    if (!hasEmail) return true;
    return authUser.emailConfirmedAt != null &&
        authUser.emailConfirmedAt!.trim().isNotEmpty;
  }

  bool _hasRegistrationMetadata(User authUser) {
    final meta = authUser.userMetadata ?? const <String, dynamic>{};
    final name = (meta['name'] as String?)?.trim() ?? '';
    final college = (meta['college'] as String?)?.trim() ?? '';
    return name.isNotEmpty && name != 'Student' && college.isNotEmpty;
  }

  bool _isProfileComplete(SpeakUpUser user) {
    return user.name.trim().length >= 2 &&
        user.name.trim() != 'Student' &&
        user.college.trim().length >= 2;
  }

  bool _needsProfileRepair(
    Map<String, dynamic> row,
    SpeakUpUser reconciled,
  ) {
    return (row['name'] as String? ?? '') != reconciled.name ||
        (row['age'] as num?)?.toInt() != reconciled.age ||
        (row['college'] as String? ?? '') != reconciled.college ||
        (row['native_language'] as String? ?? '') != reconciled.nativeLanguage ||
        (row['goal'] as String? ?? '') != reconciled.goal ||
        (row['daily_minutes'] as num?)?.toInt() != reconciled.dailyMinutes ||
        (row['level'] as String? ?? '') != reconciled.level;
  }

  Future<void> _upsertProfileStrict(SpeakUpUser user) async {
    final nowIso = DateTime.now().toIso8601String();
    final corePayload = <String, dynamic>{
      'id': user.uid,
      'name': user.name,
      'age': user.age,
      'college': user.college,
      'native_language': user.nativeLanguage,
      'goal': user.goal,
      'daily_minutes': user.dailyMinutes,
      'level': user.level,
      'streak': user.streak,
      if (user.isPremium) 'is_premium': true,
      'notification_hour': user.notificationHour,
      'notification_minute': user.notificationMinute,
      if (user.photoUrl != null) 'photo_url': user.photoUrl,
      'updated_at': nowIso,
    };
    final extendedPayload = <String, dynamic>{
      ...corePayload,
      if (user.emailOrPhone.isNotEmpty) 'email_or_phone': user.emailOrPhone,
      'test_completed': user.hasCompletedPlacementTest,
      if (user.lastPlacementAt != null)
        'last_placement_at': user.lastPlacementAt!.toIso8601String(),
    };

    try {
      await _client.from('profiles').upsert(extendedPayload);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST204' || e.message.contains('column')) {
        await _client.from('profiles').upsert(corePayload);
        return;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _safeProfileUpdate({
    required String uid,
    required Map<String, dynamic> extendedFields,
    required Map<String, dynamic> coreFields,
  }) async {
    try {
      return await _client
          .from('profiles')
          .update(extendedFields)
          .eq('id', uid)
          .select()
          .maybeSingle();
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST204' || e.message.contains('column')) {
        return await _client
            .from('profiles')
            .update(coreFields)
            .eq('id', uid)
            .select()
            .maybeSingle();
      }
      rethrow;
    }
  }

  Future<void> _upsertProfileBestEffort(SpeakUpUser user) async {
    try {
      await _upsertProfileStrict(user);
    } catch (_) {
      // Keep auth functional even if network or table is temporarily unavailable.
    }
  }

  Future<void> _upsertRegisteredRecord(
    SpeakUpUser user, {
    required String authProvider,
  }) async {
    try {
      final authUser = _client.auth.currentUser;
      final email = authUser?.email?.trim() ??
          (user.emailOrPhone.contains('@') ? user.emailOrPhone.trim() : '');
      final phone = authUser?.phone?.trim() ??
          (!user.emailOrPhone.contains('@') ? user.emailOrPhone.trim() : '');
      await _client.from('registered').upsert(<String, dynamic>{
        'uid': user.uid,
        'name': user.name,
        'email': email,
        'phone': phone,
        'email_or_phone': user.emailOrPhone,
        'age': user.age,
        'college': user.college,
        'native_language': user.nativeLanguage,
        'goal': user.goal,
        'daily_minutes': user.dailyMinutes,
        'level': user.level,
        if (user.isPremium) 'is_premium': true,
        'auth_provider': authProvider,
        'registered_at': user.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'uid');
    } catch (_) {
      // Non-blocking table sync if DB migration hasn't been applied yet.
    }
  }

  Future<void> _recordLoginEvent(
    SpeakUpUser user, {
    required String loginMethod,
  }) async {
    try {
      final authUser = _client.auth.currentUser;
      final email = authUser?.email?.trim() ??
          (user.emailOrPhone.contains('@') ? user.emailOrPhone.trim() : '');
      final phone = authUser?.phone?.trim() ??
          (!user.emailOrPhone.contains('@') ? user.emailOrPhone.trim() : '');
      await _client.from('login').insert(<String, dynamic>{
        'uid': user.uid,
        'name': user.name,
        'email': email,
        'phone': phone,
        'email_or_phone': user.emailOrPhone,
        'login_method': loginMethod,
        'logged_in_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // Non-blocking table sync if DB migration hasn't been applied yet.
    }
  }

  AuthSession _sessionFromMetadata(
    User authUser, {
    String? placedLevelFromTests,
    DateTime? latestPlacementAt,
    bool hasProfile = true,
  }) {
    final meta = authUser.userMetadata ?? const <String, dynamic>{};
    final metaLevel = (meta['level'] as String?)?.trim();
    final levelValue = (placedLevelFromTests != null)
        ? placedLevelFromTests
        : (metaLevel != null && metaLevel.isNotEmpty ? metaLevel : 'Unplaced');

    final emailOrPhone = _pickNonEmpty(
          meta['email_or_phone'] as String?,
          authUser.email ?? authUser.phone,
        ) ??
        '';

    final user = SpeakUpUser(
      uid: authUser.id,
      name: _pickNonEmpty(meta['name'] as String?, meta['full_name'] as String?) ??
          'Student',
      emailOrPhone: emailOrPhone,
      age: (meta['age'] as num?)?.toInt() ?? 18,
      college: (meta['college'] as String?)?.trim() ?? '',
      nativeLanguage:
          _pickNonEmpty(meta['native_language'] as String?, null) ?? 'Other',
      goal: _pickNonEmpty(meta['goal'] as String?, null) ?? 'General speaking',
      dailyMinutes: (meta['daily_minutes'] as num?)?.toInt() ?? 15,
      level: levelValue,
      streak: 0,
      isPremium: false,
      createdAt:
          DateTime.tryParse(authUser.createdAt) ?? DateTime.now(),
      hasCompletedPlacementTest: levelValue != 'Unplaced',
      lastPlacementAt: latestPlacementAt ??
          DateTime.tryParse((meta['last_placement_at'] as String?) ?? ''),
      photoUrl: meta['photo_url'] as String?,
    );
    return AuthSession(
      user: user,
      isNewUser: !user.hasCompletedPlacementTest,
      isEmailVerified: _isUserEmailVerified(authUser),
      hasProfile: hasProfile && _isProfileComplete(user),
    );
  }

  SpeakUpUser _userFromProfileRow(
    Map<String, dynamic> row,
    User authUser, {
    String? placedLevelFromTests,
    DateTime? latestPlacementAt,
  }) {
    final meta = authUser.userMetadata ?? const <String, dynamic>{};

    final rowName = (row['name'] as String?)?.trim() ?? '';
    final metaName =
        _pickNonEmpty(meta['name'] as String?, meta['full_name'] as String?);
    final resolvedName =
        (rowName.isEmpty || rowName == 'Student') && metaName != null
            ? metaName
            : (rowName.isNotEmpty ? rowName : 'Student');

    final resolvedEmailOrPhone = _pickNonEmpty(
          row['email_or_phone'] as String?,
          _pickNonEmpty(
            meta['email_or_phone'] as String?,
            authUser.email ?? authUser.phone,
          ),
        ) ??
        '';

    final rowCollege = (row['college'] as String?)?.trim() ?? '';
    final metaCollege = (meta['college'] as String?)?.trim() ?? '';
    final resolvedCollege = rowCollege.isNotEmpty ? rowCollege : metaCollege;

    final rowAge = (row['age'] as num?)?.toInt();
    final metaAge = (meta['age'] as num?)?.toInt();
    final resolvedAge = (rowAge == null || (rowAge == 18 && metaAge != null))
        ? (metaAge ?? 18)
        : rowAge;

    final rowLang = (row['native_language'] as String?)?.trim() ?? '';
    final metaLang = (meta['native_language'] as String?)?.trim() ?? '';
    final resolvedLang =
        (rowLang.isEmpty || rowLang == 'Other') && metaLang.isNotEmpty
            ? metaLang
            : (rowLang.isNotEmpty ? rowLang : 'Other');

    final rowGoal = (row['goal'] as String?)?.trim() ?? '';
    final metaGoal = (meta['goal'] as String?)?.trim() ?? '';
    final resolvedGoal =
        (rowGoal.isEmpty || rowGoal == 'General speaking') &&
                metaGoal.isNotEmpty
            ? metaGoal
            : (rowGoal.isNotEmpty ? rowGoal : 'General speaking');

    final rowMinutes = (row['daily_minutes'] as num?)?.toInt();
    final metaMinutes = (meta['daily_minutes'] as num?)?.toInt();
    final resolvedMinutes =
        (rowMinutes == null || (rowMinutes == 15 && metaMinutes != null))
            ? (metaMinutes ?? 15)
            : rowMinutes;

    final rowLevel = (row['level'] as String?)?.trim() ?? 'Unplaced';
    final metaLevel = (meta['level'] as String?)?.trim() ?? 'Unplaced';
    final resolvedLevel = placedLevelFromTests ??
        (rowLevel != 'Unplaced' ? rowLevel : metaLevel);
    final testCompleted =
        (row['test_completed'] as bool?) ?? (resolvedLevel != 'Unplaced');
    final resolvedPlacementAt = latestPlacementAt ??
        DateTime.tryParse((row['last_placement_at'] as String?) ?? '') ??
        DateTime.tryParse((meta['last_placement_at'] as String?) ?? '');

    return SpeakUpUser(
      uid: (row['id'] as String?) ?? authUser.id,
      name: resolvedName,
      emailOrPhone: resolvedEmailOrPhone,
      age: resolvedAge,
      college: resolvedCollege,
      nativeLanguage: resolvedLang,
      goal: resolvedGoal,
      dailyMinutes: resolvedMinutes,
      level: resolvedLevel,
      streak: (row['streak'] as num?)?.toInt() ?? 0,
      isPremium: (row['is_premium'] as bool?) ?? false,
      createdAt:
          DateTime.tryParse((row['created_at'] as String?) ?? '') ??
          DateTime.tryParse(authUser.createdAt) ??
          DateTime.now(),
      hasCompletedPlacementTest: testCompleted || resolvedLevel != 'Unplaced',
      lastPlacementAt: resolvedPlacementAt,
      photoUrl: (row['photo_url'] as String?) ?? (meta['photo_url'] as String?),
      notificationHour: (row['notification_hour'] as num?)?.toInt() ?? 8,
      notificationMinute: (row['notification_minute'] as num?)?.toInt() ?? 0,
    );
  }

  String _normalizePhone(String input) {
    final cleaned = input.trim().replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (cleaned.startsWith('+')) return cleaned;
    return '+$cleaned';
  }

  String? _pickNonEmpty(String? primary, String? secondary) {
    if (primary != null && primary.trim().isNotEmpty) return primary.trim();
    if (secondary != null && secondary.trim().isNotEmpty) {
      return secondary.trim();
    }
    return null;
  }

  bool _isNetworkError(Object error) {
    final lower = error.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('timed out') ||
        lower.contains('timeoutexception') ||
        lower.contains('xmlhttprequest') ||
        lower.contains('network is unreachable');
  }

  AuthFailure _mapSupabaseAuthException(AuthException error) {
    final lower = error.message.toLowerCase();
    final code = error.code?.toLowerCase() ?? '';
    if (lower.contains('invalid login credentials') ||
        code == 'invalid_credentials') {
      return const AuthFailure(
        'Incorrect email or password. Please check and try again.',
        code: 'invalid-credential',
      );
    }
    if (lower.contains('user not found') ||
        code == 'user_not_found' ||
        lower.contains('signups not allowed for otp')) {
      return const AuthFailure(
        'No account found with this email. Please register first.',
        code: 'user-not-found',
      );
    }
    if (lower.contains('token has expired') ||
        lower.contains('otp_expired') ||
        code == 'otp_expired') {
      return const AuthFailure(
        'This verification code has expired. Tap Resend to get a new one.',
        code: 'otp-expired',
      );
    }
    if (lower.contains('email not confirmed') ||
        code == 'email_not_confirmed') {
      return const AuthFailure(
        'Please confirm your email address before logging in.',
        code: 'email-confirmation-required',
      );
    }
    if (lower.contains('already registered') ||
        lower.contains('user already exists') ||
        code == 'user_already_exists' ||
        code == 'email_exists') {
      return const AuthFailure(
        'An account already exists with this email. Try logging in.',
        code: 'email-already-in-use',
      );
    }
    if (lower.contains('phone') && lower.contains('disabled')) {
      return const AuthFailure(
        'Phone OTP sign-up is not enabled on the server yet. Please use an email address.',
        code: 'phone-provider-disabled',
      );
    }
    if (lower.contains('password should be at least')) {
      return const AuthFailure(
        'Choose a stronger password (at least 8 characters).',
        code: 'weak-password',
      );
    }
    if (lower.contains('email rate limit') ||
        code == 'over_email_send_rate_limit') {
      return const AuthFailure(
        'Supabase free email limit (~2 emails/hour) reached. Wait a bit, or turn off "Confirm email" / set Custom SMTP in Supabase Dashboard -> Authentication -> Providers -> Email.',
        code: 'over-email-send-rate-limit',
      );
    }
    if (lower.contains('rate limit') ||
        lower.contains('too many requests') ||
        error.statusCode == '429') {
      return const AuthFailure(
        'Too many attempts. Please wait a moment before trying again.',
        code: 'too-many-requests',
      );
    }
    if (_isNetworkError(error)) {
      return const AuthFailure(
        'No internet connection. Please check your network and try again.',
        code: 'network-request-failed',
      );
    }
    return AuthFailure(error.message, code: error.code ?? error.statusCode);
  }
}
