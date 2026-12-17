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

final RegExp _safeRemoteId = RegExp(r'^[a-zA-Z0-9._:-]{1,128}$');

const List<EffortOption> kCodexDefaultEfforts = [
  EffortOption(id: 'low', label: 'Low'),
  EffortOption(id: 'medium', label: 'Medium'),
  EffortOption(id: 'high', label: 'High'),
  EffortOption(id: 'xhigh', label: 'XHigh'),
];

const List<ModeOption> kCodexDefaultModes = [
  ModeOption(id: 'auto', label: 'Auto'),
  ModeOption(id: 'read-only', label: 'Read-only'),
  ModeOption(id: 'plan', label: 'Plan'),
  ModeOption(id: 'full-access', label: 'Full access', isRisky: true),
];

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

/// Primary Codex session backed by long-lived `codex app-server` JSON-RPC 2.0
/// stdio (supports real `model/list`, per-model `supportedReasoningEfforts`,
/// `thread/settings/update`, inline `data:` images, and interactive approvals).
class CodexAppServerSession extends AgentSession {
  final TransportChannel _channel;
  final String _cwd;
  final bool strictDenyPermissions;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final _pendingApprovals = <String, Object>{};
  final _events = StreamController<AgentStreamEvent>.broadcast();

  late final StreamSubscription<Map<String, dynamic>> _sub;
  late final StreamSubscription<Uint8List> _errSub;

  int _nextId = 1;
  String? _threadId;
  String? _activeTurnId;
  bool _closed = false;
  bool _autoAllowForChat = false;
  Completer<String>? _turnDone;
  void Function(String)? _delta;

  AgentCapabilities _capabilities = const AgentCapabilities(
    efforts: kCodexDefaultEfforts,
    modes: kCodexDefaultModes,
    currentModeId: 'auto',
    images: ImageCapabilities(
      supported: true,
      maxImageBytes: 10 * 1024 * 1024,
      maxMessageImageBytes: 30 * 1024 * 1024,
      maxImagesPerMessage: 8,
      maxDimension: 2048,
    ),
    supportsPlanMode: true,
    runtimeFlavor: 'codex-app-server',
  );

  // Deferred overrides when settings change mid-turn or older app-server lacks
  // `thread/settings/update`.
  String? _pendingModelOverride;
  String? _pendingEffortOverride;

  CodexAppServerSession(
    this._channel,
    this._cwd, {
    String? resumeThreadId,
    this.strictDenyPermissions = false,
  }) : _threadId =
           resumeThreadId != null && _safeRemoteId.hasMatch(resumeThreadId)
           ? resumeThreadId
           : null {
    _errSub = _channel.stderr.listen((_) {}, onError: (Object _) {});
    _sub = jsonlObjects(_channel.stdout).listen(
      _onMessage,
      onError: (Object _) => unawaited(close()),
      onDone: () => unawaited(close()),
    );
  }

  @override
  String? get remoteSessionId => _threadId;

  @override
  bool get isClosed => _closed;

  @override
  AgentCapabilities get capabilities => _capabilities;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  Future<void> start({BackendDefaults? defaults}) async {
    await _call('initialize', {
      'clientInfo': {'name': 'agent-chat-flutter', 'version': '0.3.0'},
    }, const Duration(seconds: 10));

    // Fetch live model catalog + per-model reasoning efforts.
    try {
      final listRes = await _call('model/list', {
        'includeHidden': false,
        'limit': 100,
      }, const Duration(seconds: 10));
      _parseModelList(listRes);
    } catch (_) {}

    final desiredModel = defaults?.modelId ?? _capabilities.currentModelId;
    final desiredEffort = defaults?.effortId ?? _capabilities.currentEffortId;

    if (_threadId != null) {
      try {
        await _call('thread/resume', {'threadId': _threadId});
      } catch (_) {
        _threadId = null;
      }
    }
    if (_threadId == null) {
      final res = await _call('thread/start', {
        'cwd': _cwd,
        'model': ?desiredModel,
        'reasoningEffort': ?desiredEffort,
      });
      final thread = res['thread'];
      final tid =
          res['threadId']?.toString() ??
          (thread is Map ? thread['id']?.toString() : null);
      if (tid == null || !_safeRemoteId.hasMatch(tid)) {
        throw const LinkIssue('protocol');
      }
      _threadId = tid;
    }

    if (desiredModel != null || desiredEffort != null || defaults?.modeId != null) {
      _updateCapabilities(
        _capabilities.copyWith(
          currentModelId: desiredModel,
          currentEffortId: desiredEffort,
          currentModeId: defaults?.modeId ?? _capabilities.currentModeId,
        ),
      );
    }
  }

