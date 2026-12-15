/// Plan options loaded from the `premium_plans` table or store offerings.
class PremiumPlan {
  const PremiumPlan({
    required this.id,
    required this.productId,
    required this.durationLabel,
    required this.priceLabel,
    required this.priceInr,
    this.badgeLabel,
  });

  /// Internal plan identifier and product lookup key.
  final String id;

  /// Product ID configured in `premium_plans` / Play Store / App Store Connect.
  final String productId;

  /// Short duration label shown on the plan tile (e.g., "1 month").
  final String durationLabel;

  /// Display price shown on the plan tile (e.g., "Rs 20").
  final String priceLabel;

  /// Numeric price in INR.
  final int priceInr;

  /// Optional badge text (e.g., "Best value").
  final String? badgeLabel;

  factory PremiumPlan.fromMap(Map<String, dynamic> map) {
    return PremiumPlan(
      id: (map['id'] ?? '').toString(),
      productId: (map['product_id'] ?? map['productId'] ?? '').toString(),
      durationLabel:
          (map['duration_label'] ?? map['durationLabel'] ?? '').toString(),
      priceLabel: (map['price_label'] ?? map['priceLabel'] ?? '').toString(),
      priceInr: (map['price_inr'] ?? map['priceInr'] as num?)?.toInt() ?? 0,
      badgeLabel: (map['badge_label'] ?? map['badgeLabel']) as String?,
    );
  }
}

/// Checkout confirmation returned by Razorpay Web or Mobile checkout.
class RazorpayCheckoutResult {
  const RazorpayCheckoutResult({
    required this.orderId,
    required this.paymentId,
    required this.signature,
  });

  final String orderId;
  final String paymentId;
  final String signature;
}

/// Result returned from a billing status, purchase, or restore operation.
class BillingResult {
  const BillingResult({
    required this.isPremium,
    required this.message,
    this.activeProductId,
  });

  final bool isPremium;
  final String message;
  final String? activeProductId;
}

/// Abstraction over Razorpay / RevenueCat billing.
abstract class BillingService {
  /// Configures the billing SDK for [userId] if not already initialized.
  Future<void> initialize({String? userId});

  /// Returns live subscription plans from backend/store.
  Future<List<PremiumPlan>> fetchPlans();

  /// Checks whether the user currently owns the premium entitlement.
  Future<bool> hasActivePremium();

  /// Purchases the selected [plan] and returns updated entitlement status.
  Future<BillingResult> purchasePlan(PremiumPlan plan);

  /// Restores prior purchases / checks paid orders and returns updated status.
  Future<BillingResult> restorePurchases();
}
