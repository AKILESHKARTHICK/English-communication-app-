import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/supabase_bootstrap.dart';
import '../domain/billing_models.dart';
import '../presentation/widgets/razorpay_mobile_checkout_page.dart';
import 'razorpay_web_bridge_stub.dart'
    if (dart.library.js_interop) 'razorpay_web_bridge_web.dart';

const String _razorpayLocalUrl = String.fromEnvironment(
  'RAZORPAY_CHECKOUT_URL',
  defaultValue: 'http://127.0.0.1:8787',
);

/// RevenueCat configuration supplied via `--dart-define` (never hardcoded).
class RevenueCatConfig {
  const RevenueCatConfig._();

  static const String androidApiKey = String.fromEnvironment(
    'REVENUECAT_ANDROID_API_KEY',
  );
  static const String iosApiKey = String.fromEnvironment(
    'REVENUECAT_IOS_API_KEY',
  );
  static const String entitlementId = String.fromEnvironment(
    'REVENUECAT_ENTITLEMENT_ID',
    defaultValue: 'premium',
  );

  static String get currentPlatformApiKey {
    if (kIsWeb) return '';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return androidApiKey;
      case TargetPlatform.iOS:
        return iosApiKey;
      default:
        return '';
    }
  }

  static bool get isConfigured => currentPlatformApiKey.trim().isNotEmpty;
}

/// Real Razorpay + Supabase Edge Function (`razorpay-checkout`) billing service.
class RazorpayBillingService implements BillingService {
  RazorpayBillingService({SupabaseClient? client})
      : _client = client ?? SupabaseBootstrap.client;

  final SupabaseClient _client;
  String? _userId;

  @override
  Future<void> initialize({String? userId}) async {
    _userId = userId;
  }

