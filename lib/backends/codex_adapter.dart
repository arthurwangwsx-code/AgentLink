import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'agent_adapter.dart';

final RegExp _safeRemoteId = RegExp(r'^[a-zA-Z0-9._:-]{1,128}$');

/// Streams newline-delimited JSON objects up to 2MB per line, tolerating
/// arbitrary UTF-8 chunk boundaries.
Stream<Map<String, dynamic>> jsonlObjects(Stream<Uint8List> packets) async* {
  final buffer = BytesBuilder(copy: false);
  await for (final packet in packets) {
    var start = 0;
    for (var i = 0; i <= packet.length; i++) {
      if (i < packet.length && packet[i] != 10) continue;
      if (buffer.length + i - start > 2 * 1024 * 1024) {
        throw const FormatException('oversized JSONL frame');
      }
      if (i > start) buffer.add(Uint8List.sublistView(packet, start, i));
      if (i == packet.length) break;
      final line = utf8.decode(buffer.takeBytes(), allowMalformed: true).trim();
      start = i + 1;
      if (line.isEmpty || !line.startsWith('{')) continue;
      final decoded = jsonDecode(line);
      if (decoded is Map<String, dynamic>) {
        yield decoded;
      }
    }
  }
  if (buffer.isNotEmpty) {
    final trailing = utf8.decode(buffer.takeBytes(), allowMalformed: true).trim();
    if (trailing.startsWith('{')) {
      final decoded = jsonDecode(trailing);
      if (decoded is Map<String, dynamic>) {
        yield decoded;
      }
    }
  }
}

class CodexSession implements AgentSession {
  static const int maxPromptBytes = 48000;
  static const int maxTurnOutputBytes = 1024 * 1024;
  static const Duration turnTimeout = Duration(minutes: 5);

  final ChatTransport _transport;
  final HostProfile _host;
  final AuthCredential _credential;
  final AgentProfile _agent;

  String? _threadId;
  bool _closed = false;
  bool _cancelled = false;
  TransportChannel? _activeChannel;

  CodexSession({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeThreadId,
  }) : this._(
         transport,
         host,
         credential,
         agent,
         resumeThreadId != null && _safeRemoteId.hasMatch(resumeThreadId)
             ? resumeThreadId
             : null,
       );

  CodexSession._(
    this._transport,
    this._host,
    this._credential,
    this._agent,
    this._threadId,
  );

  @override
  String? get remoteSessionId => _threadId;

  @override
  bool get isClosed => _closed;

  String buildTurnCommand() {
    final extra = _agent.args;
    final args = <String>[
      ...extra,
      'exec',
      if (_threadId != null) ...['resume', _threadId!],
      '--json',
      '--skip-git-repo-check',
      '-',
    ];
    return buildExecCommand(_agent.cwd, _agent.executable, args);
  }

