import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/notifications/notification_models.dart';
import '../../../core/notifications/notification_permission_dialog.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../data/firebase_auth_repository.dart';
import '../data/supabase_auth_repository.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_user.dart';

/// Active [AuthRepository] implementation backed by Supabase or Firebase.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (SupabaseBootstrap.isInitialized) {
    return SupabaseAuthRepository();
  }
  if (FirebaseBootstrap.isInitialized) {
    return FirebaseAuthRepository();
  }
  throw StateError(
    'No authentication backend is configured. Run with Supabase (.env.client) or Firebase config.',
  );
});

/// Reactive stream of the authenticated [AuthSession] (`null` when signed out).
final authStateProvider = StreamProvider<AuthSession?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// UI state for Login, Register, Email Verification, Complete Profile, and Forgot Password.
class AuthUiState {
  const AuthUiState({
    this.isLoading = false,
    this.errorMessage,
    this.infoMessage,
    this.pendingVerificationEmail,
    this.pendingVerificationPassword,
  });

  final bool isLoading;
  final String? errorMessage;
  final String? infoMessage;
  final String? pendingVerificationEmail;
  final String? pendingVerificationPassword;

  bool get hasPendingEmailVerification =>
      pendingVerificationEmail != null &&
      pendingVerificationEmail!.trim().isNotEmpty;

  AuthUiState copyWith({
    bool? isLoading,
    String? errorMessage,
    String? infoMessage,
    String? pendingVerificationEmail,
    String? pendingVerificationPassword,
    bool clearError = false,
    bool clearInfo = false,
    bool clearPendingVerification = false,
  }) {
    return AuthUiState(
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      pendingVerificationEmail: clearPendingVerification
          ? null
          : (pendingVerificationEmail ?? this.pendingVerificationEmail),
      pendingVerificationPassword: clearPendingVerification
          ? null
          : (pendingVerificationPassword ?? this.pendingVerificationPassword),
    );
  }
}

/// Controller coordinating auth actions and exposing loading/error feedback.
class AuthController extends StateNotifier<AuthUiState> {
  AuthController(
    this._repository, {
    NotificationService? notificationService,
  }) : _notificationService = notificationService,
       super(const AuthUiState());

  final AuthRepository _repository;
  final NotificationService? _notificationService;

  void clearMessages() {
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  void clearPendingVerification() {
    state = state.copyWith(
      clearError: true,
      clearInfo: true,
      clearPendingVerification: true,
    );
  }

  Future<AuthSession?> login({
    required String identifier,
    required String password,
  }) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearInfo: true,
      clearPendingVerification: true,
    );
    try {
      final session = await _repository.signInWithEmailAndPassword(
        identifier: identifier,
        password: password,
      );
      state = state.copyWith(
        isLoading: false,
        clearPendingVerification: true,
      );
      return session;
    } on AuthFailure catch (e) {
      if (e.code == 'email-confirmation-required') {
        state = state.copyWith(
          isLoading: false,
          infoMessage: e.message,
          pendingVerificationEmail: identifier.trim(),
          pendingVerificationPassword: password,
        );
        return null;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Something went wrong while logging in. Please try again.',
      );
      return null;
    }
  }

  Future<AuthSession?> register(RegisterRequest request) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearInfo: true,
      clearPendingVerification: true,
    );
    try {
      final session = await _repository.registerWithEmailAndPassword(request);
      state = state.copyWith(
        isLoading: false,
        clearPendingVerification: session.isEmailVerified,
        pendingVerificationEmail:
            session.isEmailVerified ? null : request.identifier.trim(),
        pendingVerificationPassword:
            session.isEmailVerified ? null : request.password,
      );
      return session;
    } on AuthFailure catch (e) {
      if (e.code == 'email-confirmation-required') {
        state = state.copyWith(
          isLoading: false,
          infoMessage: e.message,
          pendingVerificationEmail: request.identifier.trim(),
          pendingVerificationPassword: request.password,
        );
        return null;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage:
            'Could not complete registration right now. Please try again.',
      );
      return null;
    }
  }

  Future<bool> resendVerificationEmail({String? email}) async {
    final targetEmail = (email ?? state.pendingVerificationEmail ?? '').trim();
    if (targetEmail.isEmpty) {
      state = state.copyWith(
        errorMessage: 'No email address found for verification resend.',
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      await _repository.resendVerificationEmail(targetEmail);
      state = state.copyWith(
        isLoading: false,
        infoMessage: 'Verification email resent to $targetEmail.',
      );
      return true;
    } on AuthFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not resend verification email right now.',
      );
      return false;
    }
  }

  Future<AuthSession?> checkEmailVerified({String? email}) async {
    final targetEmail = (email ?? state.pendingVerificationEmail ?? '').trim();
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final session = await _repository.refreshVerificationStatus(
        email: targetEmail.isEmpty ? null : targetEmail,
        password: state.pendingVerificationPassword,
      );
      if (session == null) {
        state = state.copyWith(
          isLoading: false,
          infoMessage:
              'Please click the confirmation link in your email, then log in.',
          clearPendingVerification: true,
        );
        return null;
      }
      if (!session.isEmailVerified) {
        state = state.copyWith(
          isLoading: false,
          infoMessage:
              'Your email is still awaiting verification. Please open the link in your inbox.',
        );
        return session;
      }
      state = state.copyWith(
        isLoading: false,
        clearPendingVerification: true,
      );
      return session;
    } on AuthFailure catch (e) {
      if (e.code == 'email-confirmation-required') {
        state = state.copyWith(
          isLoading: false,
          infoMessage:
              'Your email has not been verified yet. Check your inbox or spam folder and try again.',
        );
        return null;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not verify status right now. Please try again.',
      );
      return null;
    }
  }

  Future<AuthSession?> completeProfile(SpeakUpUser profile) async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final session = await _repository.completeProfile(profile);
      state = state.copyWith(isLoading: false);
      return session;
    } on AuthFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not save and verify your profile. Please try again.',
      );
      return null;
    }
  }

  Future<AuthSession?> signInWithGoogle() async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final session = await _repository.signInWithGoogle();
      state = state.copyWith(isLoading: false);
      return session;
    } on AuthFailure catch (e) {
      if (e.code == 'canceled') {
        state = state.copyWith(isLoading: false, clearError: true);
        return null;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Google sign-in failed. Please try again.',
      );
      return null;
    }
  }

  Future<bool> sendPasswordReset(String email) async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      await _repository.sendPasswordResetEmail(email);
      state = state.copyWith(
        isLoading: false,
        infoMessage: 'Password reset link sent to ${email.trim()}.',
      );
      return true;
    } on AuthFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to send reset email right now. Please try again.',
      );
      return false;
    }
  }

  Future<void> completePlacementTest({
    required String uid,
    required String level,
  }) async {
    await _repository.completePlacementTest(uid: uid, level: level);
  }

  Future<void> updateUserProfile(SpeakUpUser updatedUser) async {
    await _repository.updateUserProfile(updatedUser);
  }

  Future<void> changePassword(String newPassword) async {
    await _repository.changePassword(newPassword);
  }

  Future<void> deleteAccount() async {
    await _repository.deleteAccount();
    await _notificationService?.cancelAllReminders();
  }

  Future<void> signOut() async {
    state = state.copyWith(
      clearError: true,
      clearInfo: true,
      clearPendingVerification: true,
    );
    await _repository.signOut();
    await _notificationService?.cancelAllReminders();
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthUiState>((ref) {
  return AuthController(
    ref.watch(authRepositoryProvider),
    notificationService: ref.watch(notificationServiceProvider),
  );
});
