import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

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

@JS('Razorpay')
extension type _RazorpayJs._(JSObject _) implements JSObject {
  external factory _RazorpayJs(JSObject options);
  external void open();
}

@JS('Razorpay')
external JSAny? get _razorpayConstructor;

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
  if (_razorpayConstructor == null) {
    return Future<RazorpayCheckoutResult>.error(
      StateError(
        'Razorpay checkout script is not loaded yet. Check your internet connection and refresh.',
      ),
    );
  }

  final completer = Completer<RazorpayCheckoutResult>();

  final options = JSObject();
  options['key'] = keyId.toJS;
  options['amount'] = amountPaise.toJS;
  options['currency'] = currency.toJS;
  options['name'] = name.toJS;
  options['description'] = description.toJS;
  options['order_id'] = orderId.toJS;

  final prefill = JSObject();
  prefill['name'] = customerName.toJS;
  if (customerEmail.isNotEmpty) {
    prefill['email'] = customerEmail.toJS;
  }
  options['prefill'] = prefill;

  final theme = JSObject();
  theme['color'] = '#1F3A5F'.toJS;
  options['theme'] = theme;

  options['handler'] = ((JSObject response) {
    if (completer.isCompleted) return;
    final rzpOrderId =
        (response['razorpay_order_id'] as JSString?)?.toDart ?? orderId;
    final rzpPaymentId =
        (response['razorpay_payment_id'] as JSString?)?.toDart ?? '';
    final rzpSignature =
        (response['razorpay_signature'] as JSString?)?.toDart ?? '';
    if (rzpPaymentId.isEmpty || rzpSignature.isEmpty) {
      completer.completeError(
        StateError('Incomplete payment response from Razorpay.'),
      );
      return;
    }
    completer.complete(
      RazorpayCheckoutResult(
        orderId: rzpOrderId,
        paymentId: rzpPaymentId,
        signature: rzpSignature,
      ),
    );
  }).toJS;

  final modal = JSObject();
  modal['ondismiss'] = (() {
    if (!completer.isCompleted) {
      completer.completeError(StateError('Payment cancelled.'));
    }
  }).toJS;
  options['modal'] = modal;

  final rzp = _RazorpayJs(options);
  rzp.open();
  return completer.future;
}
