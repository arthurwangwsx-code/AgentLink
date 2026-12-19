import '../domain/run_protocol.dart';
import '../runtime/phone_bridge.dart';
import 'compact_directory.dart';
import '../domain/extension_entry.dart';
import '../transport/catalog_reads.dart';
import '../domain/agent_quota_target.dart';
import '../domain/quota_models.dart';
import 'codex_runtime.dart';
import 'host_runtime.dart';
import '../domain/persistent_session.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/host_profile.dart';
import '../domain/stream_events.dart';
import '../transport/chat_transport.dart';
import 'agent_adapter.dart';

class CodexRpcFailure extends LinkIssue {
  final int code;
  final String message;
  const CodexRpcFailure(this.code, this.message) : super('protocol');
}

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
Stream<Map<String, dynamic>> jsonlObjects(
  Stream<Uint8List> packets, {
  int maxBytes = 2 * 1024 * 1024,
}) async* {
  final buffer = BytesBuilder(copy: false);
  await for (final packet in packets) {
    var start = 0;
    for (var i = 0; i <= packet.length; i++) {
      if (i < packet.length && packet[i] != 10) continue;
      if (buffer.length + i - start > maxBytes) {
        throw const FormatException('oversized JSONL frame');
      }
      if (i > start) buffer.add(Uint8List.sublistView(packet, start, i));
      if (i == packet.length) break;
      final line = utf8.decode(buffer.takeBytes(), allowMalformed: true).trim();
      start = i + 1;
      if (line.isEmpty || !line.startsWith('{')) continue;
      final decoded = line.length > 262144
          ? await Isolate.run(() => jsonDecode(line))
          : jsonDecode(line);
      if (decoded is Map<String, dynamic>) {
        yield decoded;
      }
    }
  }
  if (buffer.isNotEmpty) {
    final trailing = utf8
        .decode(buffer.takeBytes(), allowMalformed: true)
        .trim();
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
class CodexAppServerSession extends AgentSession
    implements
        PersistentAgentSession,
        ControlledSession,
        ImportedTranscript,
        ExtensionProvider,
        ReferenceValidator,
        WriteRestriction,
        NativeReviewer,
        SessionActions {
  bool _receivedText = false;
  String? _reviewResult;
  @override
  bool get canReview =>
      !_closed &&
      !readOnly &&
      canControl &&
      _threadId != null &&
      _turnDone == null;
  final _fastModels = <String>{};
  String? _fastModel;
  bool _restrictWrites = false;
  @override
  bool get readOnly =>
      strictDenyPermissions ||
      _restrictWrites ||
      _capabilities.currentModeId == 'read-only';
  @override
  Set<SessionAction> get actions => {
    if (_catalog != null &&
        _threadId != null &&
        canControl &&
        _turnDone == null) ...{
      if (!strictDenyPermissions)
        readOnly ? SessionAction.defaultAccess : SessionAction.restrictWrites,
      SessionAction.compact,
      SessionAction.goal,
      SessionAction.clearGoal,
      if (_fastModels.contains(_capabilities.currentModelId))
        _fastModel == _capabilities.currentModelId
            ? SessionAction.standard
            : SessionAction.fast,
    },
  };
  @override
  Future<void> execute(SessionAction action, {String? objective}) async {
    if (_closed ||
        !actions.contains(action) ||
        !await _check() ||
        _closed ||
        _turnDone != null) {
      throw const LinkIssue('busy');
    }
    final args = {'threadId': _threadId};
    switch (action) {
      case SessionAction.restrictWrites:
      case SessionAction.defaultAccess:
        _restrictWrites = action == SessionAction.restrictWrites;
        _autoAllowForChat = false;
        if (!_restrictWrites && _capabilities.currentModeId == 'read-only') {
          _updateCapabilities(_capabilities.copyWith(currentModeId: 'auto'));
        }
        _events.add(CapabilitiesChangedEvent(capabilities));
      case SessionAction.fast:
      case SessionAction.standard:
        _fastModel = action == SessionAction.fast
            ? _capabilities.currentModelId
            : null;
        _events.add(CapabilitiesChangedEvent(capabilities));
      case SessionAction.compact:
        await _call('thread/compact/start', args);
      case SessionAction.goal:
        if (objective == null || objective.trim().isEmpty) {
          throw const LinkIssue('prompt');
        }
        await _call('thread/goal/set', {
          ...args,
          'objective': objective.trim(),
        });
      case SessionAction.clearGoal:
        await _call('thread/goal/clear', args);
    }
  }

  @override
  Set<CatalogKind> get catalogs => const {
    CatalogKind.skills,
    CatalogKind.apps,
    CatalogKind.plugins,
    CatalogKind.mcp,
  };
  Future<List<ExtensionEntry>> Function(CatalogKind, bool)? _directory;
  void _bindCatalog(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  ) {
    final target = _catalog = AgentQuotaTarget(host, agent);
    _directory = (kind, preview) => compactDirectory(
      transport,
      target,
      credential,
      kind,
      _directoryIdentity,
      preview: preview,
    );
  }

  @override
  Future<List<ExtensionEntry>> catalog(
    CatalogKind kind, {
    bool force = false,
  }) async {
    final target = _catalog;
    if (target == null || _closed || !catalogs.contains(kind)) {
      throw const LinkIssue('closed');
    }
    // Preview jobs must never satisfy a send-time authority check.
    final preview = kind == CatalogKind.apps && !force;
    Future<List<ExtensionEntry>> fetch() => CatalogReads.shared.read(
      (
        host: target.host.poolKey,
        scope: preview ? "$_catalogScope:preview" : _catalogScope,
        kind: kind,
      ),
      () async {
        if (_closed) throw const LinkIssue('closed');
        if (kind != CatalogKind.skills) return _directory!(kind, preview);
        final res = await _call('skills/list', {
          'cwds': [_cwd],
          'forceReload': force,
        }, const Duration(seconds: 10));
        return parseCatalog(kind, res, _cwd);
      },
      force: force,
    );
    final generation = _quotaRevision;
    try {
      final scope = _catalogScope;
      final rows = await fetch();
      if (_closed || scope != _catalogScope) {
        throw const LinkIssue('invalidAgent');
      }
      return rows.map((e) => e.scoped(scope)).toList();
    } on StateError {
      if (_closed || generation == _quotaRevision) {
        rethrow;
      }
      final scope = _catalogScope;
      final rows = await fetch();
      if (_closed || scope != _catalogScope) {
        throw const LinkIssue('invalidAgent');
      }
      return rows.map((e) => e.scoped(scope)).toList();
    }
  }

  @override
  Future<void> validateReferences(String text) async {
    await _references(text, preflight: true);
  }

  bool _planSupported = false;
  bool _planUsed = false;
  Future<List<Map<String, dynamic>>> _references(
    String text, {
    bool preflight = false,
  }) async {
    final scope = _catalogScope;
    if (text.contains('@{apps:')) {
      await _syncIdentity();
      if (_directoryIdentity == null || scope != _catalogScope) {
        throw const LinkIssue('invalidAgent');
      }
    }
    if (RegExp(r'@\{(?:apps|skills):').allMatches(text).length !=
        RegExp(r'@\{(?:apps|skills):[^}]+#[0-9a-f]{12}\}')
            .allMatches(text)
            .length) {
      throw const LinkIssue('invalidAgent');
    }
    final refs = <Map<String, dynamic>>[];
    final seen = <CatalogKind, List<ExtensionEntry>>{};
    for (final match in RegExp(
      r'@\{(skills|apps):([^}]+)#[0-9a-f]{12}\}',
    ).allMatches(text)) {
      final k = CatalogKind.values.byName(match[1]!);
      final list = seen[k] ??= await catalog(k, force: !preflight);
      if (scope != _catalogScope || _closed) {
        throw const LinkIssue('invalidAgent');
      }
      final matches = list.where((e) => e.selectable && e.token == match[0]);
      if (matches.length != 1) throw const LinkIssue('invalidAgent');
      final e = matches.single;
      refs.add({
        'type': k == CatalogKind.skills ? 'skill' : 'mention',
        'name': e.name,
        'path': e.path,
      });
    }
    return refs;
  }

  @override
  RemoteSessionSnapshot? importedHistory;
  Future<Map>? Function(String op, int generation)? _control;
  Timer? _ownershipTimer;
  int _epoch = 0;
  void _watchOwnership() {
    if (_closed || _control == null) return;
    _ownershipTimer = Timer(const Duration(seconds: 8), () async {
      if (_closed) return;
      await _check();
      if (!_closed && !canControl && _turnDone == null) {
        _recoveredView = true;
        _scheduleRecovery();
      }
      _watchOwnership();
    });
  }

  @override
  bool canControl = true;
  Future<bool> _check([String op = 'inspect']) async {
    if (_control == null) return true;
    final was = canControl;
    try {
      final result = await _control!(op, _epoch);
      if (result == null) return false;
      _epoch = result['epoch'] as int;
      canControl = result['control'] == true;
    } catch (_) {
      canControl = false;
    }
    if (!canControl) _autoAllowForChat = false;
    if (was != canControl && !_closed) {
      _events.add(CapabilitiesChangedEvent(capabilities));
    }
    return canControl;
  }

  @override
  Future<bool> takeControl() => _check('takeover');

  Future<void> _bindControl(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    AgentProfile agent,
  ) async {
    try {
      final base = await HostRuntime.ensure(transport, host, auth);
      final device = await HostRuntime.identity();
      final group = HostRuntime.account(host, agent);
      _control = (op, gen) async => await HostRuntime.request(
        transport,
        host,
        auth,
        '$base control $group $device deny ${shellQuote(_threadId!)} $op $gen ${runtimeScope.startsWith('private-') ? 'private' : 'native'} ${shellQuote(_cwd)}',
      ) as Map;
      await _check();
      _watchOwnership();
    } catch (_) {
      HostRuntime.report(host, 'unavailable');
    }
  }

  final bool detachedRuntime;
  @override
  final String runtimeScope;
  RemoteSessionSnapshot? _remoteSnapshot;
  Timer? _recoveryTimer;
  bool _refreshing = false;
  List<Map<String, dynamic>> _historyCache = [];
  bool _historyLoaded = false;
  bool _refreshAgain = false;
  bool _recoveredView = false;
  final _questionRequests = <String, ({Object rpcId, String questionId})>{};
  final _waitingRequests = <Map<String, dynamic>>[];
  @override
  void attachObserver() {
    final waiting = _waitingRequests.toList();
    _waitingRequests.clear();
    for (final request in waiting) {
      _handleServerRequest(
        request['id'] as Object,
        request['method'] as String,
        request['params'],
      );
    }
  }

  @override
  PersistentSessionCapabilities get persistence =>
      PersistentSessionCapabilities(
        survivesDisconnect: detachedRuntime,
        readableHistory: detachedRuntime,
        attachRunning: detachedRuntime,
        pendingInteractions: false,
      );
  @override
  RemoteSessionSnapshot? get remoteSnapshot => _remoteSnapshot;
  @override
  Future<void> detach() => close();

  @override
  Future<void> syncAfterResume() async {
    if (_closed || !detachedRuntime || _threadId == null) return;
    final pending = _turnDone;
    if (pending != null) {
      if (_activeTurnId == null || pending.isCompleted) return;
      final response = await _call('thread/read', {'threadId': _threadId});
      if (!identical(pending, _turnDone) || pending.isCompleted) return;
      final thread = response['thread'];
      if (thread is! Map || thread['id'] != _threadId) {
        throw const LinkIssue('protocol');
      }
      final status = thread['status'];
      if (status is Map && status['type'] == 'active') return;
      // SSH can survive while the proxy misses turn/completed. Reattach to
      // resolve the outcome instead of guessing or starting another turn.
      throw const LinkIssue('unconfirmed');
    }
    _recoveredView = true;
    await refreshRemoteHistory();
  }

  @override
  Future<void> refreshRemoteHistory() async {
    if (!detachedRuntime || _closed || _threadId == null) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshAgain = false;
        final fetched = <Map<String, dynamic>>[];
        final known = _historyCache.map((t) => t['id']).toSet();
        final incremental = _historyLoaded;
        String? cursor;
        do {
          final page = await _call('thread/turns/list', {
            'threadId': _threadId,
            'itemsView': 'full',
            'sortDirection': incremental ? 'desc' : 'asc',
            'limit': 100,
            'cursor': ?cursor,
          });
          if (page['data'] is! List) throw const LinkIssue('protocol');
          for (final t in page['data'] as List) {
            if (t is Map) {
              fetched.add(Map<String, dynamic>.from(t));
            }
          }
          cursor = page['nextCursor'] as String?;
          if (incremental && fetched.any((t) => known.contains(t['id']))) {
            cursor = null;
          }
        } while (cursor != null);
        final ordered = incremental ? fetched.reversed.toList() : fetched;
        final replacements = {for (final t in ordered) t['id']: t};
        final turns = <Map<String, dynamic>>[
          for (final previous in _historyCache)
            replacements.remove(previous['id']) ?? previous,
          ...replacements.values,
        ];
        _historyCache = turns;
        _historyLoaded = true;
        final current = await _call('thread/read', {'threadId': _threadId});
        final thread = current['thread'] as Map;
        final rawStatus = thread['status'];
        final active = rawStatus is Map && rawStatus['type'] == 'active';
        final flags = rawStatus is Map
            ? rawStatus['activeFlags'] as List? ?? const []
            : const [];
        final state = !active
            ? RemoteExecutionState.idle
            : flags.contains('waitingOnApproval')
            ? RemoteExecutionState.waitingApproval
            : flags.contains('waitingOnUserInput')
            ? RemoteExecutionState.waitingInput
            : RemoteExecutionState.running;
        final activeTurn = turns.where((t) => t['status'] == 'inProgress');
        _activeTurnId = activeTurn.isEmpty
            ? null
            : activeTurn.last['id'] as String?;
        // A second observation catches completion racing the history page.
        if (!active && activeTurn.isNotEmpty && !_refreshAgain) {
          _refreshAgain = true;
        }
        _remoteSnapshot = RemoteSessionSnapshot(
          sessionId: _threadId!,
          state: state,
          turns: turns,
        );
        if (_recoveredView && !_events.isClosed) {
          _events.add(RemoteSnapshotEvent(_remoteSnapshot!));
        }
        // Do not spin on a backend whose turn history trails its live status.
        if (_refreshAgain) {
          _refreshAgain = false;
          _scheduleRecovery();
        }
      } while (_refreshAgain && !_closed);
    } finally {
      _refreshing = false;
    }
  }

  void _scheduleRecovery() {
    if (!detachedRuntime || !_recoveredView || _closed) return;
    _recoveryTimer ??= Timer(const Duration(milliseconds: 350), () {
      _recoveryTimer = null;
      unawaited(
        refreshRemoteHistory().catchError((Object _) {
          if (_closed) return;
          final old = _remoteSnapshot;
          if (old != null) {
            _remoteSnapshot = RemoteSessionSnapshot(
              sessionId: old.sessionId,
              state: RemoteExecutionState.unknown,
              turns: old.turns,
              stale: true,
              observedAt: old.observedAt,
            );
            _events.add(RemoteSnapshotEvent(_remoteSnapshot!));
          }
        }),
      );
    });
  }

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
    this.detachedRuntime = false,
    this.runtimeScope = '',
  }) : _threadId =
           resumeThreadId != null && _safeRemoteId.hasMatch(resumeThreadId)
           ? resumeThreadId
           : null {
    if (resumeThreadId != null && !_safeRemoteId.hasMatch(resumeThreadId)) {
      throw const LinkIssue('protocol');
    }
    _errSub = _channel.stderr.listen((_) {}, onError: (Object _) {});
    _sub = jsonlObjects(_channel.stdout, maxBytes: 16 * 1024 * 1024).listen(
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

  PhoneBridge? _phone;
  Future<void> _initialize() async {
    final hello = await _call('initialize', {
      if (_catalog != null || _phone != null)
        'capabilities': {'experimentalApi': true},
      'clientInfo': {'name': 'agent-chat-flutter', 'version': '0.3.0'},
    }, const Duration(seconds: 10));

    _write({'method': 'initialized', 'params': <String, dynamic>{}});
    if (_catalog != null) {
      _server = hello['userAgent']?.toString() ?? '';
      await _syncIdentity();
    }
  }

  @override
  Future<AgentQuotaSnapshot?> refreshQuota() async {
    final revision = _quotaRevision;
    final account = await _call('account/read', {'refreshToken': false});
    final details = account['account'];
    if (details is! Map || details['type'] != 'chatgpt') return null;
    final response = await _call('account/rateLimits/read', {});
    if (revision != _quotaRevision) return null;
    return AgentQuotaSnapshot.codex(response, plan: details['planType']);
  }

  String _server = '';
  String _catalogScope = '';
  String? _directoryIdentity;
  int _identityVersion = 0;
  Future<void> _syncIdentity() async {
    final target = _catalog;
    if (target == null || _closed) return;
    final version = ++_identityVersion;
    String next;
    String? identity;
    try {
      final result = await _call('account/read', {
        'refreshToken': false,
      }, const Duration(seconds: 4));
      final account = result['account'];
      if (account is! Map ||
          account['email'] == null && account['id'] == null) {
        throw const LinkIssue('auth');
      }
      identity = sha256
          .convert(utf8.encode(jsonEncode([account['id'], account['email']])))
          .toString();
      next = sha256
          .convert(utf8.encode(jsonEncode([target.key, _server, account])))
          .toString();
    } catch (_) {
      next = HostRuntime.nonce();
    }
    if (_closed || version != _identityVersion) return;
    if (_catalogScope.isNotEmpty && _catalogScope != next) {
      CatalogReads.shared.invalidate(target.host.poolKey, scope: _catalogScope);
      CatalogReads.shared.invalidate(
        target.host.poolKey,
        scope: '$_catalogScope:preview',
      );
    }
    _directoryIdentity = identity;
    _catalogScope = next;
  }

  AgentQuotaTarget? _catalog;
  int _quotaRevision = 0;
  final _progress = <String, String>{};
  TokenUsageSnapshot? _threadUsage;
  TokenUsageSnapshot? _turnStartUsage;

  Future<void> start({BackendDefaults? defaults}) async {
    _phone = PhoneBridge.opening;
    await _initialize();

    // Fetch live model catalog + per-model reasoning efforts.
    try {
      Future<Map<String, dynamic>> fetch() => _call('model/list', {
        'includeHidden': false,
        'limit': 100,
      }, const Duration(seconds: 10));
      final target = _catalog;
      final listRes = target == null
          ? await fetch()
          : await CatalogReads.shared.read((
              host: target.host.poolKey,
              scope: _catalogScope,
              kind: CatalogKind.models,
            ), fetch);
      _parseModelList(listRes);
    } catch (_) {}

    if (_catalog != null) {
      try {
        final result = await _call(
          'collaborationMode/list',
          {},
          const Duration(seconds: 4),
        );
        _planSupported = (result['data'] as List).any(
          (v) => v['mode'] == 'plan',
        );
      } catch (_) {}
      _capabilities = _capabilities.copyWith(
        supportsPlanMode: _planSupported,
        modes: kCodexDefaultModes
            .where((m) => m.id == 'auto' || (m.id == 'plan' && _planSupported))
            .toList(),
      );
    }
    final desiredModel = defaults?.modelId ?? _capabilities.currentModelId;
    final desiredEffort = defaults?.effortId ?? _capabilities.currentEffortId;

    if (_threadId != null) {
      // Losing a saved thread must never silently create a replacement.
      final resumed = await _call('thread/resume', {
        'threadId': _threadId,
        if (detachedRuntime) 'excludeTurns': true,
      });
      final thread = resumed['thread'];
      if (thread is Map && thread['id'] != null && thread['id'] != _threadId) {
        throw const LinkIssue('protocol');
      }
      if (!detachedRuntime && thread is Map && thread['turns'] is List) {
        importedHistory = RemoteSessionSnapshot(
          sessionId: _threadId!,
          state: RemoteExecutionState.idle,
          turns: (thread['turns'] as List)
              .whereType<Map>()
              .map(Map<String, dynamic>.from)
              .toList(),
        );
      }
      if (detachedRuntime) {
        _recoveredView = true;
        await refreshRemoteHistory();
      }
    }
    if (_threadId == null) {
      _threadUsage = const TokenUsageSnapshot();
      _phone?.bind(this);
      final res = await _call('thread/start', {
        if (_phone != null) 'dynamicTools': [PhoneBridge.spec],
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
      // Native Codex does not materialize a new thread until its first input.
      // Only that precise new-thread condition is empty history, never a failed
      // resume, an unsupported method, or an unreadable existing transcript.
      if (detachedRuntime) {
        try {
          await refreshRemoteHistory();
        } on CodexRpcFailure catch (error) {
          if (error.code != -32600 ||
              !error.message.contains(
                'is not materialized yet; thread/turns/list is unavailable before first user message',
              )) {
            rethrow;
          }
          _remoteSnapshot = RemoteSessionSnapshot(
            sessionId: tid,
            state: RemoteExecutionState.idle,
            turns: const [],
          );
        }
      }
    }

    _restrictWrites = defaults?.modeId == 'read-only';
    if (desiredModel != null ||
        desiredEffort != null ||
        defaults?.modeId != null) {
      _updateCapabilities(
        _capabilities.copyWith(
          currentModelId: desiredModel,
          currentEffortId: desiredEffort,
          currentModeId: defaults?.modeId == 'plan' && _planSupported
              ? 'plan'
              : 'auto',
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
      final tiers = raw['serviceTiers'];
      if (tiers is List &&
          tiers.whereType<Map>().any((m) => m['id'] == 'priority')) {
        _fastModels.add(id);
      }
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
    if (modelId != _capabilities.currentModelId) _fastModel = null;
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
        nextEffort = target.defaultEffortId ?? target.supportedEfforts.first.id;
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
    if (!canControl ||
        _turnDone != null ||
        !const {'auto', 'plan', 'read-only'}.contains(modeId) ||
        (_catalog != null && modeId == 'plan' && !_planSupported)) {
      throw const LinkIssue('protocol');
    }
    if (modeId == 'read-only' || readOnly) {
      _restrictWrites = true;
      _autoAllowForChat = false;
    }
    _updateCapabilities(
      _capabilities.copyWith(
        currentModeId: modeId == 'read-only' ? 'auto' : modeId,
      ),
    );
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
    if (_control != null && !await _check()) return;
    final rpcId = _pendingApprovals.remove(requestId);
    if (rpcId == null || _closed) return;
    if (readOnly) decision = PermissionDecision.deny;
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
  Future<void> answerQuestion(String requestId, List<String> answers) async {
    if (_control != null && !await _check()) return;
    final pending = _questionRequests.remove(requestId);
    if (pending == null || _closed) return;
    _write({
      'id': pending.rpcId,
      'result': {
        'answers': {
          pending.questionId: {'answers': answers},
        },
      },
    });
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    if (_closed ||
        _threadId == null ||
        _turnDone != null ||
        (detachedRuntime &&
            _remoteSnapshot != null &&
            _remoteSnapshot!.state != RemoteExecutionState.idle)) {
      throw const LinkIssue('prompt');
    }
    if (input.reviewChanges &&
        (!canReview ||
            input.inlineImages.isNotEmpty ||
            input.references.isNotEmpty ||
            input.stagedFiles.isNotEmpty ||
            input.text != '/review')) {
      throw const LinkIssue('prompt');
    }
    final referenceScope = _catalogScope;
    final refs = input.text.contains('@{')
        ? await _references(input.text)
        : const <Map<String, dynamic>>[];
    if (_control != null && !await _check()) throw const LinkIssue('busy');
    if (_closed ||
        _turnDone != null ||
        (refs.isNotEmpty && referenceScope != _catalogScope)) {
      throw const LinkIssue('invalidAgent');
    }
    _recoveredView = false;
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    onSessionBound?.call(_threadId!);
    _delta = onDelta;
    final done = Completer<String>();
    _turnDone = done;
    unawaited(done.future.then<void>((_) {}, onError: (Object _) {}));

    final promptText = input.promptTextWithFileRefs.replaceAllMapped(
      RegExp(r'@\{(?:skills|apps):([^}]+)#[0-9a-f]{12}\}'),
      (m) => '\$${m[1]}',
    );
    final items = <Map<String, dynamic>>[
      if (promptText.isNotEmpty) {'type': 'text', 'text': promptText},
      ...refs,
      for (final img in input.inlineImages)
        {'type': 'image', 'url': img.dataUrl},
    ];

    try {
      _progress.clear();
      _turnStartUsage = _threadUsage;
      final plan = _capabilities.currentModeId == 'plan' && _planSupported;
      _reviewResult = null;
      _receivedText = false;
      final res = input.reviewChanges
          ? await _call('review/start', {
              'threadId': _threadId,
              'delivery': 'inline',
              'target': {'type': 'uncommittedChanges'},
            }, const Duration(seconds: 30))
          : await _call('turn/start', {
              if (_fastModel != null &&
                  _fastModel == _capabilities.currentModelId)
                'serviceTierForTurn': 'priority',
              if (plan || _planUsed)
                'collaborationMode': {
                  'mode': plan ? 'plan' : 'default',
                  'settings': {
                    'model':
                        _pendingModelOverride ?? _capabilities.currentModelId,
                    'reasoning_effort':
                        _pendingEffortOverride ?? _capabilities.currentEffortId,
                    'developer_instructions': null,
                  },
                },
              'threadId': _threadId,
              'input': items,
              if (readOnly) ...{
                'approvalPolicy': 'never',
                'sandboxPolicy': {'type': 'readOnly'},
              },
              'model': ?_pendingModelOverride,
              'effort': ?_pendingEffortOverride,
            }, const Duration(seconds: 30));
      if (!input.reviewChanges) {
        _planUsed = plan;
        _pendingModelOverride = null;
        _pendingEffortOverride = null;
      }
      _activeTurnId =
          res['turnId']?.toString() ??
          (res['turn'] is Map ? (res['turn'] as Map)['id']?.toString() : null);
      if (detachedRuntime && _activeTurnId != null) {
        _events.add(RemoteTurnAcceptedEvent(_activeTurnId!));
      }
      return detachedRuntime
          ? await done.future
          : await done.future.timeout(const Duration(minutes: 5));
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
    if (_control != null && !await _check()) return false;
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
      final error = msg['error'];
      waiting.completeError(
        CodexRpcFailure(
          error is Map ? (error['code'] as int? ?? -1) : -1,
          error is Map ? error['message']?.toString() ?? '' : '',
        ),
      );
    } else {
      final res = msg['result'];
      waiting.complete(res is Map<String, dynamic> ? res : <String, dynamic>{});
    }
  }

  void _handleServerRequest(Object rpcId, String method, dynamic params) {
    if (detachedRuntime && !_events.hasListener && !strictDenyPermissions) {
      _waitingRequests.add({'id': rpcId, 'method': method, 'params': params});
      return;
    }
    final map = params is Map ? params : const {};
    if (map['threadId'] != null && map['threadId'] != _threadId) {
      _write({
        'id': rpcId,
        'error': {'code': -32600, 'message': 'Wrong thread'},
      });
      return;
    }
    if (method == 'item/tool/call' && map['tool'] == PhoneBridge.name) {
      final turn = _activeTurnId;
      unawaited(() async {
        final link = _phone;
        final text =
            link != null &&
                turn != null &&
                map['threadId'] == _threadId &&
                map['turnId'] == turn &&
                !strictDenyPermissions
            ? await link.request(
                '$turn/${map["callId"] ?? rpcId}',
                map['arguments'],
              )
            : null;
        if (_closed) return;
        final ok = text != null && link?.valid == true && turn == _activeTurnId;
        _write({
          'id': rpcId,
          'result': {
            'success': ok,
            'contentItems': [
              {'type': 'inputText', 'text': ok ? text : 'Unavailable'},
            ],
          },
        });
      }());
      return;
    }
    if (method == 'item/permissions/requestApproval') {
      // Granular permission grants need their own UI; never send a broad accept.
      _write({
        'id': rpcId,
        'result': {'permissions': <String, dynamic>{}, 'scope': 'turn'},
      });
      return;
    }
    if (method == 'item/tool/requestUserInput' ||
        method == 'tool/requestUserInput') {
      final questions = map['questions'];
      if (questions is List &&
          questions.length == 1 &&
          questions.first is Map) {
        final q = questions.first as Map;
        final key = 'codex-question-$rpcId';
        _questionRequests[key] = (rpcId: rpcId, questionId: q['id'].toString());
        _events.add(
          QuestionPromptEvent(
            PendingQuestion(
              requestId: key,
              prompt: q['question']?.toString() ?? '',
              options: (q['options'] as List? ?? const [])
                  .whereType<Map>()
                  .map(
                    (o) => QuestionChoice(
                      id: o['label'].toString(),
                      label: o['label'].toString(),
                      description: o['description']?.toString(),
                    ),
                  )
                  .toList(),
            ),
          ),
        );
        return;
      }
      _write({
        'id': rpcId,
        'error': {
          'code': -32601,
          'message': 'Multiple questions are not supported by this client',
        },
      });
      return;
    }
    if (method.contains('Approval') ||
        method.contains('approval') ||
        method.contains('permission')) {
      if (readOnly || !_events.hasListener) {
        _write({
          'id': rpcId,
          'result': {'decision': 'decline'},
        });
        return;
      }
      if (_control == null &&
          _autoAllowForChat &&
          map['kind'] != 'humanCommand') {
        _write({
          'id': rpcId,
          'result': {'decision': 'accept'},
        });
        return;
      }
      final key = 'codex-perm-$rpcId';
      _pendingApprovals[key] = rpcId;
      _events.add(
        PermissionRequestEvent(
          PendingPermission(
            requestId: key,
            requiresHumanDecision: map['kind'] == 'humanCommand',
            title: map['title']?.toString() ?? 'Allow Codex action?',
            commandOrPath:
                map['command']?.toString() ?? map['path']?.toString() ?? method,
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
    if (map['threadId'] != null && map['threadId'] != _threadId) return;
    if (method == 'error' && map['willRetry'] == true) return;
    if (method == 'skills/changed' && _catalog != null) {
      CatalogReads.shared.invalidate(
        _catalog!.host.poolKey,
        scope: _catalogScope,
        kind: CatalogKind.skills,
      );
      return;
    }
    if (method == 'turn/diff/updated' && map['diff'] is String) {
      final diff = map['diff'] as String;
      if (diff.length <= 512 * 1024) {
        final files = <FileDiffSummary>[];
        for (final part in diff.split(
          RegExp(r'(?=^diff --git )', multiLine: true),
        )) {
          if (!part.startsWith('diff --git ')) continue;
          final lines = const LineSplitter().convert(part);
          final path = RegExp(r'^diff --git a/.+ b/(.+)$')
              .firstMatch(lines.first)
              ?.group(1);
          if (path == null) continue;
          files.add(
            FileDiffSummary(
              path: path,
              addedLines: lines
                  .where((l) => l.startsWith('+') && !l.startsWith('+++ '))
                  .length,
              removedLines: lines
                  .where((l) => l.startsWith('-') && !l.startsWith('--- '))
                  .length,
              unifiedDiff: part,
              isNew: lines.contains('--- /dev/null'),
            ),
          );
        }
        if (files.isNotEmpty) _events.add(TurnDiffSummaryEvent(files));
      }
      return;
    }
    if (method == 'turn/plan/updated' && map['plan'] is List) {
      for (final step in (map['plan'] as List).whereType<Map>()) {
        _events.add(
          ToolCallUpdateEvent(
            ToolCallState(
              id: 'plan-${map['turnId']}-${step['step']}',
              verb: 'Plan',
              summary: step['step'].toString(),
              status: step['status'] == 'completed'
                  ? ToolCallStatus.completed
                  : ToolCallStatus.running,
            ),
          ),
        );
      }
      return;
    }
    if (method == 'app/list/updated' && _catalog != null) {
      CatalogReads.shared.invalidate(
        _catalog!.host.poolKey,
        scope: '$_catalogScope:preview',
        kind: CatalogKind.apps,
      );
      CatalogReads.shared.invalidate(
        _catalog!.host.poolKey,
        scope: _catalogScope,
        kind: CatalogKind.apps,
      );
    }
    if (method == 'account/updated') {
      if (_catalogScope.isNotEmpty) unawaited(_syncIdentity());
      _quotaRevision++;
      _events.add(const AgentQuotaEvent(null));
      return;
    }
    if (method == 'account/rateLimits/updated') {
      _events.add(AgentQuotaEvent(AgentQuotaSnapshot.codex(map)));
      return;
    }
    if (method == 'thread/tokenUsage/updated') {
      final usage = map['tokenUsage'];
      if (usage is! Map) return;
      final total = _parseCodexUsage(usage['total']);
      if (total == null) return;
      _threadUsage = total;
      final baseline = _turnStartUsage;
      final last = _parseCodexUsage(usage['last']);
      final totalKnown =
          baseline != null &&
          _turnDone != null &&
          total.inputTokens >= baseline.inputTokens &&
          total.outputTokens >= baseline.outputTokens;
      final window = usage['modelContextWindow'];
      if (!totalKnown && last != null && window is int && window > 0) {
        _events.add(
          UsageUpdateEvent(
            TokenUsageSnapshot(
              contextUsed: last.totalTokens,
              contextWindow: window,
              estimated: true,
            ),
          ),
        );
      }
      if (totalKnown) {
        _events.add(
          UsageUpdateEvent(
            TokenUsageSnapshot(
              inputTokens: total.inputTokens - baseline.inputTokens,
              outputTokens: total.outputTokens - baseline.outputTokens,
              cacheReported:
                  total.hasCache &&
                  (baseline.inputTokens == 0 || baseline.hasCache) &&
                  total.cachedTokens >= baseline.cachedTokens,
              estimated: true,
              cachedTokens: (baseline.inputTokens == 0 || baseline.hasCache)
                  ? (total.cachedTokens - baseline.cachedTokens).clamp(
                      0,
                      total.inputTokens - baseline.inputTokens,
                    )
                  : 0,
              contextUsed: last?.totalTokens,
              contextWindow: window is int ? window : null,
            ),
            turnTotals: true,
          ),
        );
      }
      return;
    }
    if (method == 'serverRequest/resolved') {
      final requestId = map['requestId'];
      final permissionKey = 'codex-perm-$requestId';
      final questionKey = 'codex-question-$requestId';
      _pendingApprovals.remove(permissionKey);
      _questionRequests.remove(questionKey);
      _waitingRequests.removeWhere((r) => r['id'] == requestId);
      _events.add(InteractionResolvedEvent(permissionKey));
      _events.add(InteractionResolvedEvent(questionKey));
    }
    if (_recoveredView) {
      _scheduleRecovery();
      return;
    }
    if (method == 'item/agentMessage/delta' ||
        method == 'response.output_text.delta') {
      final delta = map['delta']?.toString() ?? '';
      if (delta.isNotEmpty) {
        _receivedText = true;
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
    if (const {
          'item/commandExecution/outputDelta',
          'item/fileChange/outputDelta',
          'item/mcpToolCall/progress',
        }.contains(method) &&
        map['itemId'] is String) {
      final id = map['itemId'] as String;
      final delta = map['delta'] ?? map['message'];
      if (delta is String && !_events.isClosed) {
        final output = RunProtocol.safe('${_progress[id] ?? ""}$delta')!;
        _progress[id] = output;
        _events.add(
          ToolCallUpdateEvent(
            ToolCallState(id: id, verb: 'Tool', summary: '', output: output),
          ),
        );
      }
      return;
    }
    if (method == 'item/started' || method == 'item/completed') {
      final item = map['item'];
      if (item is Map) {
        final type = item['type']?.toString() ?? '';
        if (method == 'item/completed' &&
            type == 'exitedReviewMode' &&
            !_receivedText &&
            item['review'] is String) {
          _reviewResult = item['review'] as String;
        }
        if (const {
              'imageView',
              'commandExecution',
              'fileChange',
              'mcpToolCall',
              'dynamicToolCall',
              'webSearch',
              'contextCompaction',
              'collabAgentToolCall',
              'imageGeneration',
            }.contains(type) &&
            item['id'] != null &&
            !_events.isClosed) {
          final end = method == 'item/completed';
          if (end) _progress.remove(item['id']);
          _events.add(ToolCallUpdateEvent(RunProtocol.codex(item, end)));
        }
      }
      return;
    }
    if (method == 'turn/completed') {
      if (_turnDone != null && !_turnDone!.isCompleted) {
        final status =
            (map['turn'] is Map ? map['turn']['status'] : map['status'])
                ?.toString() ??
            'end_turn';
        final review = _reviewResult;
        if (!_receivedText && review != null && review.isNotEmpty) {
          _receivedText = true;
          _delta?.call(review);
          if (!_events.isClosed) _events.add(TextDeltaEvent(review));
        }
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
    await _phone?.close();
    if (_closed) return;
    _closed = true;
    _ownershipTimer?.cancel();
    _recoveryTimer?.cancel();
    _waitingRequests.clear();
    _questionRequests.clear();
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
    final baseArgs = normalizeProtocolArgs(
      BackendProtocol.codexJsonl,
      _agent.args,
    );
    final args = <String>[
      ...baseArgs,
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
    final stagedImages = input.stagedFiles
        .where((f) => f.isImage)
        .map((f) => f.remotePath)
        .toList();
    final nonImageFiles = input.stagedFiles.where((f) => !f.isImage).toList();
    final prompt = AgentTurnInput(
      text: input.text,
      stagedFiles: nonImageFiles,
      references: input.references,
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

      await for (final event in jsonlObjects(
        channel.stdout,
      ).timeout(turnTimeout)) {
        final foundId = _extractThreadId(event);
        if (foundId != null &&
            _safeRemoteId.hasMatch(foundId) &&
            foundId != _threadId) {
          _threadId = foundId;
          onSessionBound?.call(foundId);
          if (!_events.isClosed) _events.add(SessionBoundEvent(foundId));
        }

        final type = event['type']?.toString() ?? '';
        if (type == 'turn.completed') {
          final usage = _parseCodexUsage(event['usage']);
          if (usage != null && !_events.isClosed) {
            _events.add(UsageUpdateEvent(usage, turnTotals: true));
          }
        }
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
      if (delta is Map && delta['text'] is String) {
        return delta['text'] as String;
      }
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

class CodexAdapter implements AgentBackendAdapter, RuntimeDiscovery {
  @override
  Future<bool> hasRunningService(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  ) => const NativeCodexRuntimeProvider().isRunning(
    transport,
    host,
    credential,
    agent,
  );

  final bool preferAppServer;

  const CodexAdapter({this.preferAppServer = true});

  @override
  BackendProtocol get protocol => BackendProtocol.codexJsonl;

  Future<AgentQuotaSnapshot?> probeQuota({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
  }) async {
    final TransportChannel channel;
    if (agent.persistentSessions) {
      channel = await const NativeCodexRuntimeProvider().connect(
        transport,
        host,
        credential,
        agent,
      );
    } else {
      channel = await transport.openCommand(
        host,
        credential,
        buildAgentExecCommand(
          cwd: agent.cwd,
          executable: agent.executable,
          args: [...normalizeProtocolArgs(protocol, agent.args), 'app-server'],
          extraPath: host.extraPath,
          envVars: {...host.envVars, ...agent.envVars},
        ),
      );
    }
    final session = CodexAppServerSession(
      channel,
      agent.cwd,
      strictDenyPermissions: true,
    );
    try {
      await session._initialize();
      return await session.refreshQuota();
    } finally {
      await session.close();
    }
  }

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

    if (agent.persistentSessions) {
      final channel = await const NativeCodexRuntimeProvider().connect(
        transport,
        host,
        credential,
        agent,
      );
      final session = CodexAppServerSession(
        channel,
        agent.cwd,
        resumeThreadId: resumeSessionId,
        strictDenyPermissions: strictDenyPermissions,
        detachedRuntime: true,
        runtimeScope: const NativeCodexRuntimeProvider().scopeIdentity(
          host,
          agent,
        ),
      );
      try {
        session._bindCatalog(transport, host, credential, agent);
        await session.start(defaults: defaults);
        await session._bindControl(transport, host, credential, agent);
        return session;
      } catch (_) {
        await session.close();
        rethrow;
      }
    }

    if (preferAppServer) {
      try {
        final baseArgs = normalizeProtocolArgs(
          BackendProtocol.codexJsonl,
          agent.args,
        );
        final cmd = buildAgentExecCommand(
          cwd: agent.cwd,
          executable: agent.executable,
          args: [...baseArgs, 'app-server'],
          extraPath: host.extraPath,
          envVars: {...host.envVars, ...agent.envVars},
        );
        final ch = await transport.openCommand(host, credential, cmd);
        final session = CodexAppServerSession(
          ch,
          agent.cwd,
          resumeThreadId: resumeSessionId,
          strictDenyPermissions: strictDenyPermissions,
        );
        try {
          session._bindCatalog(transport, host, credential, agent);
          await session.start(defaults: defaults);
          return session;
        } catch (_) {
          await session.close();
          if (resumeSessionId != null) rethrow;
        }
      } catch (_) {
        if (resumeSessionId != null) rethrow;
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

TokenUsageSnapshot? _parseCodexUsage(Object? raw) {
  if (raw is! Map) return null;
  final input = raw['inputTokens'] ?? raw['input_tokens'];
  final output = raw['outputTokens'] ?? raw['output_tokens'];
  final cached = raw['cachedInputTokens'] ?? raw['cached_input_tokens'];
  if (input is! int || output is! int || input < 0 || output < 0) return null;
  return TokenUsageSnapshot(
    inputTokens: input,
    outputTokens: output,
    cacheReported: cached is int,
    cachedTokens: cached is int ? cached.clamp(0, input) : 0,
  );
}
