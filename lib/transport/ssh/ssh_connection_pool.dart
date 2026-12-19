import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import '../../core/errors.dart';
import '../../domain/connection_metrics.dart';
import '../../domain/host_profile.dart';
import '../chat_transport.dart';
import 'endpoint_racer.dart';
import 'fingerprint.dart';

/// Minimal client wrapper around `SSHClient` so pool logic is cleanly testable.
abstract class ManagedSshClient {
  bool get isClosed;
  Future<void> get done;
  Future<TransportChannel> execute(String command, Duration timeout);
  Future<void> ping(Duration timeout);
  Future<void> close();
}

abstract interface class PtyCapableSshClient {
  Future<PtyChannel> openShell(int cols, int rows, Duration timeout);
}

typedef SshClientConnector = Future<ManagedSshClient> Function(
  HostProfile host,
  AuthCredential credential,
  Duration timeout,
  Duration keepAliveInterval,
);

class DartSshChannel implements TransportChannel {
  final SSHSession _session;
  bool _stdinClosed = false;
  bool _closed = false;

  DartSshChannel(this._session);

  @override
  Stream<Uint8List> get stdout => _session.stdout;

  @override
  Stream<Uint8List> get stderr => _session.stderr;

  @override
  Future<void> get done => _session.done;

  @override
  int? get exitCode => _session.exitCode;

  @override
  void write(Uint8List data) {
    if (_closed || _stdinClosed) throw const LinkIssue('closed');
    _session.write(data);
  }

  @override
  Future<void> closeStdin() async {
    if (_stdinClosed || _closed) return;
    _stdinClosed = true;
    try {
      await _session.stdin.close();
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      _session.close();
    } catch (_) {}
  }
}

class DartSshPtyChannel extends DartSshChannel implements PtyChannel {
  DartSshPtyChannel(super.session);

  @override
  void resize(int cols, int rows) {
    if (_closed) return;
    try {
      _session.resizeTerminal(cols.clamp(20, 400), rows.clamp(5, 200));
    } catch (_) {}
  }
}

abstract interface class SshServiceProvider {
  SSHClient get services;
}

class _DartSshManagedClient
    implements SshServiceProvider, ManagedSshClient, PtyCapableSshClient {
  @override
  SSHClient get services => _client;
  final SSHClient _client;
  _DartSshManagedClient(this._client);

  @override
  bool get isClosed => _client.isClosed;

  @override
  Future<void> get done => _client.done;

  @override
  Future<TransportChannel> execute(String command, Duration timeout) async {
    final session = await _client.execute(command).timeout(timeout);
    return DartSshChannel(session);
  }

  @override
  Future<PtyChannel> openShell(int cols, int rows, Duration timeout) async {
    final session = await _client
        .shell(
          pty: SSHPtyConfig(
            type: 'xterm-256color',
            width: cols.clamp(20, 400),
            height: rows.clamp(5, 200),
          ),
        )
        .timeout(timeout);
    return DartSshPtyChannel(session);
  }

  @override
  Future<void> ping(Duration timeout) async {
    await _client.ping().timeout(timeout);
  }

  @override
  Future<void> close() async {
    try {
      _client.close();
    } catch (_) {}
  }
}

Future<ManagedSshClient> defaultDartSshConnector(
  HostProfile target,
  AuthCredential credential,
  Duration timeout,
  Duration keepAliveInterval,
) async {
  SSHSocket socket;
  try {
    final raced = await EndpointRacer.raceSshSockets(target, timeout);
    socket = raced.connection;
  } catch (_) {
    throw const LinkIssue('network');
  }
  return authenticateSocket(socket, target, credential, timeout);
}

