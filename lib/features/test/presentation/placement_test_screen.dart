import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/mcq_repository_impl.dart';
import '../domain/mcq_repository.dart';
import 'mcq_test_screen.dart';

/// Full-screen MCQ placement test wrapper for verified students with complete profiles.
class PlacementTestScreen extends ConsumerWidget {
  const PlacementTestScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authStateProvider).valueOrNull;
    if (session == null || !session.isEmailVerified || !session.hasProfile) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.accentTeal),
        ),
      );
    }

    final questionsAsync = ref.watch(placementQuestionsProvider);
    final draftAsync = ref.watch(placementDraftProvider);

    return questionsAsync.when(
      data: (questions) {
        if (questions.isEmpty) {
          return Scaffold(
            backgroundColor: AppColors.background,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.quiz_outlined,
                      size: 48,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No placement questions are available yet. Import your question bank via /tools and tap Retry.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () =>
                          ref.invalidate(placementQuestionsProvider),
                      child: const Text('Retry'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () =>
                          ref.read(authControllerProvider.notifier).signOut(),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (draftAsync.isLoading) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: Center(
              child: CircularProgressIndicator(color: AppColors.accentTeal),
            ),
          );
        }

        final draft = draftAsync.valueOrNull;
        final uid = session.user.uid;
        return McqTestScreen(
          questions: questions,
          title: 'Placement Test',
          isPlacementTest: true,
          initialIndex: draft?.currentIndex ?? 0,
          initialSelectedAnswers: draft?.selectedAnswers ?? const {},
          initialTimedOutIndices: draft?.timedOutIndices ?? const {},
          onSaveProgress: (index, answers, timedOut) {
            return ref.read(mcqRepositoryProvider).savePlacementDraft(
                  uid: uid,
                  draft: PlacementDraft(
                    currentIndex: index,
                    selectedAnswers: answers,
                    timedOutIndices: timedOut,
                    questionIds: questions.map((q) => q.id).toList(),
                  ),
                );
          },
          onExit: () => ref.read(authControllerProvider.notifier).signOut(),
        );
      },
      loading: () => const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.accentTeal),
        ),
      ),
      error: (error, _) => Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 40,
                  color: AppColors.error,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Could not load placement questions. Check your connection and try again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(placementQuestionsProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
