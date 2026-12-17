import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/host_profile.dart';
import '../domain/stream_events.dart';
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

class _PendingAcpPermission {
  final Object rpcId;
  final String? allowOptionId;
  final String? denyOptionId;

  _PendingAcpPermission(this.rpcId, this.allowOptionId, this.denyOptionId);
}

class AcpSession extends AgentSession {
  static const int maxPromptBytes = 48000;
  static const int maxTurnOutputBytes = 1024 * 1024;

  final TransportChannel _channel;
  final bool strictDenyPermissions;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final _pendingPermissions = <String, _PendingAcpPermission>{};
  final _events = StreamController<AgentStreamEvent>.broadcast();

  late final StreamSubscription<Map<String, dynamic>> _receive;
  late final StreamSubscription<Uint8List> _errors;
  var _next = 1;
  var _turnBytes = 0;
  String? _id;
  bool _closed = false;
  bool _truncated = false;
  bool _autoAllowForChat = false;
  void Function(String)? _delta;
  Future<Map<String, dynamic>>? _turn;

  AgentCapabilities _capabilities = AgentCapabilities.empty;
  String? _modelConfigId;
  String? _effortConfigId;
  String? _modeConfigId;

  AcpSession(this._channel, {this.strictDenyPermissions = false}) {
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

  @override
  AgentCapabilities get capabilities => _capabilities;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  Future<void> start(String folder, {BackendDefaults? defaults}) async {
    final init = await _call('initialize', {
      'protocolVersion': 1,
      'clientCapabilities': {},
    });
    if (init['protocolVersion'] != 1) throw const LinkIssue('protocol');

    var imageSupported = false;
    final agentCaps = init['agentCapabilities'];
    if (agentCaps is Map) {
      final promptCaps = agentCaps['promptCapabilities'];
      if (promptCaps is Map && promptCaps['image'] == true) {
        imageSupported = true;
      }
    }

    final result = await _call('session/new', {
      'cwd': folder,
      'mcpServers': [],
    });
    final id = result['sessionId'];
    if (id is! String || id.isEmpty || id.length > 1024) {
      throw const LinkIssue('protocol');
    }
    _id = id;

    _capabilities = _capabilities.copyWith(
      images: ImageCapabilities(
        supported: imageSupported,
        maxImageBytes: 5 * 1024 * 1024,
        maxMessageImageBytes: 20 * 1024 * 1024,
        maxImagesPerMessage: 8,
        maxDimension: 4096,
      ),
      runtimeFlavor: 'acp',
    );
    _ingestSessionState(result);

    // Apply pre-selected defaults in strict order: mode -> model -> effort
    // (because switching model may update available thought_level options).
    if (defaults != null) {
      if (defaults.modeId != null &&
          _capabilities.modes.any((m) => m.id == defaults.modeId) &&
          defaults.modeId != _capabilities.currentModeId) {
        try {
          await setMode(defaults.modeId!);
        } catch (_) {}
      }
      if (defaults.modelId != null &&
          _capabilities.models.any((m) => m.id == defaults.modelId) &&
          defaults.modelId != _capabilities.currentModelId) {
        try {
          await setModel(defaults.modelId!);
        } catch (_) {}
      }
      if (defaults.effortId != null &&
          _capabilities.activeEfforts.any((e) => e.id == defaults.effortId) &&
          defaults.effortId != _capabilities.currentEffortId) {
        try {
          await setEffort(defaults.effortId!);
        } catch (_) {}
      }
    }
  }

  void _ingestSessionState(Map<String, dynamic> payload) {
    final configOptions = payload['configOptions'];
    if (configOptions is List && configOptions.isNotEmpty) {
      _parseConfigOptions(configOptions);
      return;
    }

    // Legacy ACP fallback: `models` and `modes` objects.
    var next = _capabilities;
    final modelsObj = payload['models'];
    if (modelsObj is Map) {
      final available = modelsObj['availableModels'];
      final current = modelsObj['currentModelId'] as String?;
      if (available is List) {
        final parsed = <ModelOption>[];
        for (final item in available) {
          if (item is Map && item['modelId'] is String) {
            parsed.add(
              ModelOption(
                id: item['modelId'] as String,
                label: (item['name'] as String?) ?? item['modelId'] as String,
                description: item['description'] as String?,
              ),
            );
          }
        }
        next = next.copyWith(currentModelId: current, models: parsed);
      }
    }
    final modesObj = payload['modes'];
    if (modesObj is Map) {
      final available = modesObj['availableModes'];
      final current = modesObj['currentModeId'] as String?;
      if (available is List) {
        final parsed = <ModeOption>[];
        for (final item in available) {
          if (item is Map && item['id'] is String) {
            final id = item['id'] as String;
            parsed.add(
              ModeOption(
                id: id,
                label: (item['name'] as String?) ?? id,
                description: item['description'] as String?,
                isRisky: _isRiskyMode(id),
              ),
            );
          }
        }
        next = next.copyWith(
          currentModeId: current,
          modes: parsed,
          supportsPlanMode: parsed.any((m) => m.id == 'plan'),
        );
      }
    }
    _updateCapabilities(next);
  }

  void _parseConfigOptions(List<dynamic> list) {
    var next = _capabilities;
    for (final raw in list) {
      if (raw is! Map) continue;
      if (raw['type'] != 'select') continue;
      final configId = raw['id']?.toString();
      final category = raw['category']?.toString() ?? configId;
      final currentValue = raw['currentValue']?.toString();
      final flat = _flattenSelectOptions(raw['options']);
      if (configId == null) continue;

      if (category == 'model') {
        _modelConfigId = configId;
        next = next.copyWith(
          currentModelId: currentValue,
          models: flat
              .map(
                (o) => ModelOption(
                  id: o.id,
                  label: o.label,
                  description: o.description,
                ),
              )
              .toList(),
        );
      } else if (category == 'thought_level' || category == 'reasoning_effort') {
        _effortConfigId = configId;
        next = next.copyWith(
          currentEffortId: currentValue,
          efforts: flat
              .map(
                (o) => EffortOption(
                  id: o.id,
                  label: o.label,
                  description: o.description,
                ),
              )
              .toList(),
        );
      } else if (category == 'mode') {
        _modeConfigId = configId;
        final modes = flat
            .map(
              (o) => ModeOption(
                id: o.id,
                label: o.label,
                description: o.description,
                isRisky: _isRiskyMode(o.id),
              ),
            )
            .toList();
        next = next.copyWith(
          currentModeId: currentValue,
          modes: modes,
          supportsPlanMode: modes.any((m) => m.id == 'plan'),
        );
      }
    }
    _updateCapabilities(next);
  }

  List<({String id, String label, String? description})> _flattenSelectOptions(
    dynamic options,
  ) {
    final result = <({String id, String label, String? description})>[];
    if (options is! List) return result;
    for (final entry in options) {
      if (entry is! Map) continue;
      if (entry['options'] is List) {
        result.addAll(_flattenSelectOptions(entry['options']));
        continue;
      }
      final val = entry['value']?.toString() ?? entry['id']?.toString();
      if (val == null || val.isEmpty) continue;
      result.add((
        id: val,
        label: entry['name']?.toString() ?? val,
        description: entry['description']?.toString(),
      ));
    }
    return result;
  }

  bool _isRiskyMode(String id) =>
      id == 'bypassPermissions' ||
      id == 'full-access' ||
      id == 'yolo' ||
      id == 'dontAsk';

  void _updateCapabilities(AgentCapabilities next) {
    _capabilities = next;
    if (!_events.isClosed) {
      _events.add(CapabilitiesChangedEvent(next));
    }
  }

  @override
  Future<AgentCapabilities> setModel(String modelId) async {
    if (_id == null || _closed) return _capabilities;
    if (_modelConfigId != null) {
      final res = await _call('session/set_config_option', {
        'sessionId': _id,
        'configId': _modelConfigId,
        'value': modelId,
      });
      _ingestSessionState(res);
    } else {
      await _call('session/set_model', {'sessionId': _id, 'modelId': modelId});
      _updateCapabilities(_capabilities.copyWith(currentModelId: modelId));
    }
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setEffort(String? effortId) async {
    if (_id == null || _closed || effortId == null || _effortConfigId == null) {
      return _capabilities;
    }
    final res = await _call('session/set_config_option', {
      'sessionId': _id,
      'configId': _effortConfigId,
      'value': effortId,
    });
    _ingestSessionState(res);
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setMode(String modeId) async {
    if (_id == null || _closed) return _capabilities;
    if (_modeConfigId != null) {
      final res = await _call('session/set_config_option', {
        'sessionId': _id,
        'configId': _modeConfigId,
        'value': modeId,
      });
      _ingestSessionState(res);
    } else {
      await _call('session/set_mode', {'sessionId': _id, 'modeId': modeId});
      _updateCapabilities(_capabilities.copyWith(currentModeId: modeId));
    }
    return _capabilities;
  }

  @override
  Future<void> respondPermission(
    String requestId,
    PermissionDecision decision,
  ) async {
    final pending = _pendingPermissions.remove(requestId);
    if (pending == null || _closed) return;
    if (decision == PermissionDecision.allowForChat) {
      _autoAllowForChat = true;
    }
    if (decision == PermissionDecision.deny) {
      _write({
        'id': pending.rpcId,
        'result': {
          'outcome': pending.denyOptionId != null
              ? {'outcome': 'selected', 'optionId': pending.denyOptionId}
              : {'outcome': 'cancelled'},
        },
      });
    } else {
      _write({
        'id': pending.rpcId,
        'result': {
          'outcome': pending.allowOptionId != null
              ? {'outcome': 'selected', 'optionId': pending.allowOptionId}
              : {'outcome': 'selected', 'optionId': 'allow_once'},
        },
      });
    }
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
        final method = value['method'] as String;
        if (value.containsKey('id')) {
          if (method == 'session/request_permission') {
            _handlePermissionRequest(value['id']!, value['params']);
          } else {
            _write({
              'id': value['id'],
              'error': {'code': -32601, 'message': 'Unsupported request'},
            });
          }
          return;
        }
        if (method == 'session/update') {
          _handleSessionUpdate(value['params']);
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

  void _handlePermissionRequest(Object rpcId, dynamic params) {
    String? allowId;
    String? denyId;
    var title = 'Permission request';
    var command = '';
    String? reason;

    if (params is Map) {
      final toolCall = params['toolCall'];
      if (toolCall is Map) {
        title = toolCall['title']?.toString() ?? title;
        command =
            toolCall['rawInput']?.toString() ??
            toolCall['kind']?.toString() ??
            '';
      }
      reason = params['reason']?.toString();
      final options = params['options'];
      if (options is List) {
        for (final opt in options) {
          if (opt is! Map) continue;
          final kind = opt['kind']?.toString() ?? '';
          final oid = opt['optionId']?.toString();
          if (oid == null) continue;
          if (kind.startsWith('allow') && allowId == null) {
            allowId = oid;
          } else if (kind.startsWith('reject') && denyId == null) {
            denyId = oid;
          }
        }
      }
    }

    if (strictDenyPermissions || !_events.hasListener) {
      _write({
        'id': rpcId,
        'result': {
          'outcome': {'outcome': 'cancelled'},
        },
      });
      return;
    }

    if (_autoAllowForChat) {
      _write({
        'id': rpcId,
        'result': {
          'outcome': {
            'outcome': 'selected',
            'optionId': allowId ?? 'allow_once',
          },
        },
      });
      return;
    }

    final reqKey = 'acp-perm-$rpcId';
    _pendingPermissions[reqKey] = _PendingAcpPermission(rpcId, allowId, denyId);
    _events.add(
      PermissionRequestEvent(
        PendingPermission(
          requestId: reqKey,
          title: title,
          commandOrPath: command,
          reason: reason,
          allowOptionId: allowId,
          denyOptionId: denyId,
        ),
      ),
    );
  }

  void _handleSessionUpdate(dynamic params) {
    if (params is! Map || params['sessionId'] != _id) return;
    final update = params['update'];
    if (update is! Map) return;
    final kind = update['sessionUpdate']?.toString() ?? '';

    if (kind == 'agent_message_chunk') {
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
        if (!_events.isClosed) _events.add(TextDeltaEvent(text));
      } else if (!_truncated) {
        _truncated = true;
        const notice = '\n[Output limit reached / 已达显示上限]';
        _delta?.call(notice);
        if (!_events.isClosed) _events.add(const TextDeltaEvent(notice));
      }
      return;
    }

    if (kind == 'agent_thought_chunk') {
      final content = update['content'];
      if (content is Map && content['text'] is String) {
        if (!_events.isClosed) {
          _events.add(ThinkingDeltaEvent(content['text'] as String));
        }
      }
      return;
    }

    if (kind == 'tool_call' || kind == 'tool_call_update') {
      final id = update['toolCallId']?.toString() ?? 'tool-$kind';
      final title = update['title']?.toString() ?? 'Tool';
      final statusRaw = update['status']?.toString() ?? 'in_progress';
      final status = switch (statusRaw) {
        'completed' => ToolCallStatus.completed,
        'failed' || 'error' => ToolCallStatus.failed,
        'cancelled' => ToolCallStatus.cancelled,
        _ => ToolCallStatus.running,
      };
      final rawOutput = update['rawOutput']?.toString();
      if (!_events.isClosed) {
        _events.add(
          ToolCallUpdateEvent(
            ToolCallState(
              id: id,
              verb: update['kind']?.toString() ?? 'Tool',
              summary: title,
              status: status,
              output: rawOutput,
            ),
          ),
        );
      }
      return;
    }

    if (kind == 'config_option_update') {
      final opts = update['configOptions'];
      if (opts is List) _parseConfigOptions(opts);
      return;
    }

    if (kind == 'current_mode_update') {
      final modeId = update['currentModeId']?.toString();
      if (modeId != null) {
        _updateCapabilities(_capabilities.copyWith(currentModeId: modeId));
      }
      return;
    }

    if (kind == 'available_commands_update') {
      final cmds = update['availableCommands'];
      if (cmds is List) {
        final parsed = <SlashCommandSpec>[];
        for (final c in cmds) {
          if (c is Map && c['name'] is String) {
            parsed.add(
              SlashCommandSpec(
                name: c['name'] as String,
                description: c['description']?.toString() ?? '',
              ),
            );
          }
        }
        _updateCapabilities(_capabilities.copyWith(commands: parsed));
      }
    }
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    final promptText = input.promptTextWithFileRefs;
    if (_id == null ||
        _turn != null ||
        (promptText.isEmpty && input.inlineImages.isEmpty) ||
        utf8.encode(promptText).length > maxPromptBytes) {
      throw const LinkIssue('prompt');
    }
    onSessionBound?.call(_id!);
    _delta = onDelta;
    _turnBytes = 0;
    _truncated = false;

    final promptBlocks = <Map<String, dynamic>>[
      if (promptText.isNotEmpty) {'type': 'text', 'text': promptText},
      for (final image in input.inlineImages)
        {'type': 'image', 'mimeType': image.mimeType, 'data': image.base64Data},
    ];

    try {
      _turn = _call('session/prompt', {
        'sessionId': _id,
        'prompt': promptBlocks,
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
    _pendingPermissions.clear();
    for (final pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(const LinkIssue('closed'));
      }
    }
    _pending.clear();
    unawaited(_receive.cancel());
    unawaited(_errors.cancel());
    await _channel.close();
    if (!_events.isClosed) await _events.close();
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
    BackendDefaults? defaults,
    bool strictDenyPermissions = false,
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
    final session = AcpSession(
      channel,
      strictDenyPermissions: strictDenyPermissions,
    );
    try {
      await session.start(agent.cwd, defaults: defaults);
      return session;
    } catch (_) {
      await session.close();
      throw const LinkIssue('agent');
    }
  }
}
