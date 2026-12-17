import 'dart:async';

import 'package:dartssh2/dartssh2.dart';

import '../../core/errors.dart';
import '../../domain/host_profile.dart';

typedef EndpointOpener<T> = Future<T> Function(
  HostEndpoint endpoint,
  Duration timeout,
);

class RacedEndpointResult<T> {
  final HostEndpoint endpoint;
  final T connection;
  final int rttMs;

  const RacedEndpointResult({
    required this.endpoint,
    required this.connection,
    required this.rttMs,
  });
}

/// Happy-Eyeballs staggered multi-endpoint racer (e.g. LAN -> Tailscale ->
/// EasyTier -> Public). Starts candidates with [stagger] spacing, returns the
/// first successful connection, and disposes any slower winners cleanly.
class EndpointRacer {
  static const Duration defaultStagger = Duration(milliseconds: 250);

  static Future<RacedEndpointResult<T>> race<T>({
    required List<HostEndpoint> endpoints,
    required EndpointOpener<T> open,
    required void Function(T connection) dispose,
    Duration timeout = const Duration(seconds: 12),
    Duration stagger = defaultStagger,
  }) async {
    if (endpoints.isEmpty) throw const LinkIssue('network');
    if (endpoints.length == 1) {
      final sw = Stopwatch()..start();
      try {
        final conn = await open(endpoints.first, timeout);
        sw.stop();
        return RacedEndpointResult(
          endpoint: endpoints.first,
          connection: conn,
          rttMs: sw.elapsedMilliseconds.clamp(1, 60000),
        );
      } catch (_) {
        throw const LinkIssue('network');
      }
    }

    final winner = Completer<RacedEndpointResult<T>>();
    var remaining = endpoints.length;

    for (var i = 0; i < endpoints.length; i++) {
      final ep = endpoints[i];
      final delay = stagger * i;
      unawaited(() async {
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
        }
        if (winner.isCompleted) return;
        final sw = Stopwatch()..start();
        try {
          final conn = await open(ep, timeout);
          sw.stop();
          if (!winner.isCompleted) {
            winner.complete(
              RacedEndpointResult(
                endpoint: ep,
                connection: conn,
                rttMs: sw.elapsedMilliseconds.clamp(1, 60000),
              ),
            );
          } else {
            dispose(conn);
          }
        } catch (_) {
          remaining--;
          if (remaining == 0 && !winner.isCompleted) {
            winner.completeError(const LinkIssue('network'));
          }
        }
      }());
    }
    return winner.future;
  }

  static Future<RacedEndpointResult<SSHSocket>> raceSshSockets(
    HostProfile host,
    Duration timeout,
  ) => race<SSHSocket>(
    endpoints: host.allEndpoints,
    open: (ep, t) => SSHSocket.connect(ep.host, ep.port, timeout: t),
    dispose: (socket) {
      try {
        socket.destroy();
      } catch (_) {}
    },
    timeout: timeout,
  );
}