  void _parseModelList(Map<String, dynamic> res) {
    final rows = res['data'] ?? res['models'];
    if (rows is! List) return;
    final parsed = <ModelOption>[];
    String? defaultModelId;
    String? defaultEffort;

    for (final raw in rows) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString() ?? raw['model']?.toString();
      if (id == null || id.isEmpty) continue;
      final efforts = <EffortOption>[];
      final rawEfforts = raw['supportedReasoningEfforts'];
      if (rawEfforts is List) {
        for (final item in rawEfforts) {
          if (item is String && item.isNotEmpty) {
            efforts.add(EffortOption(id: item, label: _effortLabel(item)));
          } else if (item is Map) {
            final eid =
                item['reasoningEffort']?.toString() ?? item['id']?.toString();
            if (eid != null && eid.isNotEmpty) {
              efforts.add(
                EffortOption(
                  id: eid,
                  label: _effortLabel(eid),
                  description: item['description']?.toString(),
                ),
              );
            }
          }
        }
      }
      final defEffort = raw['defaultReasoningEffort']?.toString();
      parsed.add(
        ModelOption(
          id: id,
          label: raw['displayName']?.toString() ?? id,
          description: raw['description']?.toString(),
          supportedEfforts: efforts,
          defaultEffortId: defEffort,
        ),
      );
      if (raw['isDefault'] == true || defaultModelId == null) {
        defaultModelId = id;
        defaultEffort = defEffort;
      }
    }

