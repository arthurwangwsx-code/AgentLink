part of 'acp_adapter.dart';

/// Antigravity replays user messages without IDs. Within one full transcript
/// use the user ordinal and text digest, never text equality alone.
class AcpReplay {
  final turns = <Map<String, dynamic>>[];
  final _text = StringBuffer();
  int _bytes = 0;

  static String key(int index, String text) =>
      'acp-$index-${sha256.convert(utf8.encode(text))}';

  void _replace(String id, Map<String, dynamic> item) {
    final items = turns.last['items'] as List;
    final i = items.indexWhere((v) => v['id'] == id);
    final row = {'id': id, ...item};
    if (i < 0) {
      items.add(row);
    } else {
      items[i] = row;
    }
  }

  static String? resourcePath(Map content) {
    if (content['type'] != 'resource_link') return null;
    final uri = content['uri'];
    if (uri is! String || uri.isEmpty || uri.length > 2048) return null;
    final parsed = Uri.tryParse(uri);
    if (parsed == null ||
        parsed.userInfo.isNotEmpty ||
        !['file', 'https', ''].contains(parsed.scheme)) {
      return null;
    }
    final path = uri.split('?').first.split('#').first;
    if (path.isEmpty) return null;
    return path;
  }

  void _resource(Map content) {
    final path = resourcePath(content);
    if (path == null) return;
    _replace('resource:$path', {'type': 'artifact', 'path': path});
  }

  void add(Map update) {
    final content = update['content'];
    final text = content is Map && content['text'] is String
        ? content['text'] as String
        : '';
    _bytes += utf8.encode(jsonEncode(update)).length;
    if (_bytes > 32 * 1024 * 1024) throw const LinkIssue('protocol');
    switch (update['sessionUpdate']) {
      case 'user_message_chunk':
        if (content is! Map || content['type'] != 'text') return;
        _finish();
        turns.add({
          'id': key(turns.length, text),
          'items': <Map<String, dynamic>>[
            {
              'type': 'userMessage',
              'content': [
                {'type': 'text', 'text': text},
              ],
            },
          ],
        });
      case 'agent_message_chunk':
        if (turns.isEmpty) return;
        if (content is Map) _resource(content);
        _text.write(text);
      case 'agentlink_usage':
        if (turns.isNotEmpty) turns.last['usage'] = update['usage'];
      case 'plan':
        final entries = update['entries'];
        if (turns.isEmpty || entries is! List) return;
        final steps = entries
            .whereType<Map>()
            .where((e) => e['content'] is String)
            .map(
              (e) =>
                  '${e['status'] == 'completed'
                      ? '✓'
                      : e['status'] == 'in_progress'
                      ? '…'
                      : '○'} ${e['content']}',
            )
            .join('\n');
        _replace('plan:${turns.last['id']}', {
          'type': 'plan',
          'text': steps,
          'status': entries.any((e) => e is Map && e['status'] != 'completed')
              ? 'inProgress'
              : 'completed',
        });
      case 'tool_call':
      case 'tool_call_update':
        if (turns.isEmpty || update['toolCallId'] == null) return;
        final items = turns.last['items'] as List;
        final id = update['toolCallId'];
        final blocks = update['content'];
        if (blocks is List) {
          for (final block in blocks.whereType<Map>()) {
            if (block['content'] is Map) _resource(block['content'] as Map);
            if (block['type'] != 'diff' ||
                block['path'] is! String ||
                block['newText'] is! String) {
              continue;
            }
            final old = block['oldText'];
            final next = block['newText'] as String;
            if ((old != null && old is! String) ||
                next.length + (old?.length as int? ?? 0) > 256 * 1024) {
              continue;
            }
            final before = const LineSplitter().convert(old as String? ?? '');
            final after = const LineSplitter().convert(next);
            var start = 0;
            while (start < before.length &&
                start < after.length &&
                before[start] == after[start]) {
              start++;
            }
            var a = before.length, b = after.length;
            while (a > start && b > start && before[a - 1] == after[b - 1]) {
              a--;
              b--;
            }
            final diff = [
              '@@ -${a == start ? start : start + 1},${a - start} +${b == start ? start : start + 1},${b - start} @@',
              for (final l in before.sublist(start, a)) '-$l',
              for (final l in after.sublist(start, b)) '+$l',
            ].join('\n');
            _replace('diff:$id:${block['path']}', {
              'type': 'fileChange',
              'changes': [
                {
                  'path': block['path'],
                  'diff': diff,
                  'kind': {'type': old == null ? 'add' : 'update'},
                },
              ],
            });
          }
        }
        final tool = items.firstWhere(
          (i) => i['id'] == id,
          orElse: () {
            final item = <String, dynamic>{
              'id': id,
              'type': 'commandExecution',
            };
            items.add(item);
            return item;
          },
        );
        if (update['title'] != null) tool['command'] = update['title'];
        if (update['status'] != null) tool['status'] = update['status'];
        if (update['status'] == 'in_progress' ||
            update['status'] == 'pending') {
          tool['status'] = 'inProgress';
        }
    }
  }

  List<Map<String, dynamic>> snapshot() {
    final result = List.of(turns);
    if (result.isNotEmpty && _text.isNotEmpty) {
      result.last = {
        ...result.last,
        'items': [
          ...result.last['items'] as List,
          {'type': 'agentMessage', 'text': _text.toString()},
        ],
      };
    }
    return result;
  }

  void _finish() {
    if (_text.isEmpty) return;
    (turns.last['items'] as List).add({
      'type': 'agentMessage',
      'text': _text.toString(),
    });
    _text.clear();
  }

  List<Map<String, dynamic>> finish() {
    _finish();
    return turns;
  }
}