  @override
  Future<List<PremiumPlan>> fetchPlans() async {
    try {
      var rows = await _client
          .from('premium_plans')
          .select()
          .eq('is_active', true)
          .order('order_index', ascending: true);

      if (rows.isEmpty) {
        try {
          await _client.rpc<dynamic>('generate_daily_speakup_content');
          rows = await _client
              .from('premium_plans')
              .select()
              .eq('is_active', true)
              .order('order_index', ascending: true);
        } on PostgrestException catch (_) {}
      }

      return rows
          .map((row) => PremiumPlan.fromMap(row))
          .toList(growable: false);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205') {
        return const <PremiumPlan>[];
      }
      rethrow;
    }
  }

  @override
  Future<bool> hasActivePremium() async {
    final uid = _userId ?? _client.auth.currentUser?.id;
    if (uid == null || uid.isEmpty) return false;
    try {
      final profile = await _client
          .from('profiles')
          .select('is_premium')
          .eq('id', uid)
          .maybeSingle();
      if (profile?['is_premium'] == true) return true;
    } on PostgrestException catch (_) {}

    try {
      final paidOrder = await _client
          .from('payment_orders')
          .select('id')
          .eq('uid', uid)
          .eq('status', 'paid')
          .limit(1)
          .maybeSingle();
      return paidOrder != null;
    } on PostgrestException catch (_) {
      return false;
    }
  }

  Future<FunctionResponse> _invokeCheckout(Map<String, dynamic> body) async {
    final canUseLocalRelay = kIsWeb &&
        (Uri.base.host == '127.0.0.1' || Uri.base.host == 'localhost') &&
        _razorpayLocalUrl.isNotEmpty;

    Future<FunctionResponse> invokeLocalRelay() {
      final accessToken = _client.auth.currentSession?.accessToken ?? '';
      final localClient = FunctionsClient(
        _razorpayLocalUrl,
        <String, String>{
          if (accessToken.isNotEmpty) 'Authorization': 'Bearer $accessToken',
        },
      );
      return localClient.invoke('razorpay-checkout', body: body);
    }

    try {
      return await _client.functions.invoke('razorpay-checkout', body: body);
    } on FunctionException catch (e) {
      if (canUseLocalRelay &&
          (e.status == 404 || e.status == 502 || e.status == 503)) {
        return invokeLocalRelay();
      }
      rethrow;
    } catch (_) {
      if (canUseLocalRelay) {
        return invokeLocalRelay();
      }
      rethrow;
    }
  }

  @override
  Future<BillingResult> purchasePlan(PremiumPlan plan) async {
    try {
      final createRes = await _invokeCheckout(<String, dynamic>{
        'action': 'create_order',
        'planId': plan.id,
      });

      final orderData = createRes.data;
      if (orderData is! Map) {
        return const BillingResult(
          isPremium: false,
          message: 'Invalid order response from payment server.',
        );
      }
      final order = Map<String, dynamic>.from(orderData);
      if (order['error'] != null) {
        return BillingResult(
          isPremium: false,
          message: order['error'].toString(),
        );
      }

      final keyId = (order['keyId'] ?? '').toString();
      final orderId = (order['orderId'] ?? '').toString();
      final amountPaise = (order['amountPaise'] as num?)?.toInt() ?? 0;
      final currency = (order['currency'] ?? 'INR').toString();
      final description = '${plan.durationLabel} (${plan.priceLabel})';
      final customerName = (order['customerName'] ?? 'Student').toString();
      final customerEmail = (order['customerEmail'] ?? '').toString();

      final checkoutResult = kIsWeb
          ? await openRazorpayWebCheckout(
              keyId: keyId,
              orderId: orderId,
              amountPaise: amountPaise,
              currency: currency,
              name: 'SpeakUp Plus',
              description: description,
              customerName: customerName,
              customerEmail: customerEmail,
            )
          : await openRazorpayMobileCheckout(
              keyId: keyId,
              orderId: orderId,
              amountPaise: amountPaise,
              currency: currency,
              name: 'SpeakUp Plus',
              description: description,
              customerName: customerName,
              customerEmail: customerEmail,
            );

      final verifyRes = await _invokeCheckout(<String, dynamic>{
        'action': 'verify_payment',
        'razorpayOrderId': checkoutResult.orderId,
        'razorpayPaymentId': checkoutResult.paymentId,
        'razorpaySignature': checkoutResult.signature,
      });

      final verifyData = verifyRes.data;
      if (verifyData is! Map) {
        return const BillingResult(
          isPremium: false,
          message: 'Payment verification failed.',
        );
      }
      final verified = Map<String, dynamic>.from(verifyData);
      if (verified['error'] != null) {
        return BillingResult(
          isPremium: false,
          message: verified['error'].toString(),
        );
      }

      return BillingResult(
        isPremium: verified['isPremium'] == true,
        activeProductId: verified['activeProductId'] as String? ?? plan.productId,
        message:
            (verified['message'] as String?) ??
            'Payment verified! SpeakUp Plus is now active.',
      );
    } on FunctionException catch (e) {
      if (e.status == 404) {
        return const BillingResult(
          isPremium: false,
          message: 'Payment service is not available right now. Please try again later.',
        );
      }
      Map<String, dynamic>? detailsMap;
      final rawDetails = e.details;
      if (rawDetails is Map) {
        detailsMap = Map<String, dynamic>.from(rawDetails);
      } else if (rawDetails is String && rawDetails.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(rawDetails);
          if (parsed is Map) detailsMap = Map<String, dynamic>.from(parsed);
        } catch (_) {}
      }
      final serverMessage = detailsMap != null && detailsMap['error'] != null
          ? detailsMap['error'].toString()
          : (e.reasonPhrase ?? 'Payment request failed.');
      return BillingResult(isPremium: false, message: serverMessage);
    } on StateError catch (e) {
      return BillingResult(isPremium: false, message: e.message);
    } catch (e) {
      return BillingResult(
        isPremium: false,
        message: 'Payment could not be completed: $e',
      );
    }
  }

  @override
  Future<BillingResult> restorePurchases() async {
    final active = await hasActivePremium();
    return BillingResult(
      isPremium: active,
      message: active
          ? 'SpeakUp Plus subscription is active on your account.'
          : 'No verified payments were found for your account.',
    );
  }
}