    if (parsed.isNotEmpty) {
      _updateCapabilities(
        _capabilities.copyWith(
          models: parsed,
          currentModelId: _capabilities.currentModelId ?? defaultModelId,
          currentEffortId: _capabilities.currentEffortId ?? defaultEffort,
        ),
      );
    }
  }

  String _effortLabel(String id) => switch (id) {
    'none' => 'Off',
    'minimal' => 'Minimal',
    'low' => 'Low',
    'medium' => 'Medium',
    'high' => 'High',
    'xhigh' => 'XHigh',
    'ultra' => 'Ultra',
    _ => id,
  };

  void _updateCapabilities(AgentCapabilities next) {
    _capabilities = next;
    if (!_events.isClosed) _events.add(CapabilitiesChangedEvent(next));
  }

  @override
  Future<AgentCapabilities> setModel(String modelId) async {
    ModelOption? target;
    for (final m in _capabilities.models) {
      if (m.id == modelId) {
        target = m;
        break;
      }
    }
    var nextEffort = _capabilities.currentEffortId;
    if (target != null && target.supportedEfforts.isNotEmpty) {
      if (nextEffort == null ||
          !target.supportedEfforts.any((e) => e.id == nextEffort)) {
        nextEffort =
            target.defaultEffortId ?? target.supportedEfforts.first.id;
      }
    }
    _pendingModelOverride = modelId;
    _pendingEffortOverride = nextEffort;
    await _tryApplyThreadSettings(model: modelId, effort: nextEffort);
    _updateCapabilities(
      _capabilities.copyWith(
        currentModelId: modelId,
        currentEffortId: nextEffort,
      ),
    );
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setEffort(String? effortId) async {
    _pendingEffortOverride = effortId;
    await _tryApplyThreadSettings(effort: effortId);
    _updateCapabilities(
      _capabilities.copyWith(
        currentEffortId: effortId,
        clearEffort: effortId == null,
      ),
    );
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setMode(String modeId) async {
    _updateCapabilities(_capabilities.copyWith(currentModeId: modeId));
    return _capabilities;
  }

  Future<void> _tryApplyThreadSettings({String? model, String? effort}) async {
    if (_threadId == null || _turnDone != null || _closed) return;
    try {
      await _call('thread/settings/update', {
        'threadId': _threadId,
        'model': ?model,
        'effort': ?effort,
      }, const Duration(seconds: 6));
      _pendingModelOverride = null;
      _pendingEffortOverride = null;
    } catch (_) {
      // Keep overrides buffered for next `turn/start`.
    }
  }

  @override
  Future<void> respondPermission(
    String requestId,
    PermissionDecision decision,
  ) async {
    final rpcId = _pendingApprovals.remove(requestId);
    if (rpcId == null || _closed) return;
    if (decision == PermissionDecision.allowForChat) {
      _autoAllowForChat = true;
    }
    _write({
      'id': rpcId,
      'result': {
        'decision': decision == PermissionDecision.deny ? 'decline' : 'accept',
      },
    });
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    if (_closed || _threadId == null || _turnDone != null) {
      throw const LinkIssue('prompt');
    }
    onSessionBound?.call(_threadId!);
    _delta = onDelta;
    final done = Completer<String>();
    _turnDone = done;

    final promptText = input.promptTextWithFileRefs;
    final items = <Map<String, dynamic>>[
      if (promptText.isNotEmpty) {'type': 'text', 'text': promptText},
      for (final img in input.inlineImages)
        {'type': 'image', 'url': img.dataUrl},
    ];

    try {
      final res = await _call('turn/start', {
        'threadId': _threadId,
        'input': items,
        'model': ?_pendingModelOverride,
        'effort': ?_pendingEffortOverride,
      }, const Duration(seconds: 30));
      _pendingModelOverride = null;
      _pendingEffortOverride = null;
      _activeTurnId =
          res['turnId']?.toString() ??
          (res['turn'] is Map ? (res['turn'] as Map)['id']?.toString() : null);
      return await done.future.timeout(const Duration(minutes: 5));
    } catch (_) {
      await close();
      rethrow;
    } finally {
      _turnDone = null;
      _activeTurnId = null;
      _delta = null;
    }
  }

  @override
  Future<bool> cancel() async {
    if (_threadId == null || _activeTurnId == null) return false;
    try {
      await _call('turn/interrupt', {
        'threadId': _threadId,
        'turnId': _activeTurnId,
      }, const Duration(seconds: 8));
      return true;
    } catch (_) {
      return false;
    }
  }

  void _write(Map<String, dynamic> payload) {
    if (_closed) throw const LinkIssue('closed');
    _channel.write(
      Uint8List.fromList(
        utf8.encode('${jsonEncode({'jsonrpc': '2.0', ...payload})}\n'),
      ),
    );
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, dynamic> params, [
    Duration timeout = const Duration(seconds: 15),
  ]) async {
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      _write({'id': id, 'method': method, 'params': params});
      return await completer.future.timeout(timeout);
    } finally {
      _pending.remove(id);
    }
  }

  void _onMessage(Map<String, dynamic> msg) {
    final method = msg['method']?.toString();
    if (method != null) {
      if (msg.containsKey('id')) {
        _handleServerRequest(msg['id']!, method, msg['params']);
      } else {
        _handleNotification(method, msg['params']);
      }
      return;
    }
    final waiting = _pending[msg['id']];
    if (waiting == null || waiting.isCompleted) return;
    if (msg.containsKey('error')) {
      waiting.completeError(const LinkIssue('protocol'));
    } else {
      final res = msg['result'];
      waiting.complete(res is Map<String, dynamic> ? res : <String, dynamic>{});
    }
  }

  void _handleServerRequest(Object rpcId, String method, dynamic params) {
    if (method.contains('approval') || method.contains('permission')) {
      if (strictDenyPermissions || !_events.hasListener) {
        _write({
          'id': rpcId,
          'result': {'decision': 'decline'},
        });
        return;
      }
      if (_autoAllowForChat) {
        _write({
          'id': rpcId,
          'result': {'decision': 'accept'},
        });
        return;
      }
      final key = 'codex-perm-$rpcId';
      _pendingApprovals[key] = rpcId;
      final map = params is Map ? params : const {};
      _events.add(
        PermissionRequestEvent(
          PendingPermission(
            requestId: key,
            title: map['title']?.toString() ?? 'Allow Codex action?',
            commandOrPath:
                map['command']?.toString() ??
                map['path']?.toString() ??
                method,
            reason: map['reason']?.toString(),
          ),
        ),
      );
      return;
    }
    _write({
      'id': rpcId,
      'error': {'code': -32601, 'message': 'Unsupported request'},
    });
  }

  void _handleNotification(String method, dynamic params) {
    final map = params is Map ? params : const {};
    if (method == 'item/agentMessage/delta' ||
        method == 'response.output_text.delta') {
      final delta = map['delta']?.toString() ?? '';
      if (delta.isNotEmpty) {
        _delta?.call(delta);
        if (!_events.isClosed) _events.add(TextDeltaEvent(delta));
      }
      return;
    }
    if (method == 'item/reasoning/summaryTextDelta' ||
        method == 'item/reasoning/delta') {
      final delta = map['delta']?.toString() ?? map['text']?.toString() ?? '';
      if (delta.isNotEmpty && !_events.isClosed) {
        _events.add(ThinkingDeltaEvent(delta));
      }
      return;
    }
    if (method == 'item/started' || method == 'item/completed') {
      final item = map['item'];
      if (item is Map) {
        final type = item['type']?.toString() ?? '';
        if (type == 'commandExecution' ||
            type == 'fileChange' ||
            type == 'mcpToolCall') {
          final status = method == 'item/completed'
              ? ToolCallStatus.completed
              : ToolCallStatus.running;
          final id = item['id']?.toString() ?? 'codex-$type';
          final summary =
              item['command']?.toString() ??
              item['path']?.toString() ??
              item['tool']?.toString() ??
              type;
          if (!_events.isClosed) {
            _events.add(
              ToolCallUpdateEvent(
                ToolCallState(
                  id: id,
                  verb: type == 'fileChange' ? 'Edit' : 'Run',
                  summary: summary,
                  status: status,
                  output: item['aggregatedOutput']?.toString(),
                ),
              ),
            );
          }
        }
      }
      return;
    }
    if (method == 'turn/completed') {
      if (_turnDone != null && !_turnDone!.isCompleted) {
        final status = map['status']?.toString() ?? 'end_turn';
        _turnDone!.complete(status);
      }
    } else if (method == 'turn/failed' || method == 'error') {
      if (_turnDone != null && !_turnDone!.isCompleted) {
        _turnDone!.completeError(const LinkIssue('agent'));
      }
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _pendingApprovals.clear();
    if (_turnDone != null && !_turnDone!.isCompleted) {
      _turnDone!.completeError(const LinkIssue('closed'));
    }
    for (final p in _pending.values) {
      if (!p.isCompleted) p.completeError(const LinkIssue('closed'));
    }
    _pending.clear();
    unawaited(_sub.cancel());
    unawaited(_errSub.cancel());
    await _channel.close();
    if (!_events.isClosed) await _events.close();
  }
}

/// Fallback Codex session using `codex exec --json` / `codex exec resume`,
/// supporting `-m <model>`, `-c model_reasoning_effort=<level>`, and `-i <imgPath>`.
class CodexSession extends AgentSession {
  static const int maxPromptBytes = 48000;
  static const int maxTurnOutputBytes = 1024 * 1024;
  static const Duration turnTimeout = Duration(minutes: 5);

  final ChatTransport _transport;
  final HostProfile _host;
  final AuthCredential _credential;
  final AgentProfile _agent;
  final _events = StreamController<AgentStreamEvent>.broadcast();

  String? _threadId;
  bool _closed = false;
  bool _cancelled = false;
  TransportChannel? _activeChannel;

  AgentCapabilities _capabilities = const AgentCapabilities(
    efforts: kCodexDefaultEfforts,
    modes: kCodexDefaultModes,
    currentModeId: 'auto',
    images: ImageCapabilities(supported: false),
    runtimeFlavor: 'codex-exec',
  );

  CodexSession({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeThreadId,
    BackendDefaults? defaults,
  }) : this._(
         transport,
         host,
         credential,
         agent,
         resumeThreadId != null && _safeRemoteId.hasMatch(resumeThreadId)
             ? resumeThreadId
             : null,
         defaults,
       );

  CodexSession._(
    this._transport,
    this._host,
    this._credential,
    this._agent,
    this._threadId,
    BackendDefaults? defaults,
  ) {
    if (defaults != null) {
      _capabilities = _capabilities.copyWith(
        currentModelId: defaults.modelId,
        currentEffortId: defaults.effortId,
        currentModeId: defaults.modeId ?? 'auto',
      );
    }
  }

  @override
  String? get remoteSessionId => _threadId;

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

  String buildTurnCommand({List<String> imagePaths = const []}) {
    final model = _capabilities.currentModelId;
    final effort = _capabilities.currentEffortId;
    final args = <String>[
      ..._agent.args,
      'exec',
      if (_threadId != null) ...['resume', _threadId!],
      if (model != null && model.isNotEmpty) ...['-m', model],
      if (effort != null && effort.isNotEmpty) ...[
        '-c',
        'model_reasoning_effort=$effort',
      ],
      for (final imgPath in imagePaths) ...['-i', imgPath],
      '--json',
      '--skip-git-repo-check',
      '-',
    ];
    return buildExecCommand(_agent.cwd, _agent.executable, args);
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    final stagedImages = input.stagedFiles
        .where((f) => f.isImage)
        .map((f) => f.remotePath)
        .toList();
    final nonImageFiles = input.stagedFiles.where((f) => !f.isImage).toList();
    final prompt = AgentTurnInput(
      text: input.text,
      stagedFiles: nonImageFiles,
    ).promptTextWithFileRefs;

    if (_closed ||
        _activeChannel != null ||
        prompt.isEmpty ||
        utf8.encode(prompt).length > maxPromptBytes) {
      throw const LinkIssue('prompt');
    }

    _cancelled = false;
    final command = buildTurnCommand(imagePaths: stagedImages);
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
      channel.write(Uint8List.fromList(utf8.encode('$prompt\n')));
      await channel.closeStdin();

      await for (final event in jsonlObjects(channel.stdout).timeout(turnTimeout)) {
        final foundId = _extractThreadId(event);
        if (foundId != null &&
            _safeRemoteId.hasMatch(foundId) &&
            foundId != _threadId) {
          _threadId = foundId;
          onSessionBound?.call(foundId);
          if (!_events.isClosed) _events.add(SessionBoundEvent(foundId));
        }

        final type = event['type']?.toString() ?? '';
        if (type == 'turn.failed' || type == 'error') {
          failureMessage = _extractErrorMessage(event) ?? 'codex_error';
          continue;
        }

        _maybeEmitReasoningOrTool(event, type);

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

  void _maybeEmitReasoningOrTool(Map<String, dynamic> event, String type) {
    final item = event['item'];
    if (item is! Map) return;
    final itemType = item['type']?.toString() ?? '';
    if (itemType == 'reasoning' && item['text'] is String) {
      if (!_events.isClosed) {
        _events.add(ThinkingDeltaEvent('${item['text']}\n'));
      }
    } else if (itemType == 'command_execution' || itemType == 'file_change') {
      final status = type == 'item.completed'
          ? ToolCallStatus.completed
          : ToolCallStatus.running;
      if (!_events.isClosed) {
        _events.add(
          ToolCallUpdateEvent(
            ToolCallState(
              id: item['id']?.toString() ?? 'codex-$itemType',
              verb: itemType == 'file_change' ? 'Edit' : 'Run',
              summary:
                  item['command']?.toString() ??
                  item['path']?.toString() ??
                  itemType,
              status: status,
              output: item['aggregated_output']?.toString(),
            ),
          ),
        );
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
  final bool preferAppServer;

  const CodexAdapter({this.preferAppServer = true});

  @override
  BackendProtocol get protocol => BackendProtocol.codexJsonl;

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

    if (preferAppServer) {
      try {
        final cmd = buildExecCommand(agent.cwd, agent.executable, [
          ...agent.args,
          'app-server',
        ]);
        final ch = await transport.openCommand(host, credential, cmd);
        final session = CodexAppServerSession(
          ch,
          agent.cwd,
          resumeThreadId: resumeSessionId,
          strictDenyPermissions: strictDenyPermissions,
        );
        try {
          await session.start(defaults: defaults);
          return session;
        } catch (_) {
          await session.close();
        }
      } catch (_) {
        // Fall through cleanly to stable `codex exec --json`.
      }
    }

    return CodexSession(
      transport: transport,
      host: host,
      credential: credential,
      agent: agent,
      resumeThreadId: resumeSessionId,
      defaults: defaults,
    );
  }
}
