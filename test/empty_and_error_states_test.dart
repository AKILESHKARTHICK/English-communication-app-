import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:speakup/features/profile/domain/billing_models.dart';
import 'package:speakup/features/profile/presentation/widgets/premium_plan_card.dart';
import 'package:speakup/features/progress/domain/progress_models.dart';
import 'package:speakup/features/progress/presentation/widgets/score_trend_card.dart';
import 'package:speakup/features/progress/presentation/widgets/skills_and_words_cards.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('PremiumPlanCard states', () {
    testWidgets('renders loading, error with retry, empty, and priced upgrade CTA',
        (tester) async {
      var retried = false;

      // Loading state
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanCard(
              isPremium: false,
              plans: const [],
              selectedPlanId: '',
              isLoadingPlans: true,
              plansError: null,
              isBusy: false,
              onRetryPlans: () {},
              onSelectPlan: (_) {},
              onUpgradeTap: () {},
              onRestoreTap: () {},
            ),
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Error state
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanCard(
              isPremium: false,
              plans: const [],
              selectedPlanId: '',
              isLoadingPlans: false,
              plansError: 'Failed to load plans',
              isBusy: false,
              onRetryPlans: () => retried = true,
              onSelectPlan: (_) {},
              onUpgradeTap: () {},
              onRestoreTap: () {},
            ),
          ),
        ),
      );
      expect(find.text('Failed to load plans'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(retried, isTrue);

      // Empty state
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanCard(
              isPremium: false,
              plans: const [],
              selectedPlanId: '',
              isLoadingPlans: false,
              plansError: null,
              isBusy: false,
              onRetryPlans: () {},
              onSelectPlan: (_) {},
              onUpgradeTap: () {},
              onRestoreTap: () {},
            ),
          ),
        ),
      );
      expect(
        find.textContaining('No subscription plans are configured yet'),
        findsOneWidget,
      );

      // Active plan shows exact price on payment button
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanCard(
              isPremium: false,
              plans: const [
                PremiumPlan(
                  id: 'yearly',
                  productId: 'speakup_premium_12m',
                  durationLabel: '12 months',
                  priceLabel: 'Rs 150',
                  priceInr: 150,
                  badgeLabel: 'Best value',
                ),
              ],
              selectedPlanId: 'yearly',
              isLoadingPlans: false,
              plansError: null,
              isBusy: false,
              onRetryPlans: () {},
              onSelectPlan: (_) {},
              onUpgradeTap: () {},
              onRestoreTap: () {},
            ),
          ),
        ),
      );
      expect(find.text('Pay Rs 150 · Upgrade'), findsOneWidget);
    });
  });

  group('Progress empty cards', () {
    testWidgets('shows empty state messages when no records exist',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const ScoreTrendCard(
                    points: [],
                    range: ProgressRange.week,
                  ),
                  const SkillsBreakdownCard(skills: []),
                  MispronouncedWordsCard(
                    words: const [],
                    activeWord: null,
                    onSpeakWord: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No score history yet'), findsOneWidget);
      expect(find.textContaining('No skill breakdown yet'), findsOneWidget);
      expect(find.text('No mispronounced words flagged yet.'), findsOneWidget);
    });
  });
}
