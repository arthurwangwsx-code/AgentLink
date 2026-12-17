import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/acp_adapter.dart';
import 'package:agent_chat_flutter/backends/claude_code_adapter.dart';
import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedChannel implements TransportChannel {
  final _stdout = StreamController<Uint8List>();
  final _stderr = StreamController<Uint8List>();
  final _done = Completer<void>();
  final List<String> writtenLines = [];
  final void Function(String line, _ScriptedChannel self)? onLine;
  final void Function(_ScriptedChannel self)? onStdinClosed;
  int? _exitCode;
  bool closed = false;
  final _buffer = StringBuffer();

  _ScriptedChannel({this.onLine, this.onStdinClosed, int? exitCode = 0}) {
    _exitCode = exitCode;
  }

  @override
  Stream<Uint8List> get stdout => _stdout.stream;
  @override
  Stream<Uint8List> get stderr => _stderr.stream;
  @override
  Future<void> get done => _done.future;
  @override
  int? get exitCode => _exitCode;

  void emitStdout(String text) {
    if (!closed && !_stdout.isClosed) {
      _stdout.add(Uint8List.fromList(utf8.encode(text)));
    }
  }

  void finish([int code = 0]) {
    _exitCode = code;
    unawaited(close());
  }

  @override
  void write(Uint8List data) {
    _buffer.write(utf8.decode(data));
    final raw = _buffer.toString();
    final parts = raw.split('\n');
    _buffer.clear();
    _buffer.write(parts.removeLast());
    for (final line in parts) {
      writtenLines.add(line);
      onLine?.call(line, this);
    }
  }

  @override
  Future<void> closeStdin() async {
    onStdinClosed?.call(this);
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _stdout.close();
    await _stderr.close();
    if (!_done.isCompleted) _done.complete();
  }
}

class _MockTransport implements ChatTransport {
  final List<String> commands = [];
  final _ScriptedChannel Function(String command) handler;
  final _lost = StreamController<String>.broadcast();

  _MockTransport(this.handler);

  @override
  TransportKind get kind => TransportKind.ssh;
  @override
  Stream<String> get onConnectionLost => _lost.stream;

  @override
  Future<void> verifyHost(HostProfile host) async {}

  @override
  Future<LatencySnapshot> ensureConnected(
    HostProfile host,
    AuthCredential credential,
  ) async => LatencySnapshot(
    rttMs: 18,
    reusedConnection: false,
    measuredAt: DateTime.now(),
  );

  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    commands.add(command);
    return handler(command);
  }

  @override
  Future<LatencySnapshot?> ping(HostProfile host) async => null;

  @override
  Future<void> probeAllNow() async {}

  @override
  LatencySnapshot? latestLatency(HostProfile host) => LatencySnapshot(
    rttMs: 18,
    reusedConnection: true,
    measuredAt: DateTime.now(),
  );

  @override
  Future<void> disconnect(String hostKey) async {}

  @override
  Future<void> disconnectAll() async {}
}

