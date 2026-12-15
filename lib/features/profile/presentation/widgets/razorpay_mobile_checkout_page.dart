import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/router/app_router.dart';
import '../../domain/billing_models.dart';

/// Opens an in-app Razorpay Standard Checkout modal on Android and iOS using
/// [WebViewWidget] and resolves with the payment credentials for server verification.
Future<RazorpayCheckoutResult> openRazorpayMobileCheckout({
  required String keyId,
  required String orderId,
  required int amountPaise,
  required String currency,
  required String name,
  required String description,
  required String customerName,
  required String customerEmail,
}) async {
  final navState = rootNavigatorKey.currentState;
  if (navState == null) {
    throw StateError('Unable to open checkout window right now. Please try again.');
  }

  final result = await navState.push<RazorpayCheckoutResult>(
    MaterialPageRoute<RazorpayCheckoutResult>(
      fullscreenDialog: true,
      builder: (_) => _RazorpayMobileCheckoutPage(
        keyId: keyId,
        orderId: orderId,
        amountPaise: amountPaise,
        currency: currency,
        name: name,
        description: description,
        customerName: customerName,
        customerEmail: customerEmail,
      ),
    ),
  );

  if (result == null) {
    throw StateError('Payment cancelled.');
  }
  return result;
}

class _RazorpayMobileCheckoutPage extends StatefulWidget {
  const _RazorpayMobileCheckoutPage({
    required this.keyId,
    required this.orderId,
    required this.amountPaise,
    required this.currency,
    required this.name,
    required this.description,
    required this.customerName,
    required this.customerEmail,
  });

  final String keyId;
  final String orderId;
  final int amountPaise;
  final String currency;
  final String name;
  final String description;
  final String customerName;
  final String customerEmail;

  @override
  State<_RazorpayMobileCheckoutPage> createState() =>
      _RazorpayMobileCheckoutPageState();
}

class _RazorpayMobileCheckoutPageState
    extends State<_RazorpayMobileCheckoutPage> {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..addJavaScriptChannel(
        'RazorpayBridge',
        onMessageReceived: (message) => _handleBridgeMessage(message.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null &&
                !const <String>{'http', 'https', 'about', 'data'}
                    .contains(uri.scheme.toLowerCase())) {
              unawaited(
                launchUrl(uri, mode: LaunchMode.externalApplication)
                    .catchError((_) => false),
              );
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadHtmlString(
        _buildCheckoutHtml(),
        baseUrl: 'https://checkout.razorpay.com/',
      );
  }

  void _handleBridgeMessage(String raw) {
    if (_closed || !mounted) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final type = decoded['type']?.toString();
      if (type == 'success') {
        final paymentId = (decoded['razorpay_payment_id'] ?? '').toString();
        final orderId =
            (decoded['razorpay_order_id'] ?? widget.orderId).toString();
        final signature = (decoded['razorpay_signature'] ?? '').toString();
        if (paymentId.isEmpty || signature.isEmpty) {
          _closed = true;
          Navigator.of(context).pop(null);
          return;
        }
        _closed = true;
        Navigator.of(context).pop(
          RazorpayCheckoutResult(
            orderId: orderId,
            paymentId: paymentId,
            signature: signature,
          ),
        );
      } else if (type == 'dismiss' || type == 'error') {
        _closed = true;
        Navigator.of(context).pop(null);
      }
    } catch (_) {}
  }

  String _buildCheckoutHtml() {
    final optionsJson = jsonEncode(<String, dynamic>{
      'key': widget.keyId,
      'amount': widget.amountPaise,
      'currency': widget.currency,
      'name': widget.name,
      'description': widget.description,
      'order_id': widget.orderId,
      'prefill': <String, dynamic>{
        'name': widget.customerName,
        if (widget.customerEmail.isNotEmpty) 'email': widget.customerEmail,
      },
      'theme': <String, dynamic>{'color': '#1F3A5F'},
    });

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      min-height: 90vh;
      margin: 0;
      padding: 24px;
      background: #F7F9FC;
      color: #1F3A5F;
      text-align: center;
    }
    button {
      background: #0F9D8E;
      color: #FFFFFF;
      border: none;
      border-radius: 10px;
      padding: 14px 24px;
      font-size: 16px;
      font-weight: 600;
      margin-top: 16px;
    }
  </style>
  <script src="https://checkout.razorpay.com/v1/checkout.js"></script>
</head>
<body>
  <h3 style="margin-bottom:8px;">SpeakUp Plus Checkout</h3>
  <p style="margin:0;color:#52647A;">Opening Razorpay secure payment...</p>
  <button onclick="openCheckout()">Open Payment Window</button>
  <script>
    var options = $optionsJson;
    options.handler = function (response) {
      RazorpayBridge.postMessage(JSON.stringify({
        type: 'success',
        razorpay_order_id: response.razorpay_order_id || options.order_id,
        razorpay_payment_id: response.razorpay_payment_id || '',
        razorpay_signature: response.razorpay_signature || ''
      }));
    };
    options.modal = {
      ondismiss: function () {
        RazorpayBridge.postMessage(JSON.stringify({ type: 'dismiss' }));
      }
    };
    function openCheckout() {
      if (typeof Razorpay === 'undefined') {
        RazorpayBridge.postMessage(JSON.stringify({ type: 'error', message: 'Razorpay failed to load.' }));
        return;
      }
      var rzp = new Razorpay(options);
      rzp.on('payment.failed', function (resp) {
        RazorpayBridge.postMessage(JSON.stringify({ type: 'error', message: (resp && resp.error && resp.error.description) || 'Payment failed.' }));
      });
      rzp.open();
    }
    window.addEventListener('load', function () {
      setTimeout(openCheckout, 200);
    });
  </script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.primary,
        title: const Text('Complete Payment'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () {
            if (_closed) return;
            _closed = true;
            Navigator.of(context).pop(null);
          },
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            const Center(
              child: CircularProgressIndicator(color: AppColors.accentTeal),
            ),
        ],
      ),
    );
  }
}
