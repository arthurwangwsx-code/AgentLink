import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Observes OS network transitions (Wi-Fi <-> mobile <-> VPN) and triggers
/// debounced connection probes so mobile switches recover without hanging.
class NetworkMonitor extends ChangeNotifier {
  final Connectivity _connectivity;
  final VoidCallback onNetworkTransition;

  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _debounce;
  String _lastSignature = '';
  String activeNetworkLabel = 'unknown';

  NetworkMonitor({
    Connectivity? connectivity,
    required this.onNetworkTransition,
  }) : _connectivity = connectivity ?? Connectivity();

  void start() {
    if (_sub != null) return;
    try {
      _sub = _connectivity.onConnectivityChanged.listen(
        _handleResults,
        onError: (Object _) {},
      );
    } catch (_) {
      // Safe no-op in headless/test environments without plugin channel.
    }
  }

  void _handleResults(List<ConnectivityResult> results) {
    final labels = results
        .where((r) => r != ConnectivityResult.none)
        .map((r) => r.name)
        .toList()
      ..sort();
    final sig = labels.isEmpty ? 'offline' : labels.join('+');
    activeNetworkLabel = sig;
    if (_lastSignature.isEmpty) {
      _lastSignature = sig;
      notifyListeners();
      return;
    }
    if (sig == _lastSignature) return;
    _lastSignature = sig;
    notifyListeners();
    if (sig != 'offline') {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 600), onNetworkTransition);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
