import '../domain/quota_models.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/host_profile.dart';
import '../domain/stream_events.dart';
import '../transport/chat_transport.dart';
import 'agent_adapter.dart';
import 'codex_adapter.dart';

final RegExp _safeSessionId = RegExp(r'^[a-zA-Z0-9._:-]{1,128}$');

const List<EffortOption> kClaudeDefaultEfforts = [
  EffortOption(id: 'low', label: 'Low'),
  EffortOption(id: 'medium', label: 'Medium'),
  EffortOption(id: 'high', label: 'High'),
  EffortOption(id: 'max', label: 'Max'),
];

const List<ModeOption> kClaudeDefaultModes = [
  ModeOption(id: 'default', label: 'Default'),
  ModeOption(id: 'acceptEdits', label: 'Accept edits'),
  ModeOption(id: 'plan', label: 'Plan'),
];

class ClaudeCodeSession extends AgentSession {
  static const int maxPromptBytes = 48000;
  static const int maxTurnOutputBytes = 1024 * 1024;
  static const Duration turnTimeout = Duration(minutes: 5);

  final ChatTransport _transport;
  final HostProfile _host;
  final AuthCredential _credential;
  final AgentProfile _agent;
  final _events = StreamController<AgentStreamEvent>.broadcast();

  String? _sessionId;
  bool _closed = false;
  bool _cancelled = false;
  TransportChannel? _activeChannel;

  AgentCapabilities _capabilities = const AgentCapabilities(
    efforts: kClaudeDefaultEfforts,
    modes: kClaudeDefaultModes,
    currentModeId: 'default',
    images: ImageCapabilities(
      supported: true,
      maxImageBytes: 5 * 1024 * 1024,
      maxMessageImageBytes: 20 * 1024 * 1024,
      maxImagesPerMessage: 8,
      maxDimension: 2000,
    ),
    supportsPlanMode: true,
    runtimeFlavor: 'claude-stream-json',
  );

  ClaudeCodeSession({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeSessionId,
    BackendDefaults? defaults,
  }) : this._(
         transport,
         host,
         credential,
         agent,
         resumeSessionId != null && _safeSessionId.hasMatch(resumeSessionId)
             ? resumeSessionId
             : null,
         defaults,
       );

  ClaudeCodeSession._(
    this._transport,
    this._host,
    this._credential,
    this._agent,
    this._sessionId,
    BackendDefaults? defaults,
  ) {
    if (defaults != null) {
      _capabilities = _capabilities.copyWith(
        currentModelId: defaults.modelId,
        currentEffortId: defaults.effortId,
        currentModeId: defaults.modeId ?? 'default',
      );
    }
  }

  @override
  String? get remoteSessionId => _sessionId;

  @override
  bool get isClosed => _closed;

  @override
  AgentCapabilities get capabilities => _capabilities;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  @override
  Future<AgentCapabilities> setModel(String modelId) async {
    _capabilities = _capabilities.copyWith(currentModelId: modelId);
    if (!_events.isClosed) _events.add(CapabilitiesChangedEvent(_capabilities));
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setEffort(String? effortId) async {
    _capabilities = _capabilities.copyWith(
      currentEffortId: effortId,
      clearEffort: effortId == null,
    );
    if (!_events.isClosed) _events.add(CapabilitiesChangedEvent(_capabilities));
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setMode(String modeId) async {
    _capabilities = _capabilities.copyWith(currentModeId: modeId);
    if (!_events.isClosed) _events.add(CapabilitiesChangedEvent(_capabilities));
    return _capabilities;
  }

  String buildTurnCommand({bool streamJsonInput = false}) {
    final model = _capabilities.currentModelId;
    final effort = _capabilities.currentEffortId;
    final mode = _capabilities.currentModeId;
    final baseArgs = normalizeProtocolArgs(
      BackendProtocol.claudeStreamJson,
      _agent.args,
    );
    final args = <String>[
      ...baseArgs,
      '-p',
      if (streamJsonInput) ...['--input-format', 'stream-json'],
      '--output-format',
      'stream-json',
      '--verbose',
      if (model != null && model.isNotEmpty) ...['--model', model],
      if (effort != null && effort.isNotEmpty) ...['--effort', effort],
      if (mode != null && mode.isNotEmpty && mode != 'default') ...[
        '--permission-mode',
        mode,
      ],
      if (_sessionId != null) ...['--resume', _sessionId!],
    ];
    return buildAgentExecCommand(
      cwd: _agent.cwd,
      executable: _agent.executable,
      args: args,
      extraPath: _host.extraPath,
      envVars: {..._host.envVars, ..._agent.envVars},
    );
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    final prompt = input.promptTextWithFileRefs;
    final useJsonInput = input.inlineImages.isNotEmpty;
    if (_closed ||
        _activeChannel != null ||
        (prompt.isEmpty && input.inlineImages.isEmpty) ||
        utf8.encode(prompt).length > maxPromptBytes) {
      throw const LinkIssue('prompt');
    }

    _cancelled = false;
    final command = buildTurnCommand(streamJsonInput: useJsonInput);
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
        onDelta?.call(delta);
        if (!_events.isClosed) _events.add(TextDeltaEvent(delta));
      } else if (!truncated) {
        truncated = true;
        const notice = '\n[Output limit reached / 已达显示上限]';
        onDelta?.call(notice);
        if (!_events.isClosed) _events.add(const TextDeltaEvent(notice));
      }
    }

    try {
      if (useJsonInput) {
        final content = <Map<String, dynamic>>[
          if (prompt.isNotEmpty) {'type': 'text', 'text': prompt},
          for (final img in input.inlineImages)
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': img.mimeType,
                'data': img.base64Data,
              },
            },
        ];
        final frame = jsonEncode({
          'type': 'user',
          'message': {'role': 'user', 'content': content},
        });
        channel.write(Uint8List.fromList(utf8.encode('$frame\n')));
      } else {
        channel.write(Uint8List.fromList(utf8.encode('$prompt\n')));
      }
      await channel.closeStdin();