void main() {
  final host = HostProfile(
    '192.0.2.150',
    22,
    'tester',
    'SHA256:${List.filled(43, 'C').join()}',
  );
  const cred = AuthCredential.password('pw');

  test('AcpAdapter completes handshake, streams chunks, and cancels permission requests', () async {
    late _ScriptedChannel ch;
    final transport = _MockTransport((cmd) {
      ch = _ScriptedChannel(
        onLine: (line, self) {
          final msg = jsonDecode(line) as Map<String, dynamic>;
          final method = msg['method'];
          if (method == 'initialize') {
            self.emitStdout(
              '${jsonEncode({'jsonrpc': '2.0', 'id': msg['id'], 'result': {'protocolVersion': 1}})}\n',
            );
          } else if (method == 'session/new') {
            self.emitStdout(
              '${jsonEncode({'jsonrpc': '2.0', 'id': msg['id'], 'result': {'sessionId': 's-1'}})}\n',
            );
          } else if (method == 'session/prompt') {
            self.emitStdout(
              '${jsonEncode({'jsonrpc': '2.0', 'id': 99, 'method': 'session/request_permission', 'params': {}})}\n',
            );
            self.emitStdout(
              '${jsonEncode({'jsonrpc': '2.0', 'method': 'session/update', 'params': {'sessionId': 's-1', 'update': {'sessionUpdate': 'agent_message_chunk', 'content': {'type': 'text', 'text': 'Hello ACP'}}}})}\n',
            );
            self.emitStdout(
              '${jsonEncode({'jsonrpc': '2.0', 'id': msg['id'], 'result': {'stopReason': 'end_turn'}})}\n',
            );
          }
        },
      );
      return ch;
    });

    final session = await const AcpAdapter().open(
      transport: transport,
      host: host,
      credential: cred,
      agent: const AgentProfile('Antigravity', '/bin/agy', '/work'),
    );

    final chunks = <String>[];
    final stop = await session.send('hi', chunks.add);
    expect(stop, 'end_turn');
    expect(chunks.join(), 'Hello ACP');
    expect(
      ch.writtenLines.any((l) => l.contains('"id":99') && l.contains('"cancelled"')),
      isTrue,
    );
    await session.close();
  });

  test('CodexAdapter binds thread_id on turn 1 and resumes on turn 2 via stdin', () async {
    var turn = 0;
    final transport = _MockTransport((cmd) {
      turn++;
      return _ScriptedChannel(
        onStdinClosed: (self) {
          if (turn == 1) {
            self.emitStdout('{"type":"thread.started","thread_id":"thr_abc123"}\n');
            self.emitStdout(
              '{"type":"item.updated","item":{"type":"agent_message","text":"Hel"}}\n',
            );
            self.emitStdout(
              '{"type":"item.completed","item":{"type":"agent_message","text":"Hello Codex"}}\n',
            );
          } else {
            self.emitStdout(
              '{"type":"item.completed","item":{"type":"agent_message","text":"Resumed!"}}\n',
            );
          }
          self.finish(0);
        },
      );
    });

    final session = await const CodexAdapter(preferAppServer: false).open(
      transport: transport,
      host: host,
      credential: cred,
      agent: const AgentProfile(
        'Codex',
        '/usr/local/bin/codex',
        '/work',
        [],
        BackendProtocol.codexJsonl,
      ),
    );

    final bound = <String>[];
    final out1 = StringBuffer();
    await session.send('first', out1.write, onSessionBound: bound.add);
    expect(out1.toString(), 'Hello Codex');
    expect(bound, ['thr_abc123']);
    expect(transport.commands[0], contains("'exec' '--json'"));

    final out2 = StringBuffer();
    await session.send('second', out2.write);
    expect(out2.toString(), 'Resumed!');
    expect(transport.commands[1], contains("'exec' 'resume' 'thr_abc123' '--json'"));
    await session.close();
  });

  test('ClaudeCodeAdapter streams text_delta, resumes session_id, and normalizes errors', () async {
    var turn = 0;
    final transport = _MockTransport((cmd) {
      turn++;
      return _ScriptedChannel(
        onStdinClosed: (self) {
          if (turn == 1) {
            self.emitStdout('{"type":"system","session_id":"cld_99"}\n');
            self.emitStdout(
              '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"Hi "}}}\n',
            );
            self.emitStdout(
              '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"Claude"}}}\n',
            );
            self.emitStdout(
              '{"type":"assistant","message":{"content":[{"type":"text","text":"Hi Claude"}]}}\n',
            );
            self.finish(0);
          } else if (turn == 2) {
            self.emitStdout('{"type":"result","is_error":true,"result":"auth failed"}\n');
            self.finish(1);
          }
        },
      );
    });

    final session = await const ClaudeCodeAdapter().open(
      transport: transport,
      host: host,
      credential: cred,
      agent: const AgentProfile(
        'Claude Code',
        '/usr/local/bin/claude',
        '/work',
        [],
        BackendProtocol.claudeStreamJson,
      ),
    );

    final out = StringBuffer();
    await session.send('hello', out.write);
    expect(out.toString(), 'Hi Claude');
    expect(session.remoteSessionId, 'cld_99');

    await expectLater(
      session.send('next', (_) {}),
      throwsA(predicate<LinkIssue>((e) => e.stage == 'agent')),
    );
    expect(transport.commands[1], contains("'--resume' 'cld_99'"));
    await session.close();
  });
}
