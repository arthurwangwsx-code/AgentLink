import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../chat_transport.dart';
import 'local_forwarder.dart';

class _ProxyTunnel implements TunnelStream {
  final TransportChannel channel;
  final StreamSubscription<Uint8List> errors;
  _ProxyTunnel(this.channel) : errors = channel.stderr.listen((_) {});
  @override
  Stream<Uint8List> get stream => channel.stdout;
  @override
  void write(Uint8List data) => channel.write(data);
  @override
  Future<void> close() async {
    await errors.cancel();
    await channel.close();
  }
}

/// Native `app-server proxy` carries raw WebSocket bytes, not JSONL. Keep its
/// upgrade/framing here so backends continue to use the existing JSONL channel.
class ProxyWebSocketChannel implements TransportChannel {
  final LocalPortForwarder _forwarder;
  final WebSocket _socket;
  final _out = StreamController<Uint8List>();
  final _done = Completer<void>();
  bool _closed = false;
  ProxyWebSocketChannel._(this._forwarder, this._socket) {
    _socket.listen(
      (message) {
        if (message is String && !_closed) {
          _out.add(Uint8List.fromList(utf8.encode('$message\n')));
        }
      },
      onError: (Object error) {
        if (!_closed) _out.addError(error);
        unawaited(close());
      },
      onDone: () => unawaited(close()),
    );
  }

  static Future<ProxyWebSocketChannel> connect(TransportChannel proxy) async {
    final tunnel = _ProxyTunnel(proxy);
    LocalPortForwarder? forwarder;
    var opened = false;
    try {
      forwarder = await LocalPortForwarder.bind(
        remotePort: 0,
        openRemote: () async {
          if (opened) throw StateError('proxy already attached');
          opened = true;
          return tunnel;
        },
      );
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${forwarder.localPort}',
      ).timeout(const Duration(seconds: 10));
      return ProxyWebSocketChannel._(forwarder, socket);
    } catch (_) {
      await forwarder?.close();
      await tunnel.close();
      rethrow;
    }
  }

  @override
  Stream<Uint8List> get stdout => _out.stream;
  @override
  Stream<Uint8List> get stderr => const Stream.empty();
  @override
  Future<void> get done => _done.future;
  @override
  int? get exitCode => _closed ? 0 : null;
  @override
  void write(Uint8List data) {
    if (_closed) throw StateError('closed proxy');
    for (final line in utf8.decode(data).split('\n')) {
      if (line.trim().isNotEmpty) _socket.add(line);
    }
  }

  @override
  Future<void> closeStdin() => close();
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _socket.close();
    await _forwarder.close();
    unawaited(_out.close());
    _done.complete();
  }
}