Future<ManagedSshClient> authenticateSocket(
  SSHSocket socket,
  HostProfile target,
  AuthCredential credential,
  Duration timeout,
) async {
  String? offered;
  var verified = false;
  final password = credential.password;
  List<SSHKeyPair>? identities;
  if (credential.method == SshAuthMethod.privateKey &&
      credential.privateKeyPem != null &&
      credential.privateKeyPem!.trim().isNotEmpty) {
    try {
      identities = SSHKeyPair.fromPem(
        credential.privateKeyPem!.trim(),
        credential.passphrase?.isNotEmpty == true
            ? credential.passphrase
            : null,
      );
    } catch (_) {
      socket.destroy();
      throw const LinkIssue('privateKeyInvalid');
    }
  }
  final client = SSHClient(
    socket,
    username: target.user,
    // Managed by SshConnectionPool active ping timer (2-miss eviction).
    keepAliveInterval: null,
    handshakeTimeout: timeout,
    authTimeout: timeout,
    identities: identities,
    onVerifyHostKey: (_, bytes) {
      offered = ascii.decode(bytes, allowInvalid: true);
      verified = fingerprintMatches(target.fingerprint, offered!);
      return verified;
    },
    onPasswordRequest: () =>
        verified &&
            credential.method == SshAuthMethod.password &&
            password != null
        ? password
        : null,
  );
  unawaited(client.done.then<void>((_) {}, onError: (Object _) {}));
  try {
    await client.authenticated.timeout(timeout);
    if (!verified) throw const LinkIssue('pin');
    return _DartSshManagedClient(client);
  } catch (_) {
    client.close();
    if (target.fingerprint.isEmpty && offered != null) {
      throw LinkIssue('unverified', offered);
    }
    if (!verified && offered != null) throw const LinkIssue('mismatch');
    throw LinkIssue(verified ? 'authentication' : 'handshake');
  }
}

class _PoolEntry {
  final HostProfile host;
  final int credentialStamp;
  final ManagedSshClient client;
  LatencySnapshot latency;
  Timer? healthTimer;
  int consecutivePingMisses = 0;

  _PoolEntry({
    required this.host,
    required this.credentialStamp,
    required this.client,
    required this.latency,
  });

  void stopHealthTimer() {
    healthTimer?.cancel();
    healthTimer = null;
  }
}