      await for (final event in jsonlObjects(
        channel.stdout,
      ).timeout(turnTimeout)) {
        final sid = event['session_id'];
        if (sid is String &&
            _safeSessionId.hasMatch(sid) &&
            sid != _sessionId) {
          _sessionId = sid;
          onSessionBound?.call(sid);
          if (!_events.isClosed) _events.add(SessionBoundEvent(sid));
        }

        final type = event['type']?.toString() ?? '';
        if (type == 'system') {
          _ingestSystemInit(event);
          continue;
        }

        if (type == 'stream_event') {
          final inner = event['event'];
          if (inner is Map) {
            final delta = inner['delta'];
            if (delta is Map) {
              if (delta['type'] == 'text_delta' && delta['text'] is String) {
                emit(delta['text'] as String);
              } else if (delta['type'] == 'thinking_delta' &&
                  delta['thinking'] is String) {
                if (!_events.isClosed) {
                  _events.add(ThinkingDeltaEvent(delta['thinking'] as String));
                }
              }
            }
          }
          continue;
        }

        if (type == 'assistant') {
          _emitAssistantBlocks(event, streamedText, emit);
          continue;
        }

        if (type == 'rate_limit_event' && event['rate_limit_info'] is Map) {
          if (!_events.isClosed) {
            _events.add(
              AgentQuotaEvent(
                AgentQuotaSnapshot.claude(event['rate_limit_info'] as Map),
              ),
            );
          }
          continue;
        }
        if (type == 'result') {
          final usage = event['usage'];
          final cost = event['total_cost_usd'];
          if (usage is Map && !_events.isClosed) {
            int count(String key) {
              final value = usage[key];
              return value is int && value >= 0 ? value : 0;
            }

            final cached = count('cache_read_input_tokens');
            _events.add(
              UsageUpdateEvent(
                TokenUsageSnapshot(
                  inputTokens:
                      count('input_tokens') +
                      cached +
                      count('cache_creation_input_tokens'),
                  outputTokens: count('output_tokens'),
                  cachedTokens: cached,
                  cacheReported: usage['cache_read_input_tokens'] is int,
                  cacheWrite: usage['cache_creation_input_tokens'] is int
                      ? count('cache_creation_input_tokens')
                      : null,
                  costUsd: cost is num && cost.isFinite && cost >= 0
                      ? cost.toDouble()
                      : null,
                ),
                turnTotals: true,
              ),
            );
          }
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

  void _ingestSystemInit(Map<String, dynamic> event) {
    final model = event['model']?.toString();
    final rawSlash = event['slash_commands'];
    final cmds = <SlashCommandSpec>[];
    if (rawSlash is List) {
      for (final item in rawSlash) {
        if (item is String && item.isNotEmpty) {
          cmds.add(SlashCommandSpec(name: item, description: ''));
        }
      }
    }
    if (model != null || cmds.isNotEmpty) {
      final models = List<ModelOption>.from(_capabilities.models);
      if (model != null && !models.any((m) => m.id == model)) {
        models.insert(0, ModelOption(id: model, label: model));
      }
      _capabilities = _capabilities.copyWith(
        currentModelId: model ?? _capabilities.currentModelId,
        models: models,
        commands: cmds.isNotEmpty ? cmds : _capabilities.commands,
      );
      if (!_events.isClosed) {
        _events.add(CapabilitiesChangedEvent(_capabilities));
      }
    }
  }

  void _emitAssistantBlocks(
    Map<String, dynamic> event,
    String streamedText,
    void Function(String) emit,
  ) {
    final message = event['message'];
    if (message is! Map) return;
    final content = message['content'];
    if (content is String) {
      if (content.startsWith(streamedText)) {
        emit(content.substring(streamedText.length));
      } else if (streamedText.isEmpty) {
        emit(content);
      }
      return;
    }
    if (content is List) {
      final textBuf = StringBuffer();
      for (final block in content) {
        if (block is! Map) continue;
        final btype = block['type']?.toString();
        if (btype == 'text' && block['text'] is String) {
          textBuf.write(block['text'] as String);
        } else if (btype == 'thinking' && block['thinking'] is String) {
          if (!_events.isClosed) {
            _events.add(ThinkingDeltaEvent(block['thinking'] as String));
          }
        } else if (btype == 'tool_use') {
          if (!_events.isClosed) {
            _events.add(
              ToolCallUpdateEvent(
                ToolCallState(
                  id: block['id']?.toString() ?? 'claude-tool',
                  verb: block['name']?.toString() ?? 'Tool',
                  summary: block['input']?.toString() ?? '',
                  status: ToolCallStatus.completed,
                ),
              ),
            );
          }
        }
      }
      final full = textBuf.toString();
      if (full.isNotEmpty) {
        if (full.startsWith(streamedText)) {
          emit(full.substring(streamedText.length));
        } else if (streamedText.isEmpty) {
          emit(full);
        }
      }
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
    if (active != null) await active.close();
    if (!_events.isClosed) await _events.close();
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
    BackendDefaults? defaults,
    bool strictDenyPermissions = false,
  }) async {
    agent.validatePaths();
    await transport.ensureConnected(host, credential);
    return ClaudeCodeSession(
      transport: transport,
      host: host,
      credential: credential,
      agent: agent,
      resumeSessionId: resumeSessionId,
      defaults: defaults,
    );
  }
}
