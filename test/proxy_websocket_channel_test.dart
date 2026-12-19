import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/backends/codex_runtime.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/ssh/proxy_websocket_channel.dart';
import 'package:flutter_test/flutter_test.dart';

class SocketProxy implements TransportChannel {
  final Socket socket;
  final ended = Completer<void>();
  bool closed = false;
  SocketProxy(this.socket);
  @override
  Stream<Uint8List> get stdout => socket;
  @override
  Stream<Uint8List> get stderr => const Stream.empty();
  @override
  Future<void> get done => ended.future;
  @override
  int? get exitCode => closed ? 0 : null;
  @override
  void write(Uint8List bytes) => socket.add(bytes);
  @override
  Future<void> closeStdin() => close();
  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    socket.destroy();
    ended.complete();
  }
}

class CommandTransport implements ChatTransport {
  final TransportChannel channel;
  String? command;
  CommandTransport(this.channel);
  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    this.command = command;
    return channel;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  HttpOverrides? previous;
  setUp(() {
    previous = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDown(() {
    HttpOverrides.global = previous;
  });

  test('native provider upgrades raw proxy bytes and transports Unicode JSON both ways', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final frames = <Map<String, dynamic>>[];
    WebSocket? upstream;
    server.listen((request) async {
      upstream = await WebSocketTransformer.upgrade(request);
      upstream!.listen((text) {
        final frame = jsonDecode(text as String) as Map<String, dynamic>;
        frames.add(frame);
        upstream!.add(
          jsonEncode({
            'id': frame['id'],
            'result': {'text': '恢复✓'},
          }),
        );
      });
    });
    final proxy = SocketProxy(await Socket.connect('127.0.0.1', server.port));
    final transport = CommandTransport(proxy);
    final channel = await const NativeCodexRuntimeProvider().connect(
      transport,
      const HostProfile('synthetic', 22, 'qa', 'pin'),
      const AuthCredential.password('synthetic'),
      const AgentProfile(
        'Codex',
        'codex',
        '/tmp',
        [],
        BackendProtocol.codexJsonl,
      ),
    );
    final response = jsonlObjects(channel.stdout).first;
    channel.write(
      Uint8List.fromList(
        utf8.encode('{"id":1,"method":"initialize","params":{"text":"中文"}}\n'),
      ),
    );
    expect((await response)['result'], {'text': '恢复✓'});
    expect(frames.single['params'], {'text': '中文'});
    expect(transport.command, contains("'app-server' 'proxy'"));
    await channel.close();
    await channel.close();
    await channel.done;
    expect(proxy.closed, isTrue);
    expect(frames.map((f) => f['method']), ['initialize']);
    await upstream?.close();
    await server.close(force: true);
  });

  test(
    'failed WebSocket upgrade cleans up its proxy without a second connection',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      server.listen((request) {
        requests++;
        request.response.statusCode = 400;
        unawaited(request.response.close());
      });
      final proxy = SocketProxy(await Socket.connect('127.0.0.1', server.port));
      await expectLater(
        ProxyWebSocketChannel.connect(proxy),
        throwsA(anything),
      );
      expect(proxy.closed, isTrue);
      expect(requests, 1);
      await server.close(force: true);
    },
  );
}