/// Maintains one multiplexed, keep-alive SSH connection per verified host.
class SshConnectionPool {
  static const Duration defaultTimeout = Duration(seconds: 12);
  static const Duration defaultKeepAlive = Duration(seconds: 15);
  static const Duration defaultPingTimeout = Duration(seconds: 10);
  static const int maxConsecutivePingMisses = 2;
  static const List<Duration> retryBackoffs = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1200),
  ];

  final SshClientConnector _connector;
  final Duration timeout;
  final Duration keepAliveInterval;
  final Duration activePingTimeout;
  final bool enableActivePingTimer;
  final List<Duration> backoffs;

  final _entries = <String, _PoolEntry>{};
  final _connecting = <String, Future<_PoolEntry>>{};
  final _lostController = StreamController<String>.broadcast();

  SshConnectionPool({
    SshClientConnector? connector,
    this.timeout = defaultTimeout,
    this.keepAliveInterval = defaultKeepAlive,
    this.activePingTimeout = defaultPingTimeout,
    this.enableActivePingTimer = true,
    this.backoffs = retryBackoffs,
  }) : _connector = connector ?? defaultDartSshConnector;

  Stream<String> get onConnectionLost => _lostController.stream;

  int get activeConnectionCount => _entries.length;

  LatencySnapshot? latestLatency(HostProfile host) =>
      _entries[host.hostKey]?.latency;

  HostProfile? Function(String)? resolveJump;
  Future<AuthCredential> Function(HostProfile)? jumpCredential;

  List<HostProfile> route(HostProfile target) {
    final seen = {target.hostKey};
    final hops = <HostProfile>[];
    var key = target.jumpHostKey;
    while (key != null) {
      if (!seen.add(key) || hops.length >= 5) {
        throw StateError('Invalid jump chain');
      }
      final next = resolveJump?.call(key);
      if (next == null ||
          next.fingerprint.isEmpty ||
          next.transport != TransportKind.ssh) {
        throw StateError('Verified jump host required');
      }
      hops.add(next);
      key = next.jumpHostKey;
    }
    return hops;
  }

  Future<ManagedSshClient> _connect(
    HostProfile target,
    AuthCredential credential,
    Duration timeout,
    Duration keepAlive,
  ) async {
    final hops = route(target);
    if (hops.isEmpty) return _connector(target, credential, timeout, keepAlive);
    final jump = hops.first;
    final auth = await jumpCredential!(jump);
    if (resolveJump?.call(jump.hostKey) != jump) {
      throw StateError('Jump host changed');
    }
    final (client, _) = await acquire(jump, auth);
    if (client is! SshServiceProvider) {
      throw StateError('SSH forwarding unavailable');
    }
    final socket = await (client as SshServiceProvider).services
        .forwardLocal(target.host, target.port)
        .timeout(timeout);
    return authenticateSocket(socket, target, credential, timeout);
  }

  Future<void> verifyOnly(HostProfile host) async {
    final client = await _connect(
      host,
      const AuthCredential.none(),
      timeout,
      keepAliveInterval,
    );
    await client.close();
  }

  Future<(ManagedSshClient, LatencySnapshot)> acquire(
    HostProfile host,
    AuthCredential credential,
  ) async {
    final stamp = Object.hash(
      _credentialStamp(credential),
      Object.hashAll(route(host)),
    );
    final existing = _entries[host.hostKey];
    if (existing != null &&
        existing.host == host &&
        existing.credentialStamp == stamp &&
        !existing.client.isClosed) {
      final reused = LatencySnapshot(
        rttMs: existing.latency.rttMs,
        reusedConnection: true,
        measuredAt: DateTime.now(),
      );
      existing.latency = reused;
      return (existing.client, reused);
    }

    if (existing != null) {
      _entries.remove(host.hostKey);
      existing.stopHealthTimer();
      unawaited(existing.client.close());
    }

    final inflight = _connecting[host.hostKey];
    if (inflight != null) {
      final entry = await inflight;
      if (entry.host == host &&
          entry.credentialStamp == stamp &&
          !entry.client.isClosed) {
        return (entry.client, entry.latency);
      }
    }

    final future = _connectWithRetry(host, credential, stamp);
    _connecting[host.hostKey] = future;
    try {
      final entry = await future;
      return (entry.client, entry.latency);
    } finally {
      if (identical(_connecting[host.hostKey], future)) {
        _connecting.remove(host.hostKey);
      }
    }
  }

  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    for (var attempt = 0; attempt <= 1; attempt++) {
      final (client, snapshot) = await acquire(host, credential);
      final sw = Stopwatch()..start();
      try {
        final channel = await client.execute(command, timeout);
        sw.stop();
        final entry = _entries[host.hostKey];
        if (entry != null && identical(entry.client, client)) {
          entry.latency = LatencySnapshot(
            rttMs: sw.elapsedMilliseconds.clamp(1, 60000),
            reusedConnection: snapshot.reusedConnection,
            measuredAt: DateTime.now(),
          );
        }
        return channel;
      } catch (error) {
        if (attempt == 0 && _isRetryableStage(error)) {
          await evict(host.hostKey);
          continue;
        }
        if (error is LinkIssue) rethrow;
        throw const LinkIssue('agent');
      }
    }
    throw const LinkIssue('agent');
  }

  Future<PtyChannel> openShellPty(
    HostProfile host,
    AuthCredential credential, {
    required int cols,
    required int rows,
  }) async {
    for (var attempt = 0; attempt <= 1; attempt++) {
      final (client, _) = await acquire(host, credential);
      if (client is! PtyCapableSshClient) {
        throw const LinkIssue('unsupported');
      }
      try {
        return await (client as PtyCapableSshClient).openShell(
          cols,
          rows,
          timeout,
        );
      } catch (error) {
        if (attempt == 0 && _isRetryableStage(error)) {
          await evict(host.hostKey);
          continue;
        }
        if (error is LinkIssue) rethrow;
        throw const LinkIssue('network');
      }
    }
    throw const LinkIssue('network');
  }

  Future<LatencySnapshot?> ping(HostProfile host) async {
    final entry = _entries[host.hostKey];
    if (entry == null || entry.client.isClosed) return null;
    final sw = Stopwatch()..start();
    try {
      await entry.client.ping(const Duration(seconds: 5));
      sw.stop();
      final updated = LatencySnapshot(
        rttMs: sw.elapsedMilliseconds.clamp(1, 60000),
        reusedConnection: true,
        measuredAt: DateTime.now(),
      );
      entry.latency = updated;
      return updated;
    } catch (_) {
      if (entry.client.isClosed) {
        await evict(host.hostKey);
        return null;
      }
      return entry.latency;
    }
  }

  Future<void> probeAllNow({
    Duration limit = const Duration(seconds: 5),
  }) async {
    final entries = _entries.entries.toList();
    for (final kv in entries) {
      await _runActivePing(kv.key, kv.value, limit: limit);
    }
  }

  Future<void> _runActivePing(
    String hostKey,
    _PoolEntry entry, {
    Duration? limit,
  }) async {
    if (!identical(_entries[hostKey], entry)) return;
    if (entry.client.isClosed) {
      _handleUnexpectedDrop(hostKey, entry);
      return;
    }
    final sw = Stopwatch()..start();
    try {
      await entry.client.ping(limit ?? activePingTimeout);
      sw.stop();
      entry.consecutivePingMisses = 0;
      entry.latency = LatencySnapshot(
        rttMs: sw.elapsedMilliseconds.clamp(1, 60000),
        reusedConnection: true,
        measuredAt: DateTime.now(),
      );
    } catch (_) {
      entry.consecutivePingMisses++;
      if (entry.client.isClosed ||
          entry.consecutivePingMisses >= maxConsecutivePingMisses) {
        entry.stopHealthTimer();
        unawaited(entry.client.close());
        _handleUnexpectedDrop(hostKey, entry);
      }
    }
  }

  Future<void> evict(String hostKey) async {
    final entry = _entries.remove(hostKey);
    if (entry != null) {
      entry.stopHealthTimer();
      await entry.client.close();
    }
  }

  Future<void> closeAll() async {
    final entries = _entries.values.toList();
    _entries.clear();
    for (final entry in entries) {
      entry.stopHealthTimer();
      await entry.client.close();
    }
  }

  Future<void> dispose() async {
    await closeAll();
    await _lostController.close();
  }

  Future<_PoolEntry> _connectWithRetry(
    HostProfile host,
    AuthCredential credential,
    int stamp,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt <= backoffs.length; attempt++) {
      final sw = Stopwatch()..start();
      try {
        final client = await _connect(
          host,
          credential,
          timeout,
          keepAliveInterval,
        );
        sw.stop();
        final entry = _PoolEntry(
          host: host,
          credentialStamp: stamp,
          client: client,
          latency: LatencySnapshot(
            rttMs: sw.elapsedMilliseconds.clamp(1, 60000),
            reusedConnection: false,
            measuredAt: DateTime.now(),
          ),
        );
        _entries[host.hostKey] = entry;
        if (enableActivePingTimer && keepAliveInterval > Duration.zero) {
          entry.healthTimer = Timer.periodic(
            keepAliveInterval,
            (_) => unawaited(_runActivePing(host.hostKey, entry)),
          );
        }
        unawaited(
          client.done.then<void>(
            (_) => _handleUnexpectedDrop(host.hostKey, entry),
            onError: (Object _) => _handleUnexpectedDrop(host.hostKey, entry),
          ),
        );
        return entry;
      } catch (error) {
        lastError = error;
        if (!_isRetryableStage(error) || attempt == backoffs.length) {
          rethrow;
        }
        await Future<void>.delayed(backoffs[attempt]);
      }
    }
    if (lastError != null) {
      Error.throwWithStackTrace(lastError, StackTrace.current);
    }
    throw const LinkIssue('network');
  }

  void _handleUnexpectedDrop(String hostKey, _PoolEntry entry) {
    entry.stopHealthTimer();
    final current = _entries[hostKey];
    if (identical(current, entry)) {
      _entries.remove(hostKey);
      if (!_lostController.isClosed) {
        _lostController.add(hostKey);
      }
    }
  }

  bool _isRetryableStage(Object error) {
    if (error is LinkIssue) {
      return error.stage == 'network' || error.stage == 'closed';
    }
    return true;
  }

  int _credentialStamp(AuthCredential credential) => Object.hash(
    credential.method,
    credential.password,
    credential.privateKeyPem,
    credential.passphrase,
    credential.hasSecret,
  );
}
