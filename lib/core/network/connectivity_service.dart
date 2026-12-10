import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connectivity_probe_stub.dart'
    if (dart.library.io) 'connectivity_probe_io.dart'
    if (dart.library.js_interop) 'connectivity_probe_web.dart';

/// Abstraction for checking network reachability across SpeakUp screens.
abstract class NetworkStatusService {
  Future<bool> hasInternetConnection();
  Stream<bool> watchConnectivity();
}

/// Real DNS/browser reachability probe.
class LiveNetworkStatusService implements NetworkStatusService {
  LiveNetworkStatusService({
    this.probeInterval = const Duration(seconds: 15),
  });

  final Duration probeInterval;

  @override
  Future<bool> hasInternetConnection() => probeInternetReachability();

  @override
  Stream<bool> watchConnectivity() async* {
    yield await hasInternetConnection();
    yield* Stream<void>.periodic(probeInterval).asyncMap(
      (_) => hasInternetConnection(),
    );
  }
}

final networkStatusServiceProvider = Provider<NetworkStatusService>((ref) {
  return LiveNetworkStatusService();
});

/// Reactive online/offline stream (`true` while online or before initial probe).
final isOnlineProvider = StreamProvider<bool>((ref) {
  return ref.watch(networkStatusServiceProvider).watchConnectivity();
});
