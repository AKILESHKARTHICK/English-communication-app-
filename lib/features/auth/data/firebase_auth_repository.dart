import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../domain/auth_repository.dart';
import '../domain/auth_user.dart';
import '../domain/auth_validators.dart';

/// Production Firebase Auth + Cloud Firestore implementation of [AuthRepository].
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    FirebaseAuth? firebaseAuth,
    FirebaseFirestore? firestore,
  })  : _firebaseAuth = firebaseAuth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _firebaseAuth;
  final FirebaseFirestore _firestore;
  final StreamController<AuthSession?> _sessionUpdates =
      StreamController<AuthSession?>.broadcast();
  bool _googleInitialized = false;
  AuthSession? _latestSession;

  CollectionReference<Map<String, dynamic>> get _usersCollection =>
      _firestore.collection('users');

  @override
  AuthSession? get currentSession => _latestSession;

  @override
  Stream<AuthSession?> authStateChanges() {
    late StreamController<AuthSession?> controller;
    StreamSubscription<User?>? authSub;
    StreamSubscription<AuthSession?>? updateSub;

    controller = StreamController<AuthSession?>(
      onListen: () {
        authSub = _firebaseAuth.authStateChanges().listen((firebaseUser) async {
          if (firebaseUser == null) {
            _latestSession = null;
            if (!controller.isClosed) controller.add(null);
            return;
          }

          try {
            final session = await _loadOrSeedUserSession(
              firebaseUser,
              treatMissingDocAsNew: true,
            );
            _latestSession = session;
            if (!controller.isClosed) controller.add(session);
          } catch (_) {
            final fallback = AuthSession(
              user: SpeakUpUser(
                uid: firebaseUser.uid,
                name: firebaseUser.displayName ?? 'Student',
                age: 18,
                college: '',
                nativeLanguage: 'Other',
                goal: 'General speaking',
                dailyMinutes: 15,
                level: 'Unplaced',
                streak: 0,
                isPremium: false,
                createdAt: DateTime.now(),
              ),
              isNewUser: true,
            );
            _latestSession = fallback;
            if (!controller.isClosed) controller.add(fallback);
          }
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

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    await GoogleSignIn.instance.initialize();
    _googleInitialized = true;
  }

  @override
  Future<AuthSession> signInWithEmailAndPassword({
    required String identifier,
    required String password,
  }) async {
    final trimmed = identifier.trim();
    if (!AuthValidators.isValidEmail(trimmed)) {
      throw const AuthFailure(
        'Please enter your email address for password sign-in, or use Google Sign-In.',
        code: 'email-required',
      );
    }

    try {
      final credential = await _firebaseAuth.signInWithEmailAndPassword(
        email: trimmed,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure('Sign-in failed. Please try again.');
      }

      final session = await _loadOrSeedUserSession(
        user,
        treatMissingDocAsNew: true,
      );
      _latestSession = session;
      _sessionUpdates.add(session);
      return session;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    } on FirebaseException catch (e) {
      throw AuthFailure(
        e.message ?? 'Could not load your profile. Please try again.',
        code: e.code,
      );
    }
  }

  @override
  Future<AuthSession> registerWithEmailAndPassword(
    RegisterRequest request,
  ) async {
    final trimmedIdentifier = request.identifier.trim();
    if (!AuthValidators.isValidEmail(trimmedIdentifier)) {
      throw const AuthFailure(
        'Please register with an email address (phone OTP registration is coming soon).',
        code: 'email-required',
      );
    }

    try {
      final credential = await _firebaseAuth.createUserWithEmailAndPassword(
        email: trimmedIdentifier,
        password: request.password,
      );
      final firebaseUser = credential.user;
      if (firebaseUser == null) {
        throw const AuthFailure('Could not create account. Please try again.');
      }

      await firebaseUser.updateDisplayName(request.fullName.trim());

      final newUser = SpeakUpUser(
        uid: firebaseUser.uid,
        name: request.fullName.trim(),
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

      await _usersCollection.doc(firebaseUser.uid).set(
            newUser.toFirestore(serverTimestamp: FieldValue.serverTimestamp()),
          );

      final session = AuthSession(user: newUser, isNewUser: true);
      _latestSession = session;
      return session;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    } on FirebaseException catch (e) {
      throw AuthFailure(
        e.message ?? 'Account created, but saving profile failed. Try again.',
        code: e.code,
      );
    }
  }

  @override
  Future<AuthSession> signInWithGoogle() async {
    try {
      await _ensureGoogleInitialized();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const AuthFailure(
          'Google Sign-In is not supported on this device.',
          code: 'unsupported',
        );
      }

      final googleAccount = await GoogleSignIn.instance.authenticate();
      final idToken = googleAccount.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailure(
          'Could not retrieve Google authentication token. Check your Firebase SHA-1 and OAuth configuration.',
          code: 'missing-id-token',
        );
      }

      final authorization = await googleAccount.authorizationClient
          .authorizationForScopes(<String>['email', 'profile']);

      final credential = GoogleAuthProvider.credential(
        idToken: idToken,
        accessToken: authorization?.accessToken,
      );

      final userCredential =
          await _firebaseAuth.signInWithCredential(credential);
      final firebaseUser = userCredential.user;
      if (firebaseUser == null) {
        throw const AuthFailure('Google sign-in failed. Please try again.');
      }

      final session = await _loadOrSeedUserSession(
        firebaseUser,
        treatMissingDocAsNew: true,
      );
      _latestSession = session;
      return session;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthFailure('Google sign-in was cancelled.', code: 'canceled');
      }
      throw AuthFailure(
        'Google sign-in failed (${e.code.name}). Please try again.',
        code: e.code.name,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _firebaseAuth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  @override
  Future<AuthSession> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    throw const AuthFailure(
      'Use the confirmation link sent to your email to verify your account.',
      code: 'unsupported',
    );
  }

  @override
  Future<void> sendLoginOtp(String email) async {
    throw const AuthFailure(
      'Email OTP login is available when Supabase auth is active.',
      code: 'unsupported',
    );
  }

  @override
  Future<AuthSession> verifyLoginOtp({
    required String email,
    required String code,
  }) async {
    throw const AuthFailure(
      'Email OTP login is available when Supabase auth is active.',
      code: 'unsupported',
    );
  }

  @override
  Future<void> resendVerificationEmail(String email) async {
    final user = _firebaseAuth.currentUser;
    if (user == null) {
      throw const AuthFailure('Please sign in again to resend verification.');
    }
    try {
      await user.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  @override
  Future<AuthSession?> refreshVerificationStatus({
    String? email,
    String? password,
  }) async {
    final user = _firebaseAuth.currentUser;
    if (user == null) return null;
    await user.reload();
    final reloaded = _firebaseAuth.currentUser;
    if (reloaded == null) return null;
    final session = await _loadOrSeedUserSession(
      reloaded,
      treatMissingDocAsNew: true,
    );
    _latestSession = session.copyWith(isEmailVerified: reloaded.emailVerified);
    _sessionUpdates.add(_latestSession);
    return _latestSession;
  }

  @override
  Future<AuthSession> completeProfile(SpeakUpUser profile) async {
    await updateUserProfile(profile);
    final user = _firebaseAuth.currentUser;
    final session = AuthSession(
      user: profile,
      isNewUser: !profile.hasCompletedPlacementTest,
      isEmailVerified: user?.emailVerified ?? true,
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
    try {
      await _usersCollection.doc(uid).set(
        <String, dynamic>{
          'level': level,
          'testCompleted': true,
          'lastPlacementAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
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
          hasProfile: current.hasProfile,
        );
        _sessionUpdates.add(_latestSession);
      } else {
        final user = _firebaseAuth.currentUser;
        if (user != null && user.uid == uid) {
          final reloaded = await _loadOrSeedUserSession(
            user,
            treatMissingDocAsNew: false,
          );
          _latestSession = reloaded.copyWith(
            user: reloaded.user.copyWith(
              level: level,
              hasCompletedPlacementTest: true,
              lastPlacementAt: reloaded.user.lastPlacementAt ?? DateTime.now(),
            ),
            isNewUser: false,
          );
          _sessionUpdates.add(_latestSession);
        }
      }
    } on FirebaseException catch (e) {
      throw AuthFailure(
        e.message ?? 'Could not save placement level.',
        code: e.code,
      );
    }
  }

  @override
  Future<void> updateUserProfile(SpeakUpUser updatedUser) async {
    try {
      await _usersCollection.doc(updatedUser.uid).set(
        <String, dynamic>{
          'name': updatedUser.name,
          'age': updatedUser.age,
          'college': updatedUser.college,
          'nativeLanguage': updatedUser.nativeLanguage,
          'goal': updatedUser.goal,
          'dailyMinutes': updatedUser.dailyMinutes,
          'level': updatedUser.level,
          'streak': updatedUser.streak,
          'isPremium': updatedUser.isPremium,
          'notificationHour': updatedUser.notificationHour,
          'notificationMinute': updatedUser.notificationMinute,
          if (updatedUser.photoUrl != null) 'photoUrl': updatedUser.photoUrl,
        },
        SetOptions(merge: true),
      );
      await _firebaseAuth.currentUser?.updateDisplayName(updatedUser.name);

      final current = _latestSession;
      if (current != null && current.user.uid == updatedUser.uid) {
        _latestSession = current.copyWith(user: updatedUser);
        _sessionUpdates.add(_latestSession);
      }
    } on FirebaseException catch (e) {
      throw AuthFailure(
        e.message ?? 'Could not save your profile updates.',
        code: e.code,
      );
    }
  }

  @override
  Future<void> changePassword(String newPassword) async {
    final user = _firebaseAuth.currentUser;
    if (user == null) {
      throw const AuthFailure('Please sign in again to change your password.');
    }
    try {
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        throw const AuthFailure(
          'For security, please log out and log back in before changing your password.',
          code: 'requires-recent-login',
        );
      }
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  @override
  Future<void> deleteAccount() async {
    final user = _firebaseAuth.currentUser;
    if (user == null) return;
    final uid = user.uid;

    try {
      // Remove profile photo from Storage if present.
      try {
        await FirebaseStorage.instance
            .ref('users/$uid/profile_photo.jpg')
            .delete();
      } catch (_) {
        // Ignore if no photo exists.
      }

      // Remove user-owned Firestore documents and subcollections.
      final aiUsageDocs =
          await _usersCollection.doc(uid).collection('aiUsage').get();
      for (final doc in aiUsageDocs.docs) {
        await doc.reference.delete();
      }
      for (final collectionName in <String>[
        'tests',
        'speechAttempts',
        'dailyPlans',
        'pronounceRounds',
      ]) {
        final querySnap = await _firestore
            .collection(collectionName)
            .where('uid', isEqualTo: uid)
            .get();
        for (final doc in querySnap.docs) {
          await doc.reference.delete();
        }
      }
      await _firestore.collection('progress').doc(uid).delete();
      await _firestore.collection('leaderboard').doc(uid).delete();
      await _usersCollection.doc(uid).delete();

      await user.delete();
      _latestSession = null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        throw const AuthFailure(
          'For security, please sign out and sign back in before deleting your account.',
          code: 'requires-recent-login',
        );
      }
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  @override
  Future<void> signOut() async {
    _latestSession = null;
    try {
      if (_googleInitialized) {
        await GoogleSignIn.instance.signOut();
      }
    } catch (_) {
      // Ignore Google sign-out errors when signing out locally.
    }
    await _firebaseAuth.signOut();
  }

  Future<AuthSession> _loadOrSeedUserSession(
    User firebaseUser, {
    required bool treatMissingDocAsNew,
  }) async {
    final docRef = _usersCollection.doc(firebaseUser.uid);
    final doc = await docRef.get();
    final isVerified =
        (firebaseUser.email == null || firebaseUser.email!.trim().isEmpty)
            ? true
            : firebaseUser.emailVerified;

    if (doc.exists && doc.data() != null) {
      final data = doc.data()!;
      // Routing is governed strictly by Firestore users/{uid}.testCompleted.
      final isCompleted = data['testCompleted'] == true;
      final profile = SpeakUpUser.fromMap(data).copyWith(
        hasCompletedPlacementTest: isCompleted,
      );
      return AuthSession(
        user: profile,
        isNewUser: !isCompleted,
        isEmailVerified: isVerified,
        hasProfile: _isProfileComplete(profile),
      );
    }

    final seededUser = SpeakUpUser(
      uid: firebaseUser.uid,
      name: firebaseUser.displayName?.trim().isNotEmpty == true
          ? firebaseUser.displayName!.trim()
          : 'Student',
      emailOrPhone: firebaseUser.email ?? firebaseUser.phoneNumber ?? '',
      age: 18,
      college: '',
      nativeLanguage: 'Other',
      goal: 'General speaking',
      dailyMinutes: 15,
      level: 'Unplaced',
      streak: 0,
      isPremium: false,
      createdAt: DateTime.now(),
      hasCompletedPlacementTest: false,
    );

    await docRef.set(
      seededUser.toFirestore(serverTimestamp: FieldValue.serverTimestamp()),
    );

    return AuthSession(
      user: seededUser,
      isNewUser: true,
      isEmailVerified: isVerified,
      hasProfile: _isProfileComplete(seededUser),
    );
  }

  bool _isProfileComplete(SpeakUpUser user) {
    return user.name.trim().length >= 2 &&
        user.name.trim() != 'Student' &&
        user.college.trim().length >= 2;
  }

  String _mapFirebaseAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact support.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password. Please check and try again.';
      case 'email-already-in-use':
        return 'An account already exists with this email. Try logging in.';
      case 'weak-password':
        return 'Choose a stronger password (at least 8 characters).';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment before trying again.';
      case 'network-request-failed':
        return 'Network error. Check your internet connection and try again.';
      case 'account-exists-with-different-credential':
        return 'This email is already linked to another sign-in method.';
      default:
        return error.message ?? 'Authentication failed. Please try again.';
    }
  }
}
