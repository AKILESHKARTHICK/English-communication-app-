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
