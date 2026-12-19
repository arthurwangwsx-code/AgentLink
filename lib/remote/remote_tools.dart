import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

import '../state/connection_controller.dart';
import '../transport/ssh/ssh_transport.dart';
import '../transport/ssh/ssh_connection_pool.dart';

enum TunnelKind { local, remote, socks }

class TunnelSpec {
  final TunnelKind kind;
  final int port;
  final String target;
  final int destination;
  TunnelSpec(this.kind, this.port, this.target, this.destination) {
    if (port < 1 ||
        port > 65535 ||
        kind != TunnelKind.socks &&
            (target.trim().isEmpty || destination < 1 || destination > 65535)) {
      throw const FormatException('Invalid port or destination');
    }
  }
  String get label =>
      '${kind.name} 127.0.0.1:$port${kind == TunnelKind.socks ? "" : " → $target:$destination"}';
  Future<SSHPortForward> open(SSHClient client) => switch (kind) {
    TunnelKind.local => client.forwardLocalPort(
      target,
      destination,
      bindPort: port,
    ),
    TunnelKind.remote => client.forwardRemotePort(
      target,
      destination,
      bindHost: '127.0.0.1',
      bindPort: port,
    ),
    TunnelKind.socks => client.forwardDynamic(bindPort: port),
  };
}

class RemoteTools extends ChangeNotifier {
  final ConnectionController connection;
  RemoteTools(this.connection);
  bool closed = false;
  final running = <SSHPortForward, ({String host, TunnelSpec spec})>{};
  Future<SSHClient> _client(String key) async {
    final host = connection.resolveHost(key);
    if (closed || host == null || host.fingerprint.isEmpty) {
      throw StateError('Host unavailable');
    }
    final transport = connection.transports.resolve(host.transport);
    if (transport is! SshTransport) throw UnsupportedError('SSH required');
    final (managed, _) = await transport.pool.acquire(
      host,
      await connection.credentialForHost(host),
    );
    if (closed ||
        connection.resolveHost(key)?.fingerprint != host.fingerprint ||
        managed is! SshServiceProvider) {
      throw StateError('Connection changed');
    }
    return (managed as SshServiceProvider).services;
  }

  Future<void> start(String key, TunnelSpec spec) async {
    final client = await _client(key);
    final handle = await spec.open(client);
    if (closed || client.isClosed || connection.resolveHost(key) == null) {
      await handle.close();
      return;
    }
    running[handle] = (host: key, spec: spec);
    notifyListeners();
    void remove() {
      running.remove(handle);
      if (!closed) notifyListeners();
    }

    unawaited(
      handle.done.then((_) => remove(), onError: (Object _) => remove()),
    );
  }

  Future<T> files<T>(
    String key,
    Future<T> Function(SftpClient) operation,
  ) async {
    final sftp = await (await _client(key)).sftp();
    try {
      if (closed || connection.resolveHost(key) == null) {
        throw StateError('Connection changed');
      }
      return await operation(sftp);
    } finally {
      await sftp.close();
    }
  }

  @override
  void dispose() {
    closed = true;
    for (final handle in running.keys.toList()) {
      unawaited(handle.close());
    }
    super.dispose();
  }
}

String childPath(String dir, String name) {
  if (name.isEmpty ||
      name == '.' ||
      name == '..' ||
      name.contains('/') ||
      name.contains('\x00')) {
    throw const FormatException('Invalid filename');
  }
  return '${dir.endsWith("/") ? dir : "$dir/"}$name';
}

Future<void> uploadNew(
  SftpClient client,
  String path,
  Stream<List<int>> bytes,
  int size,
  void Function(int) progress,
) async {
  final file = await client.open(
    path,
    mode:
        SftpFileOpenMode.create |
        SftpFileOpenMode.exclusive |
        SftpFileOpenMode.write,
  );
  try {
    int offset = 0;
    await for (final chunk in bytes) {
      await file.writeBytes(Uint8List.fromList(chunk), offset: offset);
      offset += chunk.length;
      progress(offset);
    }
    if (offset != size || (await file.stat()).size != size) {
      throw StateError('Size mismatch');
    }
  } finally {
    await file.close();
  }
}
