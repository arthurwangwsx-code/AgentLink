import 'dart:async';
import 'dart:typed_data';

import '../domain/connection_metrics.dart';
import '../domain/host_profile.dart';

abstract class TransportChannel {
  Stream<Uint8List> get stdout;
  Stream<Uint8List> get stderr;
  Future<void> get done;
  int? get exitCode;

  void write(Uint8List data);
  Future<void> closeStdin();
  Future<void> close();
}

abstract class PtyChannel extends TransportChannel {
  void resize(int cols, int rows);
}

abstract interface class PtyCapableTransport {
  Future<PtyChannel> openShellPty(
    HostProfile host,
    AuthCredential credential, {
    required int cols,
    required int rows,
  });
}

abstract class ChatTransport {
  TransportKind get kind;

  /// Broadcasts hostKey whenever a pooled connection drops unexpectedly.
  Stream<String> get onConnectionLost;

  /// Probes host identity (e.g. triggers `LinkIssue('unverified', offered)`
  /// when fingerprint is empty, or verifies an existing pin without credentials).
  Future<void> verifyHost(HostProfile host);

  /// Ensures an authenticated, healthy transport connection exists for [host],
  /// reusing an active pooled connection when available.
  Future<LatencySnapshot> ensureConnected(
    HostProfile host,
    AuthCredential credential,
  );

  /// Opens a command execution stream on [host], reusing the pooled connection
  /// when healthy and retrying idempotently if a stale connection was dropped.
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  );

  /// Measures round-trip latency for an active connection if present.
  Future<LatencySnapshot?> ping(HostProfile host);

  Future<void> probeAllNow();

  LatencySnapshot? latestLatency(HostProfile host);

  Future<void> disconnect(String hostKey);

  Future<void> disconnectAll();
}
