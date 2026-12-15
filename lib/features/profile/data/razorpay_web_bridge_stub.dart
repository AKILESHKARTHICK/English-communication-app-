import '../domain/billing_models.dart';

export '../domain/billing_models.dart' show RazorpayCheckoutResult;

Future<RazorpayCheckoutResult> openRazorpayWebCheckout({
  required String keyId,
  required String orderId,
  required int amountPaise,
  required String currency,
  required String name,
  required String description,
  required String customerName,
  required String customerEmail,
}) {
  throw UnsupportedError(
    'Razorpay web checkout is only supported in web browsers.',
  );
}
