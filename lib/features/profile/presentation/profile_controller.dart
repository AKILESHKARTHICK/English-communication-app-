import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/network/connectivity_service.dart';
import '../../../core/notifications/notification_models.dart';
import '../../../core/notifications/notification_permission_dialog.dart';
import '../../../core/supabase/supabase_bootstrap.dart';
import '../../auth/domain/auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../home/domain/home_dashboard_models.dart';
import '../../home/presentation/home_controller.dart';
import '../data/billing_service_impl.dart';
import '../data/profile_photo_service.dart';
import '../domain/billing_models.dart';

/// Active [BillingService] provider (RevenueCat when configured on mobile, else Razorpay).
final billingServiceProvider = Provider<BillingService>((ref) {
  if (!kIsWeb && RevenueCatConfig.isConfigured) {
    return RevenueCatBillingService();
  }
  return RazorpayBillingService();
});

/// Active [ProfilePhotoService] provider (Supabase or Firebase Storage when initialized).
final profilePhotoServiceProvider = Provider<ProfilePhotoService>((ref) {
  if (SupabaseBootstrap.isInitialized) {
    return SupabaseStoragePhotoService();
  }
  if (FirebaseBootstrap.isInitialized) {
    return FirebaseStoragePhotoService();
  }
  throw StateError('No storage backend is configured.');
});

/// Immutable UI state for Profile interactions, settings updates, and billing.
class ProfileUiState {
  const ProfileUiState({
    this.plans = const <PremiumPlan>[],
    this.selectedPlanId = '',
    this.isLoadingPlans = false,
    this.plansError,
    this.isBusy = false,
    this.isUploadingPhoto = false,
    this.statusMessage,
    this.errorMessage,
  });

  final List<PremiumPlan> plans;
  final String selectedPlanId;
  final bool isLoadingPlans;
  final String? plansError;
  final bool isBusy;
  final bool isUploadingPhoto;
  final String? statusMessage;
  final String? errorMessage;

  PremiumPlan? get selectedPlan {
    if (plans.isEmpty) return null;
    for (final p in plans) {
      if (p.id == selectedPlanId) return p;
    }
    return plans.last;
  }

