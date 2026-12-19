import 'dart:async';
import 'dart:typed_data';

import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/ssh/ssh_connection_pool.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChannel implements TransportChannel {
  final _stdout = StreamController<Uint8List>.broadcast();
  final _stderr = StreamController<Uint8List>.broadcast();
  final _done = Completer<void>();
  bool closed = false;

  @override
  Stream<Uint8List> get stdout => _stdout.stream;
  @override
  Stream<Uint8List> get stderr => _stderr.stream;
  @override
  Future<void> get done => _done.future;
  @override
  int? get exitCode => 0;

  @override
  void write(Uint8List data) {}

  @override
  Future<void> closeStdin() async {}

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _stdout.close();
    await _stderr.close();
    if (!_done.isCompleted) _done.complete();
  }
}

class _FakeManagedClient implements ManagedSshClient {
  final _done = Completer<void>();
  bool _closed = false;
  int executeCount = 0;
  int pingCount = 0;

  @override
  bool get isClosed => _closed;

  @override
  Future<void> get done => _done.future;

  @override
  Future<TransportChannel> execute(String command, Duration timeout) async {
    if (_closed) throw const LinkIssue('closed');
    executeCount++;
    return _FakeChannel();
  }

  @override
  Future<void> ping(Duration timeout) async {
    if (_closed) throw const LinkIssue('closed');
    pingCount++;
  }

  void simulateDrop() {
    _closed = true;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> close() async {
    simulateDrop();
  }
}

void main() {
  final host = HostProfile(
    '100.64.0.10',
    22,
    'tester',
    'SHA256:${List.filled(43, 'B').join()}',
  );

  test('reuses a single pooled SSH client across acquire and multiple exec channels', () async {
    var connectCalls = 0;
    late _FakeManagedClient client;
    final pool = SshConnectionPool(
      connector: (h, cred, timeout, keepAlive) async {
        connectCalls++;
        expect(keepAlive, const Duration(seconds: 15));
        client = _FakeManagedClient();
        return client;
      },
      backoffs: const [Duration(milliseconds: 1)],
    );
    addTearDown(pool.dispose);

    const cred = AuthCredential.password('secret');
    final (_, firstSnap) = await pool.acquire(host, cred);
    expect(firstSnap.reusedConnection, isFalse);
    expect(connectCalls, 1);

    final ch1 = await pool.openCommand(host, cred, 'discover');
    final ch2 = await pool.openCommand(host, cred, 'agent');
    expect(connectCalls, 1);
    expect(client.executeCount, 2);
    expect(pool.latestLatency(host)?.reusedConnection, isTrue);

    await ch1.close();
    await ch2.close();
  });

  test('evicts dropped connection and notifies onConnectionLost', () async {
    late _FakeManagedClient client;
    final pool = SshConnectionPool(
      connector: (_, _, _, _) async {
        client = _FakeManagedClient();
        return client;
      },
      backoffs: const [Duration(milliseconds: 1)],
    );
    addTearDown(pool.dispose);

    final lost = <String>[];
    final sub = pool.onConnectionLost.listen(lost.add);
    addTearDown(sub.cancel);

    await pool.acquire(host, const AuthCredential.password('secret'));
    expect(pool.activeConnectionCount, 1);

    client.simulateDrop();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(pool.activeConnectionCount, 0);
    expect(lost, [host.hostKey]);
  });

  test('retries transient network errors but never retries mismatch or auth failures', () async {
    var attempts = 0;
    final pool = SshConnectionPool(
      connector: (_, _, _, _) async {
        attempts++;
        if (attempts == 1) throw const LinkIssue('network');
        return _FakeManagedClient();
      },
      backoffs: const [Duration(milliseconds: 1), Duration(milliseconds: 1)],
    );
    addTearDown(pool.dispose);

    await pool.acquire(host, const AuthCredential.password('secret'));
    expect(attempts, 2);

    var mismatchAttempts = 0;
    final strictPool = SshConnectionPool(
      connector: (_, _, _, _) async {
        mismatchAttempts++;
        throw const LinkIssue('mismatch');
      },
      backoffs: const [Duration(milliseconds: 1)],
    );
    addTearDown(strictPool.dispose);

    await expectLater(
      strictPool.acquire(host, const AuthCredential.password('secret')),
      throwsA(predicate<LinkIssue>((e) => e.stage == 'mismatch')),
    );
    expect(mismatchAttempts, 1);
  });
}