class HostedAcpSession extends AcpSession
    implements PersistentAgentSession, ControlledSession {
  HostedAcpSession(
    super.channel,
    this.runtimeScope, {
    super.strictDenyPermissions,
  });

  @override
  final String runtimeScope;
  @override
  PersistentSessionCapabilities get persistence =>
      PersistentSessionCapabilities(
        attachRunning: _protocol,
        pendingInteractions: _protocol,
        survivesDisconnect: true,
        readableHistory: true,
      );
  @override
  RemoteSessionSnapshot? remoteSnapshot;
  late String _folder;
  AcpReplay? _replay;
  Future<Map<String, dynamic>>? _loading;
  Timer? _poll;
  int _count = 0;
  String? _sent;
  bool _observing = false;
  bool _protocol = false;
  int _epoch = 0;
  int _cursor = 0;
  AcpReplay? _live;
  Timer? _paint;
  final _deferred = <Map<String, dynamic>>[];
  @override
  bool canControl = true;

  @override
  Future<bool> takeControl() async {
    final res = await _call('agentlink/takeover', {
      'sessionId': _id,
      'epoch': _epoch,
    });
    return res['control'] == true;
  }

  @override
  void _write(Map<String, dynamic> value) {
    final frame = Map<String, dynamic>.of(value);
    if (_protocol) {
      frame['agentLinkEpoch'] = _epoch;
      if (frame['method'] == 'session/prompt') {
        frame['agentLinkRequest'] = HostRuntime.nonce();
      }
    }
    super._write(frame);
  }

  @override
  Future<bool> cancel() async {
    if (!canControl) return false;
    if (_busy && _protocol && _turn == null) {
      _write({
        'method': 'session/cancel',
        'params': {'sessionId': _id},
      });
      return false;
    }
    return super.cancel();
  }

  void _push() {
    _paint = null;
    final live = _live;
    if (live == null || isClosed || !_observing) return;
    final turns = live.snapshot();
    remoteSnapshot = RemoteSessionSnapshot(
      sessionId: _id!,
      state: RemoteExecutionState.running,
      turns: turns,
    );
    _events.add(RemoteSnapshotEvent(remoteSnapshot!));
  }

  bool get _busy => remoteSnapshot?.state == RemoteExecutionState.running;

  @override
  void attachObserver() {
    _observing = true;
    for (final frame in _deferred) {
      super._message(frame);
    }
    _deferred.clear();
    _schedule();
  }

  void _schedule() {
    _poll?.cancel();
    if (_live != null || !_busy || !_observing || isClosed) return;
    _poll = Timer(const Duration(seconds: 4), () async {
      try {
        await refreshRemoteHistory();
      } catch (_) {
        await close();
      }
    });
  }

  Future<Map<String, dynamic>> _load() =>
      _loading ??= _read().whenComplete(() => _loading = null);

  Future<Map<String, dynamic>> _read() async {
    _poll?.cancel();
    final replay = _replay = AcpReplay();
    try {
      final res = await _call('session/load', {
        'sessionId': _id,
        'cwd': _folder,
        'mcpServers': [],
      }, const Duration(seconds: 60));
      if (res['sessionId'] != null && res['sessionId'] != _id) {
        throw const LinkIssue('protocol');
      }
      final busy = res['agentLinkBusy'] == true;
      _live = busy && res['stream'] == true ? replay : null;
      _cursor = res['cursor'] as int? ?? 0;
      final turns = _live != null ? replay.snapshot() : replay.finish();
      if (!busy) {
        _count = turns.length;
        _ingestSessionState(res);
      }
      remoteSnapshot = RemoteSessionSnapshot(
        sessionId: _id!,
        state: busy ? RemoteExecutionState.running : RemoteExecutionState.idle,
        turns: turns,
      );
      if (_observing && !isClosed) {
        _events.add(RemoteSnapshotEvent(remoteSnapshot!));
      }
      _schedule();
      return res;
    } finally {
      _replay = null;
    }
  }

  @override
  void _message(Map<String, dynamic> value) {
    final params = value['params'];
    if (_protocol && params is Map) {
      final m = value['method'];
      if (m == 'agentlink/control') {
        canControl = params['control'] == true;
        _epoch = params['epoch'] as int;
        if (!canControl) {
          _autoAllowForChat = false;
          _deferred.clear();
          for (final id in _pendingPermissions.keys) {
            _events.add(InteractionResolvedEvent(id));
          }
          _pendingPermissions.clear();
        }
        if (_observing) _events.add(CapabilitiesChangedEvent(capabilities));
        return;
      }
      if (m == 'session/request_permission' && !_observing) {
        _deferred.add(value);
        return;
      }
      if (m == 'agentlink/resolved') {
        final id = 'acp-perm-${params['key']}';
        _deferred.removeWhere((v) => v['id'] == params['key']);
        _pendingPermissions.remove(id);
        _events.add(InteractionResolvedEvent(id));
        return;
      }
      if (m == 'agentlink/refresh') {
        _live = null;
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 100), () async {
            if (!isClosed) {
              try {
                await refreshRemoteHistory();
              } catch (_) {
                await close();
              }
            }
          }),
        );
        return;
      }
      if (m == 'session/update' &&
          params['sessionId'] == _id &&
          _live != null &&
          _replay == null) {
        final seq = value['agentLinkSeq'];
        if (seq is int && seq > _cursor) {
          _cursor = seq;
          try {
            _live!.add(params['update'] as Map);
          } catch (_) {
            unawaited(close());
            return;
          }
          _paint ??= Timer(const Duration(milliseconds: 60), _push);
        }
        return;
      }
    }
    if (params is Map && params['sessionId'] == _id) {
      if (value['method'] == 'agentlink/forwarded' && _sent != null) {
        _events.add(RemoteTurnAcceptedEvent(AcpReplay.key(_count++, _sent!)));
        _sent = null;
        return;
      }
      if (_replay != null &&
          value['method'] == 'session/update' &&
          params['update'] is Map) {
        try {
          _replay!.add(params['update'] as Map);
        } catch (_) {
          unawaited(close());
        }
        return;
      }
    }
    super._message(value);
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    if (!canControl || _busy || _turn != null || _loading != null) {
      throw const LinkIssue('busy');
    }
    _sent = input.promptTextWithFileRefs;
    try {
      return await super.sendTurn(
        input,
        onDelta: onDelta,
        onSessionBound: onSessionBound,
      );
    } finally {
      _sent = null;
    }
  }

  @override
  Future<void> refreshRemoteHistory() async {
    if (isClosed || _turn != null) throw const LinkIssue('busy');
    await _load();
  }

  @override
  Future<void> syncAfterResume() async {
    if (_turn == null) await refreshRemoteHistory();
  }

  @override
  Future<void> detach() => close();
  @override
  Future<void> close() {
    _poll?.cancel();
    _paint?.cancel();
    return super.close();
  }
}
