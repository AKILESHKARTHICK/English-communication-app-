import 'dart:io';

Future<bool> probeInternetReachability() async {
  try {
    final result = await InternetAddress.lookup(
      'clients3.google.com',
    ).timeout(const Duration(seconds: 3));
    return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
  } catch (_) {
    return false;
  }
}
