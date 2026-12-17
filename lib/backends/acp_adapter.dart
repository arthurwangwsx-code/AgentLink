import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'agent_adapter.dart';

Stream<Map<String, dynamic>> acpFrames(Stream<Uint8List> packets) async* {
  final buffer = BytesBuilder(copy: false);
  await for (final packet in packets) {
    var start = 0;
    for (var i = 0; i <= packet.length; i++) {
      if (i < packet.length && packet[i] != 10) continue;
      if (buffer.length + i - start > 2 * 1024 * 1024) {
        throw const FormatException('oversized ACP frame');
      }
      if (i > start) buffer.add(Uint8List.sublistView(packet, start, i));
      if (i == packet.length) break;
      final value = jsonDecode(utf8.decode(buffer.takeBytes()));
      if (value is! Map<String, dynamic> || value['jsonrpc'] != '2.0') {
        throw const FormatException('invalid ACP frame');
      }
      yield value;
      start = i + 1;
    }
  }
  if (buffer.isNotEmpty) throw const FormatException('incomplete ACP frame');
}

class AcpSession implements AgentSession {
  static const int maxPromptBytes = 48000;
  static const int maxTurnOutputBytes = 1024 * 1024;

  final TransportChannel _channel;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  late final StreamSubscription<Map<String, dynamic>> _receive;
  late final StreamSubscription<Uint8List> _errors;
  var _next = 1;
  var _turnBytes = 0;
  String? _id;
  bool _closed = false;
  bool _truncated = false;
  void Function(String)? _delta;
  Future<Map<String, dynamic>>? _turn;

  AcpSession(this._channel) {
    _errors = _channel.stderr.listen((_) {}, onError: (Object _) {});
    _receive = acpFrames(_channel.stdout).listen(
      _message,
      onError: (Object _) => unawaited(close()),
      onDone: () => unawaited(close()),
    );
  }

  @override
  String? get remoteSessionId => _id;

  @override
  bool get isClosed => _closed;

  Future<void> start(String folder) async {
    final init = await _call('initialize', {
      'protocolVersion': 1,
      'clientCapabilities': {},
    });
    if (init['protocolVersion'] != 1) throw const LinkIssue('protocol');
    final result = await _call('session/new', {
      'cwd': folder,
      'mcpServers': [],
    });
    final id = result['sessionId'];
    if (id is! String || id.isEmpty || id.length > 1024) {
      throw const LinkIssue('protocol');
    }
    _id = id;
  }

  void _write(Map<String, dynamic> value) {
    if (_closed) throw const LinkIssue('closed');
    _channel.write(
      Uint8List.fromList(
        utf8.encode('${jsonEncode({'jsonrpc': '2.0', ...value})}\n'),
      ),
    );
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, dynamic> params, [
    Duration limit = const Duration(seconds: 18),
  ]) async {
    final number = _next++;
    final reply = Completer<Map<String, dynamic>>();
    _pending[number] = reply;
    try {
      _write({'method': method, 'id': number, 'params': params});
      return await reply.future.timeout(limit);
    } finally {
      _pending.remove(number);
    }
  }

  void _message(Map<String, dynamic> value) {
    try {
      if (value['method'] is String) {
        if (value.containsKey('id')) {
          _write(
            value['method'] == 'session/request_permission'
                ? {
                    'id': value['id'],
                    'result': {
                      'outcome': {'outcome': 'cancelled'},
                    },
                  }
                : {
                    'id': value['id'],
                    'error': {'code': -32601, 'message': 'Unsupported request'},
                  },
          );
        } else if (value['method'] == 'session/update') {
          final params = value['params'];
          if (params is! Map || params['sessionId'] != _id) return;
          final update = params['update'];
          if (update is! Map ||
              update['sessionUpdate'] != 'agent_message_chunk') {
            return;
          }
          final content = update['content'];
          if (content is! Map ||
              content['type'] != 'text' ||
              content['text'] is! String) {
            return;
          }
          final text = content['text'] as String;
          _turnBytes += utf8.encode(text).length;
          if (_turnBytes <= maxTurnOutputBytes) {
            _delta?.call(text);
          } else if (!_truncated) {
            _truncated = true;
            _delta?.call('\n[Output limit reached / 已达显示上限]');
          }
        }
        return;
      }
      final waiting = _pending[value['id']];
      if (waiting == null || waiting.isCompleted) return;
      final body = value['result'];
      if (body is Map<String, dynamic> && !value.containsKey('error')) {
        waiting.complete(body);
      } else {
        waiting.completeError(const LinkIssue('protocol'));
      }
    } catch (_) {
      unawaited(close());
    }
  }

  @override
  Future<String> send(
    String prompt,
    void Function(String text) onDelta, {
    void Function(String sessionId)? onSessionBound,
  }) async {
    if (_id == null ||
        _turn != null ||
        prompt.isEmpty ||
        utf8.encode(prompt).length > maxPromptBytes) {
      throw const LinkIssue('prompt');
    }
    if (_id != null) onSessionBound?.call(_id!);
    _delta = onDelta;
    _turnBytes = 0;
    _truncated = false;
    try {
      _turn = _call('session/prompt', {
        'sessionId': _id,
        'prompt': [
          {'type': 'text', 'text': prompt},
        ],
      }, const Duration(minutes: 5));
      return (await _turn!)['stopReason'] as String? ?? 'end_turn';
    } catch (_) {
      await close();
      rethrow;
    } finally {
      _turn = null;
      _delta = null;
    }
  }

  @override
  Future<bool> cancel() async {
    final active = _turn;
    if (active == null) return false;
    try {
      _write({
        'method': 'session/cancel',
        'params': {'sessionId': _id},
      });
      return (await active.timeout(const Duration(seconds: 8)))['stopReason'] ==
          'cancelled';
    } catch (_) {
      await close();
      return false;
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(const LinkIssue('closed'));
      }
    }
    _pending.clear();
    unawaited(_receive.cancel());
    unawaited(_errors.cancel());
    await _channel.close();
  }
}

class AcpAdapter implements AgentBackendAdapter {
  const AcpAdapter();

  @override
  BackendProtocol get protocol => BackendProtocol.acp;

  @override
  Future<AgentSession> open({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeSessionId,
  }) async {
    final cmd = agent.command;
    final TransportChannel channel;
    try {
      channel = await transport.openCommand(host, credential, cmd);
    } on LinkIssue {
      rethrow;
    } catch (_) {
      throw const LinkIssue('agent');
    }
    final session = AcpSession(channel);
    try {
      await session.start(agent.cwd);
      return session;
    } catch (_) {
      await session.close();
      throw const LinkIssue('agent');
    }
  }
}