/// RevenueCat implementation backed by `purchases_flutter` (Google Play / App Store).
class RevenueCatBillingService implements BillingService {
  RevenueCatBillingService({this.entitlementId = RevenueCatConfig.entitlementId});

  final String entitlementId;
  bool _configured = false;

  @override
  Future<void> initialize({String? userId}) async {
    final apiKey = RevenueCatConfig.currentPlatformApiKey.trim();
    if (apiKey.isEmpty) return;

    if (!_configured) {
      final config = PurchasesConfiguration(apiKey);
      if (userId != null && userId.isNotEmpty) {
        config.appUserID = userId;
      }
      await Purchases.configure(config);
      _configured = true;
    } else if (userId != null && userId.isNotEmpty) {
      await Purchases.logIn(userId);
    }
  }

  @override
  Future<List<PremiumPlan>> fetchPlans() async {
    if (!_configured) return const <PremiumPlan>[];
    final offerings = await Purchases.getOfferings();
    final current = offerings.current;
    if (current == null || current.availablePackages.isEmpty) {
      return const <PremiumPlan>[];
    }

    return current.availablePackages.map((pkg) {
      final product = pkg.storeProduct;
      return PremiumPlan(
        id: pkg.identifier,
        productId: product.identifier,
        durationLabel: product.title.isNotEmpty ? product.title : pkg.identifier,
        priceLabel: product.priceString,
        priceInr: product.price.round(),
      );
    }).toList(growable: false);
  }

  @override
  Future<bool> hasActivePremium() async {
    if (!_configured) return false;
    try {
      final customerInfo = await Purchases.getCustomerInfo();
      return _isEntitlementActive(customerInfo);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<BillingResult> purchasePlan(PremiumPlan plan) async {
    if (!_configured) {
      return const BillingResult(
        isPremium: false,
        message: 'Store billing is not configured in this build.',
      );
    }

    try {
      final offerings = await Purchases.getOfferings();
      final current = offerings.current;
      if (current == null) {
        return const BillingResult(
          isPremium: false,
          message: 'No subscription offerings found. Check Play Console setup.',
        );
      }

      Package? targetPackage;
      for (final pkg in current.availablePackages) {
        if (pkg.identifier == plan.id ||
            pkg.storeProduct.identifier == plan.productId) {
          targetPackage = pkg;
          break;
        }
      }

      if (targetPackage == null) {
        return BillingResult(
          isPremium: false,
          message: 'Plan "${plan.durationLabel}" is unavailable right now.',
        );
      }

      final purchaseResult = await Purchases.purchase(
        PurchaseParams.package(targetPackage),
      );
      final active = _isEntitlementActive(purchaseResult.customerInfo);
      return BillingResult(
        isPremium: active,
        activeProductId: plan.productId,
        message: active
            ? 'SpeakUp Premium (${plan.durationLabel}) is now active!'
            : 'Purchase completed, awaiting entitlement activation.',
      );
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return const BillingResult(
          isPremium: false,
          message: 'Purchase cancelled.',
        );
      }
      return BillingResult(
        isPremium: false,
        message: e.message ?? 'Unable to complete purchase.',
      );
    }
  }

  @override
  Future<BillingResult> restorePurchases() async {
    if (!_configured) {
      return const BillingResult(
        isPremium: false,
        message: 'Billing is not configured in this build.',
      );
    }
    try {
      final info = await Purchases.restorePurchases();
      final active = _isEntitlementActive(info);
      return BillingResult(
        isPremium: active,
        message: active
            ? 'Purchases restored! Premium is active.'
            : 'No previous SpeakUp Premium purchases were found.',
      );
    } catch (_) {
      return const BillingResult(
        isPremium: false,
        message: 'Could not restore purchases. Please try again.',
      );
    }
  }

  bool _isEntitlementActive(CustomerInfo info) {
    final entitlement = info.entitlements.active[entitlementId];
    return entitlement?.isActive ?? info.entitlements.active.isNotEmpty;
  }
}
