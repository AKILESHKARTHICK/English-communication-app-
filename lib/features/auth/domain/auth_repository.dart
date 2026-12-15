import 'auth_user.dart';

/// User-friendly authentication exception surfaced by [AuthRepository].
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Repository contract isolating authentication & user-profile persistence
/// from UI and state management.
abstract class AuthRepository {
  /// Emits the current [AuthSession] whenever auth state changes, or `null`
  /// when logged out.
  Stream<AuthSession?> authStateChanges();

  /// Synchronous snapshot of the latest known session.
  AuthSession? get currentSession;

  /// Authenticates an existing student with email/phone and password.
  Future<AuthSession> signInWithEmailAndPassword({
    required String identifier,
    required String password,
  });

  /// Creates a new student account and saves the user profile in Firestore.
  Future<AuthSession> registerWithEmailAndPassword(RegisterRequest request);

  /// Authenticates via Google Sign-In and creates a Firestore profile if new.
  Future<AuthSession> signInWithGoogle();

  /// Sends a password reset email to [email].
  Future<void> sendPasswordResetEmail(String email);

  /// Resends the signup email verification link to [email].
  Future<void> resendVerificationEmail(String email);

  /// Verifies signup or email OTP [code] sent to [email] and starts a session.
  Future<AuthSession> verifyEmailOtp({
    required String email,
    required String code,
  });

  /// Sends a 1-time login code / magic link to [email] for passwordless login.
  Future<void> sendLoginOtp(String email);

  /// Verifies the 6-digit login OTP [code] sent to [email] and signs the user in.
  Future<AuthSession> verifyLoginOtp({
    required String email,
    required String code,
  });

  /// Re-checks verification status for an authenticated or pending user.
  Future<AuthSession?> refreshVerificationStatus({
    String? email,
    String? password,
  });

  /// Completes initial profile setup (with readback verification) and refreshes session.
  Future<AuthSession> completeProfile(SpeakUpUser profile);

  /// Marks the student's initial MCQ placement test as completed with [level].
  Future<void> completePlacementTest({
    required String uid,
    required String level,
  });

  /// Persists updated student profile/settings fields and refreshes session.
  Future<void> updateUserProfile(SpeakUpUser updatedUser);

  /// Updates the signed-in user's password.
  Future<void> changePassword(String newPassword);

  /// Permanently deletes the user's Auth account and Firestore/Storage data.
  Future<void> deleteAccount();

  /// Signs out the current user.
  Future<void> signOut();
}