  ProfileUiState copyWith({
    List<PremiumPlan>? plans,
    String? selectedPlanId,
    bool? isLoadingPlans,
    String? plansError,
    bool clearPlansError = false,
    bool? isBusy,
    bool? isUploadingPhoto,
    String? statusMessage,
    String? errorMessage,
    bool clearMessages = false,
  }) {
    return ProfileUiState(
      plans: plans ?? this.plans,
      selectedPlanId: selectedPlanId ?? this.selectedPlanId,
      isLoadingPlans: isLoadingPlans ?? this.isLoadingPlans,
      plansError: clearPlansError ? null : (plansError ?? this.plansError),
      isBusy: isBusy ?? this.isBusy,
      isUploadingPhoto: isUploadingPhoto ?? this.isUploadingPhoto,
      statusMessage: clearMessages ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Coordinates profile updates, photo uploads, billing, and account removal.
class ProfileController extends StateNotifier<ProfileUiState> {
  ProfileController({
    required AuthController authController,
    required BillingService billingService,
    required ProfilePhotoService photoService,
    NotificationService? notificationService,
    HomeDashboardData? Function()? readHomeDashboard,
    NetworkStatusService? networkStatusService,
  }) : _authController = authController,
       _billingService = billingService,
       _photoService = photoService,
       _notificationService = notificationService,
       _readHomeDashboard = readHomeDashboard,
       _networkStatusService = networkStatusService,
       super(const ProfileUiState());

  final AuthController _authController;
  final BillingService _billingService;
  final ProfilePhotoService _photoService;
  final NotificationService? _notificationService;
  final HomeDashboardData? Function()? _readHomeDashboard;
  final NetworkStatusService? _networkStatusService;
  String? _initializedUid;

  void clearMessages() {
    state = state.copyWith(clearMessages: true);
  }

  void selectPlan(String planId) {
    state = state.copyWith(selectedPlanId: planId, clearMessages: true);
  }

  /// Initializes billing for [user] and loads real subscription plans & status.
  Future<void> initializeForUser(SpeakUpUser user) async {
    if (_initializedUid == user.uid) return;
    _initializedUid = user.uid;
    await loadPlansAndEntitlement(user);
  }

  Future<void> loadPlansAndEntitlement(SpeakUpUser user) async {
    state = state.copyWith(isLoadingPlans: true, clearPlansError: true);
    try {
      await _billingService.initialize(userId: user.uid);
      final plans = await _billingService.fetchPlans();
      if (!mounted) return;
      final defaultSelected = plans.any((p) => p.id == state.selectedPlanId)
          ? state.selectedPlanId
          : (plans.isNotEmpty ? plans.last.id : '');
      state = state.copyWith(
        plans: plans,
        selectedPlanId: defaultSelected,
        isLoadingPlans: false,
      );

      final active = await _billingService.hasActivePremium();
      if (mounted && active != user.isPremium) {
        await _authController.updateUserProfile(
          user.copyWith(isPremium: active),
        );
      }
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: _networkStatusService,
        context: 'ProfileController.loadPlansAndEntitlement',
        stackTrace: st,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoadingPlans: false,
        plansError: classified.userMessage,
      );
    }
  }

  Future<void> uploadProfilePhoto(SpeakUpUser user) async {
    state = state.copyWith(isUploadingPhoto: true, clearMessages: true);
    try {
      final url = await _photoService.pickAndUploadProfilePhoto(uid: user.uid);
      if (!mounted) return;
      if (url == null || url.isEmpty) {
        state = state.copyWith(isUploadingPhoto: false);
        return;
      }
      await _authController.updateUserProfile(user.copyWith(photoUrl: url));
      if (!mounted) return;
      state = state.copyWith(
        isUploadingPhoto: false,
        statusMessage: 'Profile photo updated.',
      );
    } on AuthFailure catch (e) {
      if (!mounted) return;
      state = state.copyWith(isUploadingPhoto: false, errorMessage: e.message);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isUploadingPhoto: false,
        errorMessage: 'Could not upload profile photo. Please try again.',
      );
    }
  }

  Future<bool> updateDetails(
    SpeakUpUser user, {
    required String name,
    required int age,
    required String college,
    required String goal,
  }) async {
    return _runProfileUpdate(
      user.copyWith(
        name: name.trim(),
        age: age,
        college: college.trim(),
        goal: goal,
      ),
      successMessage: 'Profile details updated.',
    );
  }

  Future<bool> updateNotificationTime(
    SpeakUpUser user, {
    required int hour,
    required int minute,
  }) async {
    final updated = user.copyWith(
      notificationHour: hour,
      notificationMinute: minute,
    );
    final saved = await _runProfileUpdate(
      updated,
      successMessage: 'Reminder time updated.',
    );
    if (saved) {
      final dashboard = _readHomeDashboard?.call();
      final pendingLesson = dashboard?.lessons
          .where((u) => u.isUnlocked && u.progress < 100)
          .firstOrNull;
      final pendingTasks =
          dashboard?.plan.tasks.where((t) => !t.isCompleted).length ?? 0;

      await _notificationService?.syncReminders(
        ReminderSyncRequest(
          uid: updated.uid,
          hour: hour,
          minute: minute,
          streak: dashboard?.streak ?? updated.streak,
          isPlanCompleteToday: dashboard?.plan.isFullyCompleted ?? false,
          pendingLessonTitle: pendingLesson?.title,
          pendingTaskCount: pendingTasks,
        ),
      );
    }
    return saved;
  }

  Future<bool> updateLanguage(SpeakUpUser user, String nativeLanguage) async {
    return _runProfileUpdate(
      user.copyWith(nativeLanguage: nativeLanguage),
      successMessage: 'Native language updated.',
    );
  }

  Future<bool> updateDailyGoal(SpeakUpUser user, int dailyMinutes) async {
    return _runProfileUpdate(
      user.copyWith(dailyMinutes: dailyMinutes),
      successMessage: 'Daily goal set to $dailyMinutes min.',
    );
  }

  Future<bool> changePassword(String newPassword) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      await _authController.changePassword(newPassword);
      if (!mounted) return true;
      state = state.copyWith(
        isBusy: false,
        statusMessage: 'Password updated successfully.',
      );
      return true;
    } on AuthFailure catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isBusy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not update password right now.',
      );
      return false;
    }
  }

  Future<void> purchaseSelectedPlan(SpeakUpUser user) async {
    final plan = state.selectedPlan;
    if (plan == null) {
      state = state.copyWith(
        errorMessage: 'No subscription plan selected.',
      );
      return;
    }
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      await _billingService.initialize(userId: user.uid);
      final result = await _billingService.purchasePlan(plan);
      if (result.isPremium && !user.isPremium) {
        await _authController.updateUserProfile(
          user.copyWith(isPremium: true),
        );
      }
      if (!mounted) return;
      state = state.copyWith(
        isBusy: false,
        statusMessage: result.isPremium ? result.message : null,
        errorMessage: result.isPremium ? null : result.message,
      );
    } on AuthFailure catch (e) {
      if (!mounted) return;
      state = state.copyWith(isBusy: false, errorMessage: e.message);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not process subscription. Please try again.',
      );
    }
  }

  Future<void> restorePurchases(SpeakUpUser user) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      await _billingService.initialize(userId: user.uid);
      final result = await _billingService.restorePurchases();
      if (result.isPremium && !user.isPremium) {
        await _authController.updateUserProfile(
          user.copyWith(isPremium: true),
        );
      }
      if (!mounted) return;
      state = state.copyWith(
        isBusy: false,
        statusMessage: result.message,
      );
    } on AuthFailure catch (e) {
      if (!mounted) return;
      state = state.copyWith(isBusy: false, errorMessage: e.message);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Failed to restore purchases. Please try again.',
      );
    }
  }

  Future<bool> deleteAccount() async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      await _authController.deleteAccount();
      if (!mounted) return true;
      state = state.copyWith(isBusy: false);
      return true;
    } on AuthFailure catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isBusy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not delete account right now. Please try again.',
      );
      return false;
    }
  }

  Future<bool> _runProfileUpdate(
    SpeakUpUser updated, {
    required String successMessage,
  }) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      await _authController.updateUserProfile(updated);
      if (!mounted) return true;
      state = state.copyWith(isBusy: false, statusMessage: successMessage);
      return true;
    } on AuthFailure catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isBusy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not save profile changes. Please try again.',
      );
      return false;
    }
  }
}

final profileControllerProvider =
    StateNotifierProvider<ProfileController, ProfileUiState>((ref) {
  return ProfileController(
    authController: ref.watch(authControllerProvider.notifier),
    billingService: ref.watch(billingServiceProvider),
    photoService: ref.watch(profilePhotoServiceProvider),
    notificationService: ref.watch(notificationServiceProvider),
    readHomeDashboard: () => ref.read(homeDashboardProvider).valueOrNull,
    networkStatusService: ref.watch(networkStatusServiceProvider),
  );
});
