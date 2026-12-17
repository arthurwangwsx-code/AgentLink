import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

abstract interface class TunnelStream {
  Stream<Uint8List> get stream;
  void write(Uint8List data);
  Future<void> close();
}

typedef RemoteTunnelOpener = Future<TunnelStream> Function();

/// Local loopback TCP forwarder (`127.0.0.1:<ephemeral>`) piped to a remote
/// host service over SSH. Survives individual SSH reconnects without changing
/// the local port bound for in-app preview or HTTP clients.
class LocalPortForwarder {
  final ServerSocket _server;
  final RemoteTunnelOpener _openRemote;
  final String label;
  final int remotePort;

  final Set<Socket> _sockets = {};
  final Set<TunnelStream> _tunnels = {};
  bool _closed = false;

  LocalPortForwarder._(
    this._server,
    this._openRemote, {
    required this.remotePort,
    required this.label,
  });

  static Future<LocalPortForwarder> bind({
    required int remotePort,
    required RemoteTunnelOpener openRemote,
    String label = '',
  }) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final forwarder = LocalPortForwarder._(
      server,
      openRemote,
      remotePort: remotePort,
      label: label.isNotEmpty ? label : 'localhost:$remotePort',
    );
    server.listen(forwarder._accept, onError: (_) {});
    return forwarder;
  }

  int get localPort => _server.port;

  String get localUrl => 'http://127.0.0.1:$localPort';

  int get activeConnections => _sockets.length;

  bool get isClosed => _closed;

  Future<void> _accept(Socket socket) async {
    if (_closed) {
      socket.destroy();
      return;
    }
    socket.setOption(SocketOption.tcpNoDelay, true);
    _sockets.add(socket);

    TunnelStream tunnel;
    try {
      tunnel = await _openRemote();
    } catch (_) {
      _sockets.remove(socket);
      socket.destroy();
      return;
    }
    if (_closed) {
      _sockets.remove(socket);
      socket.destroy();
      unawaited(tunnel.close());
      return;
    }
    _tunnels.add(tunnel);

    void cleanup() {
      _sockets.remove(socket);
      _tunnels.remove(tunnel);
      try {
        socket.destroy();
      } catch (_) {}
      unawaited(tunnel.close());
    }

    socket.listen(
      (data) {
        try {
          tunnel.write(data);
        } catch (_) {
          cleanup();
        }
      },
      onDone: cleanup,
      onError: (_) => cleanup(),
      cancelOnError: true,
    );

    tunnel.stream.listen(
      (data) {
        try {
          socket.add(data);
        } catch (_) {
          cleanup();
        }
      },
      onDone: cleanup,
      onError: (_) => cleanup(),
      cancelOnError: true,
    );
  }

  void dropActiveConnections() {
    for (final s in _sockets.toList()) {
      try {
        s.destroy();
      } catch (_) {}
    }
    _sockets.clear();
    for (final t in _tunnels.toList()) {
      unawaited(t.close());
    }
    _tunnels.clear();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    dropActiveConnections();
    await _server.close();
  }
}
