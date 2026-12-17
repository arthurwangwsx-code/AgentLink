import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'agent_adapter.dart';
import 'codex_adapter.dart';

final RegExp _safeSessionId = RegExp(r'^[a-zA-Z0-9._:-]{1,128}$');

class ClaudeCodeSession implements AgentSession {
  static const int maxPromptBytes = 48000;
  static const int maxTurnOutputBytes = 1024 * 1024;
  static const Duration turnTimeout = Duration(minutes: 5);

  final ChatTransport _transport;
  final HostProfile _host;
  final AuthCredential _credential;
  final AgentProfile _agent;

  String? _sessionId;
  bool _closed = false;
  bool _cancelled = false;
  TransportChannel? _activeChannel;

  ClaudeCodeSession({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeSessionId,
  }) : this._(
         transport,
         host,
         credential,
         agent,
         resumeSessionId != null && _safeSessionId.hasMatch(resumeSessionId)
             ? resumeSessionId
             : null,
       );

  ClaudeCodeSession._(
    this._transport,
    this._host,
    this._credential,
    this._agent,
    this._sessionId,
  );

  @override
  String? get remoteSessionId => _sessionId;

  @override
  bool get isClosed => _closed;

  String buildTurnCommand() {
    final args = <String>[
      ..._agent.args,
      '-p',
      '--output-format',
      'stream-json',
      '--verbose',
      if (_sessionId != null) ...['--resume', _sessionId!],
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
    var streamedText = '';
    var hadError = false;

    void emit(String delta) {
      if (delta.isEmpty) return;
      streamedText += delta;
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
        final sid = event['session_id'];
        if (sid is String &&
            _safeSessionId.hasMatch(sid) &&
            sid != _sessionId) {
          _sessionId = sid;
          onSessionBound?.call(sid);
        }

        final type = event['type']?.toString() ?? '';
        if (type == 'stream_event') {
          final inner = event['event'];
          if (inner is Map) {
            final delta = inner['delta'];
            if (delta is Map &&
                delta['type'] == 'text_delta' &&
                delta['text'] is String) {
              emit(delta['text'] as String);
            }
          }
          continue;
        }

        if (type == 'assistant') {
          final text = _extractAssistantText(event);
          if (text != null && text.isNotEmpty) {
            if (text.startsWith(streamedText)) {
              emit(text.substring(streamedText.length));
            } else if (streamedText.isEmpty) {
              emit(text);
            }
          }
          continue;
        }

        if (type == 'result') {
          if (event['is_error'] == true) {
            hadError = true;
            continue;
          }
          final resultText = event['result'];
          if (resultText is String &&
              resultText.isNotEmpty &&
              streamedText.isEmpty) {
            emit(resultText);
          }
        }
      }

      await channel.done.timeout(const Duration(seconds: 5), onTimeout: () {});
      if (_cancelled) return 'cancelled';
      if (hadError) throw const LinkIssue('agent');
      final code = channel.exitCode;
      if (code != null && code != 0 && streamedText.isEmpty) {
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

  String? _extractAssistantText(Map<String, dynamic> event) {
    final message = event['message'];
    if (message is! Map) return null;
    final content = message['content'];
    if (content is String) return content;
    if (content is List) {
      final buf = StringBuffer();
      for (final block in content) {
        if (block is Map &&
            block['type'] == 'text' &&
            block['text'] is String) {
          buf.write(block['text'] as String);
        }
      }
      if (buf.isNotEmpty) return buf.toString();
    }
    return null;
  }
}

class ClaudeCodeAdapter implements AgentBackendAdapter {
  const ClaudeCodeAdapter();

  @override
  BackendProtocol get protocol => BackendProtocol.claudeStreamJson;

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
    return ClaudeCodeSession(
      transport: transport,
      host: host,
      credential: credential,
      agent: agent,
      resumeSessionId: resumeSessionId,
    );
  }
}