  @override
  Future<String> send(
    String prompt,
    void Function(String text) onDelta, {
    void Function(String sessionId)? onSessionBound,
  }) async {
    if (_closed ||
        _activeChannel != null ||
        prompt.isEmpty ||
        utf8.encode(prompt).length > maxPromptBytes) {
      throw const LinkIssue('prompt');
    }

    _cancelled = false;
    final command = buildTurnCommand();
    final channel = await _transport.openCommand(_host, _credential, command);
    _activeChannel = channel;
    final stderrSub = channel.stderr.listen((_) {}, onError: (Object _) {});

    var emittedBytes = 0;
    var truncated = false;
    var cumulativeItemText = '';
    var emittedAny = false;
    String? failureMessage;

    void emit(String delta) {
      if (delta.isEmpty) return;
      emittedAny = true;
      emittedBytes += utf8.encode(delta).length;
      if (emittedBytes <= maxTurnOutputBytes) {
        onDelta(delta);
      } else if (!truncated) {
        truncated = true;
        onDelta('\n[Output limit reached / 已达显示上限]');
      }
    }

    try {
      channel.write(Uint8List.fromList(utf8.encode('$prompt\n')));
      await channel.closeStdin();

      await for (final event in jsonlObjects(channel.stdout).timeout(turnTimeout)) {
        final foundId = _extractThreadId(event);
        if (foundId != null &&
            _safeRemoteId.hasMatch(foundId) &&
            foundId != _threadId) {
          _threadId = foundId;
          onSessionBound?.call(foundId);
        }

        final type = event['type']?.toString() ?? '';
        if (type == 'turn.failed' || type == 'error') {
          failureMessage = _extractErrorMessage(event) ?? 'codex_error';
          continue;
        }

        final directDelta = _extractDelta(event, type);
        if (directDelta != null && directDelta.isNotEmpty) {
          cumulativeItemText += directDelta;
          emit(directDelta);
          continue;
        }

        final snapshotText = _extractAgentMessageSnapshot(event, type);
        if (snapshotText != null && snapshotText.isNotEmpty) {
          if (snapshotText.startsWith(cumulativeItemText)) {
            final diff = snapshotText.substring(cumulativeItemText.length);
            cumulativeItemText = snapshotText;
            emit(diff);
          } else if (!emittedAny) {
            cumulativeItemText = snapshotText;
            emit(snapshotText);
          } else if (type == 'item.completed' &&
              snapshotText != cumulativeItemText) {
            cumulativeItemText = snapshotText;
            emit('\n$snapshotText');
          }
        }
      }

      await channel.done.timeout(const Duration(seconds: 5), onTimeout: () {});
      if (_cancelled) return 'cancelled';
      if (failureMessage != null) throw const LinkIssue('agent');
      final code = channel.exitCode;
      if (code != null && code != 0 && !emittedAny) {
        throw const LinkIssue('agent');
      }
      return 'end_turn';
    } on LinkIssue {
      rethrow;
    } catch (_) {
      if (_cancelled) return 'cancelled';
      throw const LinkIssue('agent');
    } finally {
      await stderrSub.cancel();
      _activeChannel = null;
      await channel.close();
    }
  }

  @override
  Future<bool> cancel() async {
    final active = _activeChannel;
    if (active == null) return false;
    _cancelled = true;
    await active.close();
    return true;
  }

  @override
  Future<void> close() async {
    _closed = true;
    final active = _activeChannel;
    _activeChannel = null;
    if (active != null) {
      await active.close();
    }
  }

  String? _extractThreadId(Map<String, dynamic> event) {
    final direct =
        event['thread_id'] ?? event['threadId'] ?? event['session_id'];
    if (direct is String && direct.isNotEmpty) return direct;
    final thread = event['thread'];
    if (thread is Map && thread['id'] is String) return thread['id'] as String;
    return null;
  }

  String? _extractErrorMessage(Map<String, dynamic> event) {
    final msg = event['message'];
    if (msg is String && msg.isNotEmpty) return msg;
    final err = event['error'];
    if (err is Map && err['message'] is String) return err['message'] as String;
    return null;
  }

  String? _extractDelta(Map<String, dynamic> event, String type) {
    if (type == 'response.output_text.delta' && event['delta'] is String) {
      return event['delta'] as String;
    }
    if (type == 'item.delta' || type == 'agent_message.delta') {
      final delta = event['delta'];
      if (delta is String) return delta;
      if (delta is Map && delta['text'] is String) return delta['text'] as String;
    }
    return null;
  }

  String? _extractAgentMessageSnapshot(
    Map<String, dynamic> event,
    String type,
  ) {
    if (type != 'item.updated' &&
        type != 'item.completed' &&
        type != 'item.started') {
      return null;
    }
    final item = event['item'];
    if (item is! Map) return null;
    final itemType = item['type']?.toString() ?? '';
    if (itemType != 'agent_message' && itemType != 'message') return null;
    if (item['text'] is String) return item['text'] as String;
    final content = item['content'];
    if (content is List) {
      final buf = StringBuffer();
      for (final block in content) {
        if (block is Map && block['text'] is String) {
          buf.write(block['text'] as String);
        }
      }
      if (buf.isNotEmpty) return buf.toString();
    }
    return null;
  }
}

class CodexAdapter implements AgentBackendAdapter {
  const CodexAdapter();

  @override
  BackendProtocol get protocol => BackendProtocol.codexJsonl;

  @override
  Future<AgentSession> open({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeSessionId,
  }) async {
    agent.validatePaths();
    await transport.ensureConnected(host, credential);
    return CodexSession(
      transport: transport,
      host: host,
      credential: credential,
      agent: agent,
      resumeThreadId: resumeSessionId,
    );
  }
}
