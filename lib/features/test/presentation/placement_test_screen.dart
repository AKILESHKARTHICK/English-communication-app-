import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/mcq_repository_impl.dart';
import '../domain/mcq_question.dart';
import '../domain/mcq_repository.dart';
import 'mcq_test_screen.dart';

/// Restores exact saved question order when resuming a placement draft.
List<McqQuestion> restoreDraftQuestionOrder(
  List<McqQuestion> loaded,
  PlacementDraft? draft,
) {
  if (draft == null || draft.questionIds.isEmpty) return loaded;
  final byId = <String, McqQuestion>{
    for (final q in loaded) q.id: q,
  };
  final ordered = <McqQuestion>[];
  final seen = <String>{};
  for (final id in draft.questionIds) {
    final match = byId[id];
    if (match != null && seen.add(id)) {
      ordered.add(match);
    }
  }
  for (final q in loaded) {
    if (seen.add(q.id)) {
      ordered.add(q);
    }
  }
  return ordered;
}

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
          debugPrint(
            'Developer hint: Import placement questions via /tools (tools/import_questions.js) and tap Retry.',
          );
          return Scaffold(
            backgroundColor: AppColors.background,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.assignment_outlined,
                      size: 48,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Questions are being updated. Please try again later.',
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
        final orderedQuestions = restoreDraftQuestionOrder(questions, draft);
        final uid = session.user.uid;
        return McqTestScreen(
          questions: orderedQuestions,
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
                    questionIds: orderedQuestions.map((q) => q.id).toList(),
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
                  'Something went wrong. Please try again.',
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
