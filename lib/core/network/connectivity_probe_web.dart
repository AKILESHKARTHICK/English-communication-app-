import 'dart:js_interop';

@JS('navigator.onLine')
external bool get _navigatorOnLine;

Future<bool> probeInternetReachability() async => _navigatorOnLine;
