import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../domain/billing_models.dart';

/// Stitch-styled Go Premium gradient card with real plan loading/empty/error
/// states and Razorpay / store checkout actions.
class PremiumPlanCard extends StatelessWidget {
  const PremiumPlanCard({
    super.key,
    required this.isPremium,
    required this.plans,
    required this.selectedPlanId,
    required this.isLoadingPlans,
    required this.plansError,
    required this.isBusy,
    required this.onRetryPlans,
    required this.onSelectPlan,
    required this.onUpgradeTap,
    required this.onRestoreTap,
  });

  final bool isPremium;
  final List<PremiumPlan> plans;
  final String selectedPlanId;
  final bool isLoadingPlans;
  final String? plansError;
  final bool isBusy;
  final VoidCallback onRetryPlans;
  final ValueChanged<String> onSelectPlan;
  final VoidCallback onUpgradeTap;
  final VoidCallback onRestoreTap;

  PremiumPlan? get _selectedPlan {
    if (plans.isEmpty) return null;
    for (final p in plans) {
      if (p.id == selectedPlanId) return p;
    }
    return plans.last;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final selected = _selectedPlan;

    return Container(
      key: const Key('premium_section_card'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.tealText],
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isPremium ? 'SpeakUp Premium Active' : 'Go Premium',
                      style: textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isPremium
                          ? 'Ad-free practice, unlimited AI assistant & PDF reports unlocked.'
                          : 'No ads, unlimited AI assistant, PDF reports',
                      style: textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                Icons.workspace_premium_rounded,
                color: AppColors.highlightOrange,
                size: 30,
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (isPremium) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.verified_rounded,
                    color: AppColors.highlightOrange,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'All premium benefits are active on your account.',
                      style: textTheme.bodySmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                key: const Key('restore_purchases_button'),
                onPressed: isBusy ? null : onRestoreTap,
                child: Text(
                  'Restore purchases',
                  style: textTheme.labelMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                    decoration: TextDecoration.underline,
                    decorationColor: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
          ] else if (isLoadingPlans) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),
          ] else if (plansError != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Text(
                    plansError!,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: onRetryPlans,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ] else if (plans.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'No subscription plans are configured yet. Seed the "premium_plans" table via /tools to enable checkout.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: Colors.white),
              ),
            ),
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 0; i < plans.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _PlanTile(
                      plan: plans[i],
                      isSelected: plans[i].id == selected?.id,
                      onTap: isBusy ? null : () => onSelectPlan(plans[i].id),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              key: const Key('premium_upgrade_button'),
              onPressed: isBusy || selected == null ? null : onUpgradeTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.highlightOrange,
                foregroundColor: const Color(0xFF2F1400),
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: isBusy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Color(0xFF2F1400),
                      ),
                    )
                  : Text(
                      selected == null
                          ? 'Upgrade'
                          : 'Pay ${selected.priceLabel} · Upgrade',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                key: const Key('restore_purchases_button'),
                onPressed: isBusy ? null : onRestoreTap,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white.withValues(alpha: 0.88),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                ),
                child: Text(
                  'Restore purchases',
                  style: textTheme.labelMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({
    required this.plan,
    required this.isSelected,
    required this.onTap,
  });

  final PremiumPlan plan;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: InkWell(
            key: Key('plan_tile_${plan.id}'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? AppColors.highlightOrange
                      : Colors.white.withValues(alpha: 0.24),
                  width: isSelected ? 2 : 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    plan.durationLabel,
                    textAlign: TextAlign.center,
                    style: textTheme.labelSmall?.copyWith(
                      color: isSelected
                          ? AppColors.textSecondary
                          : Colors.white.withValues(alpha: 0.82),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    plan.priceLabel,
                    textAlign: TextAlign.center,
                    style: textTheme.titleMedium?.copyWith(
                      color: isSelected ? AppColors.primary : Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (plan.badgeLabel != null)
          Positioned(
            top: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.highlightOrange,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                plan.badgeLabel!,
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 9.5,
                  color: const Color(0xFF2F1400),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
