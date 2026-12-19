import '../transport/catalog_reads.dart';
import '../remote/session_channel.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';

import '../backends/agent_adapter.dart';
import '../backends/codex_runtime.dart';
import '../backends/host_runtime.dart' as deployment;
import '../transport/chat_transport.dart';
import '../backends/discovery_registry.dart';
import '../backends/remote_env_prefix.dart';
import '../backends/remote_file_staging.dart';
import '../core/errors.dart';
import '../demo/demo_sandbox.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/connection_metrics.dart';
import '../domain/custom_agent_profile.dart';
import '../domain/host_profile.dart';
import '../remote/remote_fs_service.dart';
import '../storage/capabilities_cache_store.dart';
import '../storage/preferences_store.dart';
import '../storage/secure_credentials_store.dart';
import '../transport/transport_registry.dart';
import '../transport/ssh/ssh_transport.dart';
import 'permission_policy_controller.dart';

enum LinkStepStatus { pending, running, ok, failed }

enum HostLinkState { offline, connecting, connected, reconnecting, error }

class HostRuntime {
  HostProfile host;
  List<AgentProfile> candidates;
  LatencySnapshot? latency;
  HostLinkState state;
  String? errorStage;
  int reconnectAttempt = 0;

  HostRuntime({
    required this.host,
    List<AgentProfile>? candidates,
    this.latency,
    this.state = HostLinkState.offline,
    this.errorStage,
  }) : candidates = candidates ?? [];
}

class LinkProgressStep {
  final String id;
  final LinkStepStatus status;
  final int? elapsedMs;
  final String? detail;

  const LinkProgressStep({
    required this.id,
    this.status = LinkStepStatus.pending,
    this.elapsedMs,
    this.detail,
  });

  LinkProgressStep copyWith({
    LinkStepStatus? status,
    int? elapsedMs,
    String? detail,
  }) => LinkProgressStep(
    id: id,
    status: status ?? this.status,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    detail: detail ?? this.detail,
  );
}

class ConnectionController extends ChangeNotifier {
  final TransportRegistry transports;
  final BackendAdapterRegistry adapters;
  final DiscoveryRegistry discovery;
  final RemoteFileStaging fileStaging;
  final PreferencesStore prefs;
  final SecureCredentialsStore secureCredentials;
  final CapabilitiesCacheStore capabilitiesCache;
  final PermissionPolicyController permissionPolicy;

  final Map<String, HostProfile> savedHosts = {};
  final List<AgentProfile> candidates = [];
  final List<CustomAgentConfig> customAgents = [];
  final Map<String, AgentBackendConfig> backendConfigs = {};

  /// Per-host live runtime registry enabling concurrent multi-host sessions.
  final Map<String, HostRuntime> _hostRuntimes = {};

  HostProfile? verifiedHost;
  AgentProfile? selectedAgent;
  AgentSession? activeSession;
  AgentCapabilities currentCapabilities = AgentCapabilities.empty;
  BackendDefaults currentDefaults = const BackendDefaults();
  AuthCredential _activeCredential = const AuthCredential.none();
  final Map<String, AuthCredential> _hostCredentials = {};
  final Set<String> _storedCredentialKeys = {};

  List<LinkProgressStep> linkProgress = const [];
  bool autoReconnectLastHost = true;
  String? lastHostKey;
  Map<String, String>? lastAgentHint;

  // Automatic reconnection state (exponential backoff, bounded retries).
  static const List<Duration> defaultReconnectDelays = [
    Duration(milliseconds: 600),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
  ];

  final List<Duration> reconnectDelays;
  bool isAutoReconnecting = false;
  int reconnectAttempt = 0;
  String? reconnectHostKey;
  bool reconnectExhausted = false;

  /// Invoked after automatic SSH reconnection succeeds for [hostKey] so the
  /// active conversation can automatically re-attach its Agent session.
  Future<bool> Function(String hostKey)? onReconnectResumeAgent;

  String phase = 'offline';
  String? errorStage;
  String? observedFingerprint;
  LatencySnapshot? latency;
  bool busy = false;
  bool storageIssue = false;
  bool isDemoMode = false;
  Duration _demoStepDelay = const Duration(milliseconds: 35);

  int _revision = 0;
  final Map<String, int> _hostRequests = {};
  final Set<String> _connectingHosts = {};
  int _focusRevision = 0;
  String? _focusRequestHostKey;
  int _reconnectGen = 0;
  final Map<String, int> _reconnectVersions = {};
  bool _disposed = false;
  String? _pausedHostKey;
  final Set<String> _resumeHostKeys = {};
  bool _wasAgentOnlineBeforePause = false;
  final Map<String, Future<bool>> _inflightReconnects = {};
  StreamSubscription<String>? _lostSub;

  // Short-lived workspace file cache for `@` mention picker (15s TTL).
  List<String> _cachedFiles = const [];
  DateTime? _cachedFilesAt;
  String? _cachedFilesScope;

  ConnectionController({
    TransportRegistry? transports,
    BackendAdapterRegistry? adapters,
    DiscoveryRegistry? discovery,
    RemoteFileStaging? fileStaging,
    PreferencesStore? prefs,
    SecureCredentialsStore? secureCredentials,
    CapabilitiesCacheStore? capabilitiesCache,
    PermissionPolicyController? permissionPolicy,
    this.reconnectDelays = defaultReconnectDelays,
  }) : transports = transports ?? TransportRegistry(),
       adapters = adapters ?? BackendAdapterRegistry(),
       discovery = discovery ?? const DiscoveryRegistry(),
       fileStaging = fileStaging ?? const RemoteFileStaging(),
       prefs = prefs ?? PreferencesStore(),
       secureCredentials = secureCredentials ?? SecureCredentialsStore(),
       capabilitiesCache = capabilitiesCache ?? CapabilitiesCacheStore(),
       permissionPolicy = permissionPolicy ?? PermissionPolicyController() {
    final transport = this.transports.resolve(TransportKind.ssh);
    if (transport is SshTransport) {
      transport.pool.resolveJump = (key) => savedHosts[key];
      transport.pool.jumpCredential = credentialForHost;
    }
    _lostSub = this.transports
        .resolve(TransportKind.ssh)
        .onConnectionLost
        .listen(_handleTransportDrop);
  }

  String get currentPassword => _activeCredential.password ?? '';

  AuthCredential get currentCredential => _activeCredential;

  bool hasCachedPassword(String hostKey) =>
      _hostCredentials[hostKey]?.hasSecret ?? false;

  String? cachedPasswordFor(String hostKey) =>
      _hostCredentials[hostKey]?.password;

  AuthCredential? cachedCredentialFor(String hostKey) =>
      _hostCredentials[hostKey];

  bool hasSavedCredentialFor(String hostKey) =>
      _storedCredentialKeys.contains(hostKey);

  bool hasAnyCredentialFor(String hostKey) =>
      hasCachedPassword(hostKey) || hasSavedCredentialFor(hostKey);

  int get reconnectMaxAttempts => reconnectDelays.length;

  bool isHostConnected(String hostKey) =>
      _hostRuntimes[hostKey]?.state == HostLinkState.connected ||
      (verifiedHost?.hostKey == hostKey && phase != 'offline');

  bool isHostReconnecting(String hostKey) =>
      (isAutoReconnecting && reconnectHostKey == hostKey) ||
      _hostRuntimes[hostKey]?.state == HostLinkState.reconnecting;

  HostLinkState hostLinkState(String hostKey) {
    if (isAutoReconnecting && reconnectHostKey == hostKey) {
      return HostLinkState.reconnecting;
    }
    final rt = _hostRuntimes[hostKey];
    if (rt != null) return rt.state;
    if (verifiedHost?.hostKey == hostKey) {
      return phase == 'offline'
          ? HostLinkState.offline
          : HostLinkState.connected;
    }
    return HostLinkState.offline;
  }

  List<AgentProfile> candidatesForHost(String hostKey) {
    final rt = _hostRuntimes[hostKey];
    if (rt != null && rt.candidates.isNotEmpty) {
      return List.unmodifiable(rt.candidates);
    }
    if (verifiedHost?.hostKey == hostKey) {
      return List.unmodifiable(candidates);
    }
    final saved = savedHosts[hostKey];
    return saved == null ? const [] : _buildMergedCandidates(saved, const []);
  }

  LatencySnapshot? latencyForHost(String hostKey) =>
      _hostRuntimes[hostKey]?.latency ??
      (verifiedHost?.hostKey == hostKey ? latency : null);

  List<HostProfile> get connectedHosts {
    final out = <HostProfile>[];
    final seen = <String>{};
    for (final rt in _hostRuntimes.values) {
      if (rt.state == HostLinkState.connected && seen.add(rt.host.hostKey)) {
        out.add(rt.host);
      }
    }
    final active = verifiedHost;
    if (active != null && phase != 'offline' && seen.add(active.hostKey)) {
      out.add(active);
    }
    return out;
  }

  int get connectedHostCount => connectedHosts.length;

  HostProfile? resolveHost(String? hostKey) {
    if (hostKey == null || hostKey.isEmpty) return verifiedHost;
    if (verifiedHost?.hostKey == hostKey) return verifiedHost;
    return _hostRuntimes[hostKey]?.host ?? savedHosts[hostKey];
  }

  /// Resolve credentials for an explicit target; never borrow the UI focus.
  Future<AuthCredential> credentialForHost(HostProfile host) async {
    final current = resolveHost(host.hostKey);
    if (current == null || current.poolKey != host.poolKey) {
      throw StateError('Host is unavailable or its identity changed');
    }
    final cached = _hostCredentials[host.hostKey];
    if (cached != null && cached.hasSecret) return cached;
    if (verifiedHost?.hostKey == host.hostKey && _activeCredential.hasSecret) {
      return _activeCredential;
    }
    if (current.rememberCredentials) {
      final stored = await secureCredentials.read(host.hostKey);
      final afterRead = resolveHost(host.hostKey);
      if (afterRead == null || afterRead.poolKey != host.poolKey) {
        throw StateError('Host removed or identity changed');
      }
      if (afterRead.rememberCredentials && stored != null && stored.hasSecret) {
        return stored;
      }
    }
    throw StateError('Credentials required for ${host.displayLabel}');
  }

  String? hostDisplayLabel(String? hostKey) {
    final resolved = resolveHost(hostKey);
    if (resolved != null) return resolved.displayLabel;
    if (hostKey == null || hostKey.isEmpty) return null;
    final hash = hostKey.indexOf('#');
    return hash > 0 ? hostKey.substring(0, hash) : hostKey;
  }

  /// Finds an existing cached/saved credential sharing the exact same verified
  /// SSH endpoint and fingerprint (`poolKey`) so sibling profiles on the same
  /// physical host can safely reuse credentials without leaking to other hosts.
  AuthCredential? credentialForMatchingPool(HostProfile target) {
    if (target.fingerprint.isEmpty) return null;
    final direct = resolveHost(target.hostKey)?.poolKey == target.poolKey
        ? _hostCredentials[target.hostKey]
        : null;
    if (direct != null && direct.hasSecret) return direct;
    for (final host in savedHosts.values) {
      if (host.poolKey == target.poolKey) {
        final cred = _hostCredentials[host.hostKey];
        if (cred != null && cred.hasSecret) return cred;
      }
    }
    return null;
  }

  bool get isAgentOnline => activeSession != null && !activeSession!.isClosed;

  bool get isSshVerified => verifiedHost != null;

  String get statusStage => errorStage ?? phase;

  String? get currentBackendId {
    final agent = selectedAgent;
    if (agent == null) return null;
    return backendIdFor(agent);
  }

  static String backendIdFor(AgentProfile agent) {
    final base = '${agent.protocol.wireName}:${agent.executable}';
    if (agent.configId.isNotEmpty) {
      return '$base#${agent.configId}';
    }
    if (agent.envVars.isNotEmpty) {
      final keys = agent.envVars.keys.toList()..sort();
      final envSig = keys.map((k) => '$k=${agent.envVars[k]}').join('&');
      return '$base#${envSig.hashCode.toRadixString(16)}';
    }
    return base;
  }

  String _backendConfigKey(String hostKey, String backendId) =>
      '$hostKey::$backendId';

  AgentBackendConfig backendConfigFor(String hostKey, String backendId) =>
      backendConfigs[_backendConfigKey(hostKey, backendId)] ??
      const AgentBackendConfig();

  AgentProfile configuredAgent(HostProfile host, AgentProfile agent) {
    final cfg = backendConfigFor(host.hostKey, backendIdFor(agent));
    if (!agent.persistentSessions && !cfg.persistentSessions) return agent;
    final configured = agent.copyWith(
      persistentSessions: true,
      args: [...agent.args, ...splitCommandLine(cfg.extraArgs)],
      envVars: {...agent.envVars, ...cfg.envVars},
    );
    if (cfg.dedicatedCodex &&
        cfg.persistentSessions &&
        agent.protocol == BackendProtocol.codexJsonl &&
        agent.persistentScope.isEmpty) {
      return configured.copyWith(
        persistentScope: const NativeCodexRuntimeProvider().dedicatedScope(
          host,
          configured,
        ),
      );
    }
    return configured;
  }

  Future<AgentProfile> _sessionProfile(
    AgentBackendAdapter adapter,
    HostProfile host,
    AgentProfile agent,
    AuthCredential credential,
  ) async {
    if ((agent.foregroundOnly && agent.persistentScope.isEmpty) ||
        agent.configId.startsWith('session-') ||
        agent.configId.startsWith('agentlink-')) {
      return agent.copyWith(persistentSessions: false);
    }
    final configured = configuredAgent(host, agent);
    final cfg = backendConfigFor(host.hostKey, backendIdFor(agent));
    if (configured.persistentSessions ||
        adapter is! RuntimeDiscovery ||
        cfg.persistencePreference != null ||
        cfg.extraArgs.isNotEmpty ||
        cfg.envVars.isNotEmpty) {
      return configured;
    }
    bool available;
    try {
      available = await (adapter as RuntimeDiscovery).hasRunningService(
        transports.resolve(host.transport),
        host,
        credential,
        agent,
      );
    } catch (_) {
      if (agent.persistentScope.isNotEmpty) rethrow;
      return configured;
    }
    if (available) return agent.copyWith(persistentSessions: true);
    if (agent.protocol == BackendProtocol.codexJsonl &&
        RegExp(r'(^|/)codex[1-9]?$').hasMatch(agent.executable) &&
        normalizeProtocolArgs(agent.protocol, agent.args).isEmpty &&
        {
          ...host.envVars,
          ...agent.envVars,
        }.keys.every((k) => k == 'CODEX_HOME')) {
      try {
        await deployment.HostRuntime.ensure(
          transports.resolve(host.transport),
          host,
          credential,
        );
        return agent.copyWith(
          persistentSessions: true,
          persistentScope: const NativeCodexRuntimeProvider().dedicatedScope(
            host,
            agent,
          ),
        );
      } catch (_) {
        return configured;
      }
    }
    return configured;
  }

  Future<AgentSession> _openSession(
    AgentBackendAdapter adapter,
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
    String? resumeSessionId,
    BackendDefaults defaults,
  ) async {
    final profile = await _sessionProfile(adapter, host, agent, credential);
    Future<AgentSession> open(AgentProfile selected) => adapter.open(
      transport: transport,
      host: host,
      credential: credential,
      agent: selected,
      resumeSessionId: resumeSessionId,
      defaults: defaults,
      strictDenyPermissions: permissionPolicy.isStrictDeny,
    );
    try {
      return await open(profile);
    } catch (_) {
      // Only a fresh, automatic connection can switch execution modes.
      // No prompt has been submitted yet. Never redirect an existing ID.
      if (resumeSessionId != null ||
          agent.persistentScope.isNotEmpty ||
          !profile.persistentSessions ||
          agent.persistentSessions ||
          backendConfigFor(
                host.hostKey,
                backendIdFor(agent),
              ).persistencePreference !=
              null) {
        rethrow;
      }
      deployment.HostRuntime.report(host, 'unavailable');
      return open(agent.copyWith(foregroundOnly: true));
    }
  }

  SessionChannel? _sessionTransport(HostProfile host, AgentProfile agent) {
    final temporary = _temporary[agent.configId];
    if (agent.configId.startsWith('session-') &&
        (temporary == null ||
            temporary.poolKey != host.poolKey ||
            agent.executable != temporary.config.commandLine ||
            agent.args.isNotEmpty ||
            agent.envVars.isNotEmpty ||
            host.envVars.isNotEmpty)) {
      throw const LinkIssue('invalidAgent');
    }
    return temporary;
  }

  final _temporary = <String, SessionChannel>{};
  void addTemporary(HostProfile host, SessionChannel channel) {
    _temporary[channel.config.id] = channel;
    _refreshCustom(host);
  }

  void clearTemporary(HostProfile host) {
    _temporary.removeWhere((_, v) {
      if (v.config.hostKey != host.hostKey) return false;
      v.revoke();
      return true;
    });
    _refreshCustom(host);
  }

  void _refreshCustom(HostProfile host) {
    final original = candidatesForHost(host.hostKey)
        .where((a) => a.configId.isEmpty)
        .toList();
    _rebuildCandidates(host, original);
    notifyListeners();
  }

  List<CustomAgentConfig> customAgentsForHost(String hostKey) => [
    ...customAgents,
    ..._temporary.values.map((v) => v.config),
  ].where((a) => a.hostKey == hostKey).toList(growable: false);

  Future<void> loadHosts() async {
    try {
      final loaded = await prefs.loadHosts();
      final custom = await prefs.loadCustomAgents();
      final configs = await prefs.loadBackendConfigs();
      autoReconnectLastHost = await prefs.loadAutoReconnectLastHost();
      lastHostKey = await prefs.loadLastHostKey();
      lastAgentHint = await prefs.loadLastAgentHint();
      savedHosts
        ..clear()
        ..addAll(loaded);
      customAgents
        ..clear()
        ..addAll(custom);
      backendConfigs
        ..clear()
        ..addAll(configs);
      _storedCredentialKeys.clear();
      for (final host in savedHosts.values) {
        if (!host.rememberCredentials) continue;
        final stored = await secureCredentials.read(host.hostKey);
        if (stored != null && stored.hasSecret) {
          _hostCredentials[host.hostKey] = stored;
          _storedCredentialKeys.add(host.hostKey);
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setAutoReconnectLastHost(bool value) async {
    if (autoReconnectLastHost == value) return;
    autoReconnectLastHost = value;
    notifyListeners();
    try {
      await prefs.saveAutoReconnectLastHost(value);
    } catch (_) {}
  }

  Iterable<HostProfile> get _persistableHosts =>
      savedHosts.values.where((h) => !DemoSandbox.isDemoHostKey(h.hostKey));

  /// Activates the offline Interactive Demo / Reviewer Sandbox with two
  /// simulated hosts (`Demo Mac Studio` and `Demo GPU Server`) without
  /// modifying real saved hosts or Keychain credentials.
  void enterDemoMode({Duration stepDelay = const Duration(milliseconds: 35)}) {
    cancelAutoReconnect();
    _demoStepDelay = stepDelay;
    isDemoMode = true;
    errorStage = null;
    reconnectExhausted = false;
    busy = false;
    for (final host in DemoSandbox.demoHosts) {
      final snap = LatencySnapshot(
        rttMs: host.profileId == DemoSandbox.macHostProfileId ? 12 : 24,
        reusedConnection: true,
        measuredAt: DateTime.now(),
      );
      savedHosts[host.hostKey] = host;
      _setHostRuntimeState(
        host,
        HostLinkState.connected,
        latencySnap: snap,
        hostCandidates: DemoSandbox.agentsForHost(host.hostKey),
      );
    }
    final primary = DemoSandbox.demoHostMac;
    final primaryAgent = DemoSandbox.codexDemo;
    final session = DemoAgentSession(
      host: primary,
      agent: primaryAgent,
      stepDelay: _demoStepDelay,
    );
    verifiedHost = primary;
    selectedAgent = primaryAgent;
    activeSession = session;
    candidates
      ..clear()
      ..addAll(DemoSandbox.agentsForHost(primary.hostKey));
    currentCapabilities = session.capabilities;
    latency = _hostRuntimes[primary.hostKey]?.latency;
    phase = 'online';
    notifyListeners();
  }

  /// Exits Interactive Demo Mode and strips simulated hosts/sessions cleanly.
  void exitDemoMode() {
    if (!isDemoMode) return;
    isDemoMode = false;
    for (final host in DemoSandbox.demoHosts) {
      savedHosts.remove(host.hostKey);
      _hostRuntimes.remove(host.hostKey);
    }
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    verifiedHost = null;
    selectedAgent = null;
    candidates.clear();
    currentCapabilities = AgentCapabilities.empty;
    latency = null;
    phase = 'offline';
    errorStage = null;
    reconnectExhausted = false;
    notifyListeners();
  }

  Future<bool> tryAutoReconnectLastHost({String? preferredHostKey}) async {
    if (!autoReconnectLastHost || verifiedHost != null || busy) return false;

    final target = await _resolveAutoReconnectTarget(
      preferredHostKey: preferredHostKey,
    );
    if (target == null) return false;
    return testAndDiscoverWithCredential(target.$1, target.$2);
  }

  /// Resolves the best eligible saved host + stored credential for launch
  /// auto-reconnect. Prefers [preferredHostKey] (e.g. active conversation's
  /// host), then [lastHostKey], and falls back to an unambiguous single saved
  /// host only when no preferred/last key is recorded.
  Future<(HostProfile, AuthCredential)?> _resolveAutoReconnectTarget({
    String? preferredHostKey,
  }) async {
    Future<(HostProfile, AuthCredential)?> tryKey(String? key) async {
      if (key == null || key.isEmpty) return null;
      final candidate = savedHosts[key];
      if (candidate == null ||
          !candidate.rememberCredentials ||
          candidate.fingerprint.isEmpty) {
        return null;
      }
      final c = await secureCredentials.read(candidate.hostKey);
      if (c != null && c.hasSecret) {
        _hostCredentials[candidate.hostKey] = c;
        _storedCredentialKeys.add(candidate.hostKey);
        return (candidate, c);
      }
      return null;
    }

    if (preferredHostKey != null && preferredHostKey.isNotEmpty) {
      return tryKey(preferredHostKey);
    }

    final preferredKey = lastHostKey;
    if (preferredKey != null) {
      final hit = await tryKey(preferredKey);
      if (hit != null) return hit;
    }

    // Legacy profiles without a last host may restore only when unambiguous.
    // A failed or unavailable preferred host never silently selects another.
    if (preferredKey == null &&
        (preferredHostKey == null || preferredHostKey.isEmpty)) {
      final eligible = savedHosts.values.where(
        (h) => h.rememberCredentials && h.fingerprint.isNotEmpty,
      );
      if (eligible.length == 1) {
        return tryKey(eligible.single.hostKey);
      }
    }
    return null;
  }

  /// Resolves the target hostKey for cold-start auto-reconnect without
  /// connecting yet.
  Future<String?> resolveLaunchAutoReconnectHostKey({
    String? preferredHostKey,
  }) async {
    if (!autoReconnectLastHost) return null;
    final target = await _resolveAutoReconnectTarget(
      preferredHostKey: preferredHostKey,
    );
    return target?.$1.hostKey;
  }

  void cancelAutoReconnect({String? hostKey}) {
    if (hostKey != null) {
      _reconnectVersions[hostKey] = (_reconnectVersions[hostKey] ?? 0) + 1;
      _inflightReconnects.remove(hostKey);
      if (reconnectHostKey != hostKey) return;
    } else {
      ++_reconnectGen;
      _inflightReconnects.clear();
    }
    if (isAutoReconnecting || reconnectExhausted) {
      isAutoReconnecting = false;
      reconnectAttempt = 0;
      reconnectHostKey = null;
      reconnectExhausted = false;
      notifyListeners();
    }
  }

  bool _isNonRetryableReconnectStage(String? stage) => switch (stage) {
    'authentication' ||
    'privateKeyInvalid' ||
    'mismatch' ||
    'unverified' ||
    'pin' => true,
    _ => false,
  };

  /// Automatically reconnects [hostKey] using exponential backoff retries.
  /// On SSH recovery, invokes [onReconnectResumeAgent] when [resumeAgent] is
  /// true so the active conversation resumes seamlessly without a manual tap.
  /// If all retries fail (or credentials/fingerprint are missing), sets
  /// [reconnectExhausted] = true and preserves [errorStage] for UI display.
  Future<bool> autoReconnectHost(
    String hostKey, {
    bool resumeAgent = true,
    bool force = false,
  }) async {
    if (_disposed) return false;
    if (!force && !autoReconnectLastHost) return false;

    final existing = _inflightReconnects[hostKey];
    if (existing != null) return existing;

    final future = _runAutoReconnectHost(hostKey, resumeAgent: resumeAgent);
    _inflightReconnects[hostKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightReconnects[hostKey], future)) {
        _inflightReconnects.remove(hostKey);
      }
    }
  }

  Future<bool> _runAutoReconnectHost(
    String hostKey, {
    required bool resumeAgent,
  }) async {
    final host = savedHosts[hostKey] ?? _hostRuntimes[hostKey]?.host;
    if (host == null) return false;
    final gen = _reconnectGen;
    final version = (_reconnectVersions[hostKey] ?? 0) + 1;
    _reconnectVersions[hostKey] = version;
    bool valid() =>
        !_disposed &&
        gen == _reconnectGen &&
        _reconnectVersions[hostKey] == version &&
        resolveHost(hostKey) != null;
    bool foreground() =>
        verifiedHost == null || verifiedHost?.hostKey == hostKey;
    void state(HostLinkState value, {String? error, int attempt = 0}) {
      _setHostRuntimeState(host, value, errorStage: error);
      _hostRuntimes[hostKey]?.reconnectAttempt = attempt;
      if (foreground()) {
        isAutoReconnecting = value == HostLinkState.reconnecting;
        reconnectExhausted = value == HostLinkState.error;
        reconnectHostKey = value == HostLinkState.connected ? null : hostKey;
        reconnectAttempt = attempt;
        errorStage = error;
      }
      notifyListeners();
    }

    if (host.fingerprint.isEmpty) {
      state(HostLinkState.error, error: 'pin');
      return false;
    }
    AuthCredential cred;
    try {
      cred = await credentialForHost(host);
    } catch (_) {
      if (valid()) state(HostLinkState.error, error: 'authentication');
      return false;
    }
    if (!valid()) return false;
    final maxAttempts = reconnectDelays.isEmpty ? 1 : reconnectDelays.length;
    String lastError = 'network';
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (!valid()) return false;
      state(HostLinkState.reconnecting, attempt: attempt);
      final ok = await testAndDiscoverWithCredential(
        host,
        cred,
        preserveOtherHosts: true,
        fromAutoReconnect: true,
        focusResult: foreground(),
      );
      if (!valid()) return false;
      if (ok) {
        var resumed = true;
        if (resumeAgent && onReconnectResumeAgent != null) {
          try {
            resumed = await onReconnectResumeAgent!(hostKey);
          } catch (_) {
            resumed = false;
          }
        }
        if (!valid()) return false;
        if (resumed) {
          state(HostLinkState.connected);
          return true;
        }
        lastError = 'agent';
      } else {
        lastError = _hostRuntimes[hostKey]?.errorStage ?? 'network';
        if (_isNonRetryableReconnectStage(lastError)) break;
      }
      if (attempt < maxAttempts) {
        await Future<void>.delayed(reconnectDelays[attempt - 1]);
      }
    }
    if (valid()) state(HostLinkState.error, error: lastError);
    return false;
  }

  void _setHostRuntimeState(
    HostProfile host,
    HostLinkState state, {
    String? errorStage,
    LatencySnapshot? latencySnap,
    List<AgentProfile>? hostCandidates,
  }) {
    final rt = _hostRuntimes.putIfAbsent(
      host.hostKey,
      () => HostRuntime(host: host),
    );
    rt.host = host;
    rt.state = state;
    rt.errorStage = errorStage;
    if (latencySnap != null) rt.latency = latencySnap;
    if (hostCandidates != null) {
      rt.candidates = List<AgentProfile>.from(hostCandidates);
    }
  }

  /// Persists a host profile (and optional credential) into [savedHosts]
  /// without requiring an immediate SSH connection or dropping other hosts.
  Future<void> saveHostProfile(
    HostProfile target, {
    AuthCredential? credential,
  }) async {
    if (!target.isValidEndpoint) return;
    savedHosts[target.hostKey] = target;
    if (verifiedHost?.hostKey == target.hostKey) {
      verifiedHost = target;
    }
    if (_hostRuntimes.containsKey(target.hostKey)) {
      _hostRuntimes[target.hostKey]!.host = target;
    }
    if (credential != null && credential.hasSecret) {
      _hostCredentials[target.hostKey] = credential;
    }
    notifyListeners();
    try {
      await prefs.saveHosts(_persistableHosts);
      if (target.rememberCredentials) {
        final secret = credential ?? _hostCredentials[target.hostKey];
        if (secret != null && secret.hasSecret) {
          final ok = await secureCredentials.save(target.hostKey, secret);
          if (ok) {
            _storedCredentialKeys.add(target.hostKey);
          } else {
            storageIssue = true;
          }
        }
      } else {
        _storedCredentialKeys.remove(target.hostKey);
        await secureCredentials.delete(target.hostKey);
      }
      notifyListeners();
    } catch (_) {
      storageIssue = true;
      notifyListeners();
    }
  }

  /// Focuses the foreground view onto an already-connected [host] without
  /// disconnecting any other hosts or background conversations.
  void focusHost(
    HostProfile host, {
    AgentProfile? agent,
    AgentSession? session,
  }) {
    ++_focusRevision;
    ++_revision;
    busy = false;
    _focusRequestHostKey = null;
    final rt = _hostRuntimes[host.hostKey];
    final changedPool = verifiedHost?.poolKey != (rt?.host ?? host).poolKey;
    verifiedHost = rt?.host ?? host;
    lastHostKey = host.hostKey;
    unawaited(prefs.saveLastHostKey(host.hostKey));
    _activeCredential =
        credentialForMatchingPool(verifiedHost!) ?? const AuthCredential.none();
    candidates
      ..clear()
      ..addAll(rt?.candidates ?? const []);
    latency = rt?.latency;
    if (agent != null || changedPool) {
      selectedAgent = agent;
    }
    activeSession = session;
    ++_cacheRevision;
    showingCachedCapabilities = false;
    currentCapabilities = AgentCapabilities.empty;
    currentDefaults = const BackendDefaults();
    if (verifiedHost != null && selectedAgent != null) {
      prepareCapabilities(verifiedHost!, selectedAgent!, session: session);
    }
    if (session != null && !session.isClosed) {
      phase = 'online';
      currentCapabilities = session.capabilities;
    } else if (rt?.state == HostLinkState.connected) {
      phase = 'ssh';
    } else {
      phase = 'offline';
    }
    isAutoReconnecting = rt?.state == HostLinkState.reconnecting;
    reconnectExhausted = rt?.state == HostLinkState.error;
    reconnectHostKey = isAutoReconnecting || reconnectExhausted
        ? host.hostKey
        : null;
    reconnectAttempt = rt?.reconnectAttempt ?? 0;
    errorStage = rt?.errorStage;
    notifyListeners();
  }

  /// Ensures [hostKey] has an active SSH connection, preserving other hosts.
  Future<bool> ensureHostConnected(String hostKey, {bool focus = true}) async {
    if (isHostConnected(hostKey)) {
      final host = resolveHost(hostKey);
      if (focus && host != null && verifiedHost?.hostKey != hostKey) {
        focusHost(host);
      }
      return true;
    }
    final pending = _inflightReconnects[hostKey];
    if (pending != null) {
      await pending;
      return isHostConnected(hostKey);
    }
    final host = savedHosts[hostKey];
    if (host == null) return false;
    var cred = _hostCredentials[hostKey];
    if ((cred == null || !cred.hasSecret) && host.rememberCredentials) {
      cred = await secureCredentials.read(hostKey);
      if (cred != null && cred.hasSecret) {
        _hostCredentials[hostKey] = cred;
        _storedCredentialKeys.add(hostKey);
      }
    }
    cred ??= credentialForMatchingPool(host);
    if (cred == null || !cred.hasSecret || host.fingerprint.isEmpty) {
      return false;
    }
    return testAndDiscoverWithCredential(
      host,
      cred,
      preserveOtherHosts: true,
      focusResult: focus,
    );
  }

  /// Resolves the best Agent to auto-connect after cold-start SSH discovery:
  /// exact active conversation match, or the exact last selected Agent.
  AgentProfile? resolveBestAutoConnectAgent({
    String? preferredProtocolWire,
    String? preferredExecutable,
    String? preferredCwd,
    List<String>? preferredArgs,
    String preferredConfigId = '',
  }) {
    if (candidates.isEmpty) return null;
    if (preferredExecutable != null && preferredExecutable.isNotEmpty) {
      final exact = candidates.where(
        (c) =>
            c.executable == preferredExecutable &&
            c.configId == preferredConfigId &&
            (preferredProtocolWire == null ||
                c.protocol.wireName == preferredProtocolWire) &&
            (preferredCwd == null || c.cwd == preferredCwd) &&
            (preferredArgs == null || listEquals(c.args, preferredArgs)),
      );
      return exact.length == 1 ? exact.single : null;
    }

    final host = verifiedHost;
    final hint = lastAgentHint;
    if (host != null && hint != null && hint['hostKey'] == host.hostKey) {
      final hintExe = hint['executable'] ?? '';
      final hintProto = hint['protocol'] ?? '';
      final matched = candidates.where(
        (c) =>
            c.executable == hintExe &&
            c.configId == (hint['configId'] ?? '') &&
            c.protocol.wireName == hintProto &&
            c.cwd == hint['cwd'],
      );
      if (matched.length == 1) return matched.single;
    }
    return null;
  }

  void setPasswordInMemory(String value) {
    if (_activeCredential.method == SshAuthMethod.password &&
        _activeCredential.password == value) {
      return;
    }
    _activeCredential = AuthCredential.password(value);
  }

  void invalidateSession({bool clearHost = true, bool disconnectPool = false}) {
    ++_revision;
    cancelAutoReconnect(hostKey: verifiedHost?.hostKey);
    ++_focusRevision;
    final oldHost = verifiedHost;
    final oldSession = activeSession;
    activeSession = null;
    if (oldSession != null) unawaited(oldSession.close());

    if (disconnectPool && oldHost != null) {
      final transport = transports.resolve(oldHost.transport);
      unawaited(transport.disconnect(oldHost.hostKey));
      _hostRuntimes[oldHost.hostKey]?.state = HostLinkState.offline;
      _hostRuntimes[oldHost.hostKey]?.latency = null;
    }

    if (clearHost) {
      verifiedHost = null;
      selectedAgent = null;
      candidates.clear();
      currentCapabilities = AgentCapabilities.empty;
      currentDefaults = const BackendDefaults();
      latency = null;
      phase = 'offline';
    } else {
      phase = verifiedHost == null ? 'offline' : 'ssh';
    }
    observedFingerprint = null;
    errorStage = null;
    busy = false;
    notifyListeners();
  }

  Future<void> verifyFingerprint(HostProfile target) async {
    if (!target.isValidEndpoint || busy) return;
    final rev = ++_revision;
    busy = true;
    phase = 'fingerprint';
    errorStage = null;
    observedFingerprint = null;
    verifiedHost = null;
    candidates.clear();
    notifyListeners();

    try {
      final transport = transports.resolve(target.transport);
      await transport.verifyHost(target);
    } catch (error) {
      if (rev != _revision) return;
      phase = 'offline';
      _captureError(error, fallback: 'handshake');
    } finally {
      if (rev == _revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  /// Probes an unpinned host without sending credentials and returns its
  /// offered SHA256 fingerprint for TOFU confirmation. Returns null on error.
  Future<String?> probeFingerprintForTofu(HostProfile target) async {
    if (!target.isValidEndpoint || busy) return null;
    final rev = ++_revision;
    busy = true;
    phase = 'fingerprint';
    errorStage = null;
    observedFingerprint = null;
    notifyListeners();
    try {
      final transport = transports.resolve(target.transport);
      await transport.verifyHost(target.pinned(''));
      return null;
    } on LinkIssue catch (issue) {
      if (rev != _revision) return null;
      phase = 'offline';
      _captureError(issue, fallback: 'handshake');
      return issue.stage == 'unverified' ? issue.observed : null;
    } catch (error) {
      if (rev != _revision) return null;
      phase = 'offline';
      _captureError(error, fallback: 'handshake');
      return null;
    } finally {
      if (rev == _revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<bool> testAndDiscover(HostProfile target, String password) =>
      testAndDiscoverWithCredential(target, AuthCredential.password(password));

  Future<bool> testAndDiscoverWithCredential(
    HostProfile target,
    AuthCredential credential, {
    bool preserveOtherHosts = true,
    bool focusResult = true,
    bool fromAutoReconnect = false,
  }) async {
    if (!target.isValidEndpoint ||
        _connectingHosts.contains(target.hostKey) ||
        target.fingerprint.isEmpty ||
        !credential.hasSecret) {
      return false;
    }
    if (!fromAutoReconnect) {
      cancelAutoReconnect(hostKey: target.hostKey);
    }
    final rev = (_hostRequests[target.hostKey] ?? 0) + 1;
    _hostRequests[target.hostKey] = rev;
    _connectingHosts.add(target.hostKey);
    final focusRevision = focusResult ? ++_focusRevision : _focusRevision;
    if (focusResult) _focusRequestHostKey = target.hostKey;
    bool valid() => !_disposed && _hostRequests[target.hostKey] == rev;
    bool ownsFocus() => focusResult && focusRevision == _focusRevision;
    if (ownsFocus()) {
      busy = true;
      phase = 'discovering';
      errorStage = null;
      observedFingerprint = null;
      if (!preserveOtherHosts || verifiedHost?.hostKey == target.hostKey) {
        verifiedHost = null;
        _activeCredential = const AuthCredential.none();
        candidates.clear();
      }
      linkProgress = const [
        LinkProgressStep(id: 'tcp', status: LinkStepStatus.running),
        LinkProgressStep(id: 'fingerprint'),
        LinkProgressStep(id: 'auth'),
        LinkProgressStep(id: 'discovery'),
      ];
    }
    _setHostRuntimeState(target, HostLinkState.connecting);
    notifyListeners();

    final transport = transports.resolve(target.transport);
    final connectSw = Stopwatch()..start();

    try {
      final snap = await transport.ensureConnected(target, credential);
      connectSw.stop();
      if (!valid()) return false;
      _hostCredentials[target.hostKey] = credential;

      if (ownsFocus()) {
        linkProgress = [
          LinkProgressStep(
            id: 'tcp',
            status: LinkStepStatus.ok,
            elapsedMs: snap.rttMs,
          ),
          const LinkProgressStep(id: 'fingerprint', status: LinkStepStatus.ok),
          LinkProgressStep(
            id: 'auth',
            status: LinkStepStatus.ok,
            elapsedMs: connectSw.elapsedMilliseconds,
          ),
          const LinkProgressStep(
            id: 'discovery',
            status: LinkStepStatus.running,
          ),
        ];
        verifiedHost = target;
        _activeCredential = credential;
        latency = snap;
        phase = 'ssh';
        lastHostKey = target.hostKey;
      }
      savedHosts[target.hostKey] = target;
      _setHostRuntimeState(target, HostLinkState.connected, latencySnap: snap);
      notifyListeners();

      try {
        _storedCredentialKeys.remove(target.hostKey);
        await prefs.saveHosts(_persistableHosts);
        if (ownsFocus()) {
          await prefs.saveLastHostKey(target.hostKey);
        }
        if (target.rememberCredentials) {
          final ok = await secureCredentials.save(target.hostKey, credential);
          if (ok) {
            _storedCredentialKeys.add(target.hostKey);
          } else {
            storageIssue = true;
          }
        } else {
          await secureCredentials.delete(target.hostKey);
        }
      } catch (_) {
        storageIssue = true;
      }

      final discSw = Stopwatch()..start();
      final found = await discovery.discover(transport, target, credential);
      discSw.stop();
      if (!valid()) return false;
      final merged = _buildMergedCandidates(target, found);
      _setHostRuntimeState(
        target,
        HostLinkState.connected,
        latencySnap: transport.latestLatency(target) ?? snap,
        hostCandidates: merged,
      );
      if (ownsFocus()) {
        candidates
          ..clear()
          ..addAll(merged);
        linkProgress = [
          linkProgress[0],
          linkProgress[1],
          linkProgress[2],
          LinkProgressStep(
            id: 'discovery',
            status: LinkStepStatus.ok,
            elapsedMs: discSw.elapsedMilliseconds,
          ),
        ];
        latency = transport.latestLatency(target) ?? latency;
        reconnectExhausted = false;
      }
      return true;
    } catch (error) {
      if (!valid()) return false;
      if (ownsFocus()) {
        phase = verifiedHost == null ? 'offline' : 'ssh';
      }
      if (ownsFocus()) _captureError(error, fallback: 'discovery');
      _setHostRuntimeState(
        target,
        HostLinkState.error,
        errorStage: error is LinkIssue ? error.stage : 'discovery',
      );
      if (ownsFocus()) {
        _markProgressFailed(errorStage ?? 'network');
      }
      return false;
    } finally {
      if (_hostRequests[target.hostKey] == rev) {
        _connectingHosts.remove(target.hostKey);
      }
      if (valid()) {
        if (ownsFocus()) {
          busy = false;
        }
        notifyListeners();
      }
    }
  }

  void _markProgressFailed(String stage) {
    final failId = switch (stage) {
      'network' || 'handshake' => 'tcp',
      'unverified' || 'mismatch' || 'pin' => 'fingerprint',
      'authentication' || 'privateKeyInvalid' => 'auth',
      _ => 'discovery',
    };
    var seenFail = false;
    linkProgress = [
      for (final step in linkProgress)
        if (step.id == failId) ...[
          (() {
            seenFail = true;
            return step.copyWith(status: LinkStepStatus.failed, detail: stage);
          })(),
        ] else if (!seenFail && step.status == LinkStepStatus.running)
          step.copyWith(status: LinkStepStatus.ok)
        else
          step,
    ];
  }

  List<AgentProfile> _buildMergedCandidates(
    HostProfile host,
    List<AgentProfile> discovered,
  ) {
    final fallbackCwd = host.defaultCwd.trim().isNotEmpty
        ? host.defaultCwd.trim()
        : (discovered.isNotEmpty ? discovered.first.cwd : '/');
    final merged = <AgentProfile>[...discovered];
    for (final custom in customAgentsForHost(host.hostKey)) {
      final profile = custom.toAgentProfile(fallbackCwd: fallbackCwd);
      if (profile.executable.isEmpty) continue;
      merged.add(profile);
    }
    return merged;
  }

  void _rebuildCandidates(HostProfile host, List<AgentProfile> discovered) {
    final merged = _buildMergedCandidates(host, discovered);
    _hostRuntimes[host.hostKey]?.candidates = List<AgentProfile>.from(merged);
    if (verifiedHost?.hostKey == host.hostKey) {
      candidates
        ..clear()
        ..addAll(merged);
    }
  }

  Future<void> saveCustomAgent(CustomAgentConfig config) async {
    final idx = customAgents.indexWhere((a) => a.id == config.id);
    if (idx >= 0) {
      customAgents[idx] = config;
    } else {
      customAgents.add(config);
    }
    if (verifiedHost != null && verifiedHost!.hostKey == config.hostKey) {
      final discoveredOnly = candidates
          .where((c) => c.configId.isEmpty)
          .toList();
      _rebuildCandidates(verifiedHost!, discoveredOnly);
    }
    notifyListeners();
    try {
      await prefs.saveCustomAgents(customAgents);
    } catch (_) {}
  }

  Future<void> deleteCustomAgent(String id) async {
    final removed = customAgents.where((a) => a.id == id).toList();
    customAgents.removeWhere((a) => a.id == id);
    if (verifiedHost != null &&
        removed.any((a) => a.hostKey == verifiedHost!.hostKey)) {
      final discoveredOnly = candidates
          .where((c) => c.configId.isEmpty)
          .toList();
      _rebuildCandidates(verifiedHost!, discoveredOnly);
    }
    notifyListeners();
    try {
      await prefs.saveCustomAgents(customAgents);
    } catch (_) {}
  }

  Future<void> saveBackendConfig(
    String hostKey,
    String backendId,
    AgentBackendConfig config,
  ) async {
    backendConfigs[_backendConfigKey(hostKey, backendId)] = config;
    notifyListeners();
    try {
      await prefs.saveBackendConfigs(backendConfigs);
    } catch (_) {}
  }

  Future<String?> readRemoteTextFile(
    String remotePath, {
    String? hostKey,
  }) async {
    final host = hostKey == null ? verifiedHost : resolveHost(hostKey);
    if (host == null) return null;
    final transport = transports.resolve(host.transport);
    final envPrefix = buildRemoteEnvPrefix(
      extraPath: host.extraPath,
      envVars: host.envVars,
    );
    final q = posixShellQuote(remotePath);
    final ch = await transport.openCommand(
      host,
      await credentialForHost(host),
      '${envPrefix}if [ -f $q ]; then head -c 524288 $q; fi',
    );
    final out = BytesBuilder(copy: false);
    final sub = ch.stdout.listen(out.add);
    try {
      await ch.done.timeout(const Duration(seconds: 15));
    } finally {
      await sub.cancel();
      await ch.close();
    }
    return utf8.decode(out.takeBytes(), allowMalformed: true);
  }

  Future<bool> writeRemoteTextFile(
    String remotePath,
    String content, {
    String? hostKey,
  }) async {
    final host = hostKey == null ? verifiedHost : resolveHost(hostKey);
    if (host == null) return false;
    final transport = transports.resolve(host.transport);
    final q = posixShellQuote(remotePath);
    final tmp = posixShellQuote('$remotePath.acf.tmp');
    final b64 = base64Encode(utf8.encode(content));
    final cmd =
        'printf %s ${posixShellQuote(b64)} | base64 -d > $tmp && mv $tmp $q';
    final ch = await transport.openCommand(
      host,
      await credentialForHost(host),
      cmd,
    );
    try {
      await ch.done.timeout(const Duration(seconds: 15));
      return ch.exitCode == null || ch.exitCode == 0;
    } finally {
      await ch.close();
    }
  }

  void selectAgent(AgentProfile agent) {
    agent.validatePaths();
    ++_revision;
    busy = false;
    activeSession = null;
    selectedAgent = agent;
    errorStage = null;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    currentCapabilities = _seedDefaultCapabilities(agent);
    currentDefaults = const BackendDefaults();
    final host = verifiedHost;
    if (host != null) {
      lastAgentHint = {
        'hostKey': host.hostKey,
        'protocol': agent.protocol.wireName,
        'executable': agent.executable,
        'cwd': agent.cwd,
        'title': agent.title,
      };
      unawaited(prefs.saveLastAgentHint(hostKey: host.hostKey, agent: agent));
    }
    if (host != null) prepareCapabilities(host, agent);
    notifyListeners();
  }

  AgentCapabilities _seedDefaultCapabilities(AgentProfile agent) =>
      switch (agent.protocol) {
        BackendProtocol.codexJsonl => const AgentCapabilities(
          efforts: [
            EffortOption(id: 'low', label: 'Low'),
            EffortOption(id: 'medium', label: 'Medium'),
            EffortOption(id: 'high', label: 'High'),
            EffortOption(id: 'xhigh', label: 'XHigh'),
          ],
          modes: [
            ModeOption(id: 'auto', label: 'Auto'),
            ModeOption(id: 'read-only', label: 'Read-only'),
            ModeOption(id: 'plan', label: 'Plan'),
            ModeOption(id: 'full-access', label: 'Full access', isRisky: true),
          ],
          currentModeId: 'auto',
          supportsPlanMode: true,
        ),
        BackendProtocol.claudeStreamJson => const AgentCapabilities(
          efforts: [
            EffortOption(id: 'low', label: 'Low'),
            EffortOption(id: 'medium', label: 'Medium'),
            EffortOption(id: 'high', label: 'High'),
            EffortOption(id: 'max', label: 'Max'),
          ],
          modes: [
            ModeOption(id: 'default', label: 'Default'),
            ModeOption(id: 'acceptEdits', label: 'Accept edits'),
            ModeOption(id: 'plan', label: 'Plan'),
          ],
          currentModeId: 'default',
          images: ImageCapabilities(supported: true),
          supportsPlanMode: true,
        ),
        BackendProtocol.acp => AgentCapabilities.empty,
      };

  int _cacheRevision = 0;
  bool showingCachedCapabilities = false;
  String _cacheKey(HostProfile host, AgentProfile agent) {
    final cfg = backendConfigFor(host.hostKey, backendIdFor(agent));
    final scope =
        agent.protocol == BackendProtocol.codexJsonl &&
            agent.persistentScope.isEmpty
        ? const NativeCodexRuntimeProvider().scopeIdentity(
            host,
            configuredAgent(host, agent),
          )
        : agent.persistentScope;
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              host.poolKey,
              backendIdFor(agent),
              scope,
              cfg.extraArgs,
              for (final k in cfg.envVars.keys.toList()..sort())
                [k, cfg.envVars[k]],
              for (final k in host.envVars.keys.toList()..sort())
                [k, host.envVars[k]],
              agent.cwd,
              agent.args,
              for (final k in agent.envVars.keys.toList()..sort())
                [k, agent.envVars[k]],
            ]),
          ),
        )
        .toString();
  }

  void prepareCapabilities(
    HostProfile host,
    AgentProfile agent, {
    AgentSession? session,
  }) {
    ++_cacheRevision;
    showingCachedCapabilities = false;
    currentDefaults = const BackendDefaults();
    currentCapabilities =
        session?.capabilities ?? _seedDefaultCapabilities(agent);
    if (session == null) unawaited(_loadCachedCapabilities(host, agent));
  }

  Future<void> _loadCachedCapabilities(
    HostProfile host,
    AgentProfile agent,
  ) async {
    final revision = _cacheRevision;
    final cached = await capabilitiesCache.load(
      host.hostKey,
      _cacheKey(host, agent),
    );
    if (_disposed || revision != _cacheRevision || isAgentOnline) return;
    if (cached != null) {
      showingCachedCapabilities = true;
      currentDefaults = cached.defaults;
      if (cached.capabilities.models.isNotEmpty ||
          cached.capabilities.efforts.isNotEmpty ||
          cached.capabilities.modes.isNotEmpty) {
        currentCapabilities = cached.capabilities.copyWith(
          currentModelId:
              cached.defaults.modelId ?? cached.capabilities.currentModelId,
          currentEffortId:
              cached.defaults.effortId ?? cached.capabilities.currentEffortId,
          currentModeId:
              cached.defaults.modeId ?? cached.capabilities.currentModeId,
        );
      }
      notifyListeners();
    }
  }

  void clearSelectedAgent({bool closeSession = true}) {
    ++_revision;
    ++_focusRevision;
    busy = false;
    final old = activeSession;
    activeSession = null;
    if (closeSession && old != null) unawaited(old.close());
    ++_cacheRevision;
    currentDefaults = const BackendDefaults();
    showingCachedCapabilities = false;
    selectedAgent = null;
    currentCapabilities = AgentCapabilities.empty;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    notifyListeners();
  }

  /// Switches the foreground session view when jumping between concurrent
  /// conversations without closing any background running sessions.
  void focusSessionView({AgentProfile? agent, AgentSession? session}) {
    ++_revision;
    busy = false;
    if (agent != null) {
      selectedAgent = agent;
    }
    activeSession = session;
    ++_cacheRevision;
    showingCachedCapabilities = false;
    currentCapabilities = AgentCapabilities.empty;
    currentDefaults = const BackendDefaults();
    if (verifiedHost != null && selectedAgent != null) {
      prepareCapabilities(verifiedHost!, selectedAgent!, session: session);
    }
    if (session != null && !session.isClosed) {
      phase = 'online';
      currentCapabilities = session.capabilities;
    } else if (verifiedHost != null) {
      phase = 'ssh';
    }
    notifyListeners();
  }

  /// Opens an independent [AgentSession] over the multiplexed transport pool
  /// without tearing down other conversations' active sessions.
  /// Supports targeting any connected host via [hostOverride].
  Future<AgentSession?> openIndependentSession({
    HostProfile? hostOverride,
    AgentProfile? agentOverride,
    String? resumeSessionId,
    BackendDefaults? conversationOverrides,
    bool updateForeground = true,
  }) async {
    final focus = _focusRevision;
    final host = hostOverride ?? verifiedHost;
    if (host == null) return null;
    final sameForeground = verifiedHost?.poolKey == host.poolKey;
    final agent = agentOverride ?? (sameForeground ? selectedAgent : null);
    if (agent == null) return null;

    if (isDemoMode && DemoSandbox.isDemoHostKey(host.hostKey)) {
      final demoSession = DemoAgentSession(
        host: host,
        agent: agent,
        stepDelay: _demoStepDelay,
        initialCapabilities: currentCapabilities.models.isNotEmpty
            ? currentCapabilities
            : DemoSandbox.initialCapabilities(),
      );
      if (updateForeground &&
          focus == _focusRevision &&
          verifiedHost?.hostKey == host.hostKey &&
          selectedAgent == agent) {
        activeSession = demoSession;
        phase = 'online';
        currentCapabilities = demoSession.capabilities;
        notifyListeners();
      }
      return demoSession;
    }

    final transport = transports.resolve(host.transport);
    final adapter = adapters.resolve(agent.protocol);
    final credential = credentialForMatchingPool(host);
    if (credential == null || !credential.hasSecret) return null;
    final defaults =
        verifiedHost?.hostKey == host.hostKey && selectedAgent == agent
        ? currentDefaults
        : const BackendDefaults();
    final effectiveDefaults = BackendDefaults(
      modelId: conversationOverrides?.modelId ?? defaults.modelId,
      effortId: conversationOverrides?.effortId ?? defaults.effortId,
      modeId: conversationOverrides?.modeId ?? defaults.modeId,
    );

    try {
      final session = await _openSession(
        adapter,
        _sessionTransport(host, agent) ?? transport,
        host,
        credential,
        agent,
        resumeSessionId,
        effectiveDefaults,
      );
      if (updateForeground &&
          focus == _focusRevision &&
          verifiedHost?.hostKey == host.hostKey &&
          selectedAgent == agent) {
        activeSession = session;
        latency = transport.latestLatency(host) ?? latency;
        phase = 'online';
        onCapabilitiesUpdated(session.capabilities);
      }
      _setHostRuntimeState(
        host,
        HostLinkState.connected,
        latencySnap: transport.latestLatency(host),
      );
      return session;
    } catch (error) {
      _captureError(error, fallback: 'agent');
      notifyListeners();
      return null;
    }
  }

  Future<bool> connectAgent({
    String? resumeSessionId,
    BackendDefaults? conversationOverrides,
    bool closePreviousSession = true,
  }) async {
    final host = verifiedHost;
    final agent = selectedAgent;
    if (host == null || agent == null || busy) return false;

    if (isDemoMode && DemoSandbox.isDemoHostKey(host.hostKey)) {
      final demoSession = DemoAgentSession(
        host: host,
        agent: agent,
        stepDelay: _demoStepDelay,
        initialCapabilities: currentCapabilities.models.isNotEmpty
            ? currentCapabilities
            : DemoSandbox.initialCapabilities(),
      );
      activeSession = demoSession;
      phase = 'online';
      currentCapabilities = demoSession.capabilities;
      notifyListeners();
      return true;
    }
    final credential = credentialForMatchingPool(host);
    if (credential == null || !credential.hasSecret) return false;

    final rev = ++_revision;
    busy = true;
    phase = 'agentConnecting';
    errorStage = null;
    notifyListeners();

    final transport = transports.resolve(host.transport);
    final adapter = adapters.resolve(agent.protocol);
    final effectiveDefaults = BackendDefaults(
      modelId: conversationOverrides?.modelId ?? currentDefaults.modelId,
      effortId: conversationOverrides?.effortId ?? currentDefaults.effortId,
      modeId: conversationOverrides?.modeId ?? currentDefaults.modeId,
    );

    try {
      final session = await _openSession(
        adapter,
        _sessionTransport(host, agent) ?? transport,
        host,
        credential,
        agent,
        resumeSessionId,
        effectiveDefaults,
      );
      if (rev != _revision) {
        await session.close();
        return false;
      }
      final prev = activeSession;
      activeSession = session;
      if (closePreviousSession && prev != null && !identical(prev, session)) {
        unawaited(prev.close());
      }
      latency = transport.latestLatency(host) ?? latency;
      phase = 'online';
      onCapabilitiesUpdated(session.capabilities);
      return true;
    } catch (error) {
      if (rev != _revision) return false;
      phase = 'ssh';
      _captureError(error, fallback: 'agent');
      return false;
    } finally {
      if (rev == _revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void onCapabilitiesUpdated(AgentCapabilities next) {
    ++_cacheRevision;
    showingCachedCapabilities = false;
    currentCapabilities = next;
    notifyListeners();
    final host = verifiedHost;
    final bid = currentBackendId;
    if (host != null && bid != null) {
      unawaited(
        capabilitiesCache.save(
          host.hostKey,
          _cacheKey(host, selectedAgent!),
          CachedBackendProfile(capabilities: next, defaults: currentDefaults),
        ),
      );
    }
  }

  Future<void> setModel(String modelId, {bool saveAsDefault = false}) async {
    final session = activeSession;
    if (session != null && !session.isClosed) {
      final updated = await session.setModel(modelId);
      if (activeSession != session || session.isClosed) return;
      onCapabilitiesUpdated(updated);
    } else {
      ModelOption? target;
      for (final m in currentCapabilities.models) {
        if (m.id == modelId) {
          target = m;
          break;
        }
      }
      var nextEffort = currentCapabilities.currentEffortId;
      if (target != null && target.supportedEfforts.isNotEmpty) {
        if (nextEffort == null ||
            !target.supportedEfforts.any((e) => e.id == nextEffort)) {
          nextEffort =
              target.defaultEffortId ?? target.supportedEfforts.first.id;
        }
      }
      currentCapabilities = currentCapabilities.copyWith(
        currentModelId: modelId,
        currentEffortId: nextEffort,
      );
      notifyListeners();
    }
    if (saveAsDefault) {
      await _persistDefaults(
        modelId: modelId,
        effortId: currentCapabilities.currentEffortId,
      );
    } else if (_shouldFollowLastDefault()) {
      await _persistDefaults(
        modelId: modelId,
        effortId: currentCapabilities.currentEffortId,
      );
    }
  }

  bool _shouldFollowLastDefault() {
    final host = verifiedHost;
    final bid = currentBackendId;
    if (host == null || bid == null) return false;
    return backendConfigFor(host.hostKey, bid).defaultPolicy ==
        DefaultModelPolicy.followLast;
  }

  Future<void> setEffort(String? effortId, {bool saveAsDefault = false}) async {
    final session = activeSession;
    if (session != null && !session.isClosed) {
      final updated = await session.setEffort(effortId);
      if (activeSession != session || session.isClosed) return;
      onCapabilitiesUpdated(updated);
    } else {
      currentCapabilities = currentCapabilities.copyWith(
        currentEffortId: effortId,
        clearEffort: effortId == null,
      );
      notifyListeners();
    }
    if (saveAsDefault || _shouldFollowLastDefault()) {
      await _persistDefaults(effortId: effortId);
    }
  }

  Future<void> setMode(String modeId, {bool saveAsDefault = false}) async {
    final session = activeSession;
    if (session != null && !session.isClosed) {
      final updated = await session.setMode(modeId);
      if (activeSession != session || session.isClosed) return;
      onCapabilitiesUpdated(updated);
    } else {
      currentCapabilities = currentCapabilities.copyWith(currentModeId: modeId);
      notifyListeners();
    }
    if (saveAsDefault || _shouldFollowLastDefault()) {
      await _persistDefaults(modeId: modeId);
    }
  }

  Future<void> _persistDefaults({
    String? modelId,
    String? effortId,
    String? modeId,
  }) async {
    currentDefaults = BackendDefaults(
      modelId: modelId ?? currentDefaults.modelId,
      effortId: effortId ?? currentDefaults.effortId,
      modeId: modeId ?? currentDefaults.modeId,
    );
    final host = verifiedHost;
    final bid = currentBackendId;
    if (host != null && bid != null) {
      await capabilitiesCache.saveDefaults(
        host.hostKey,
        _cacheKey(host, selectedAgent!),
        currentDefaults,
      );
    }
  }

  Future<StagedRemoteFile> stageFile({
    required String fileName,
    required Uint8List bytes,
    bool isImage = false,
    String? localCachePath,
    HostProfile? hostOverride,
    String? cwdOverride,
  }) async {
    final host = hostOverride ?? verifiedHost;
    if (host == null) throw const LinkIssue('closed');
    final sameForeground = verifiedHost?.poolKey == host.poolKey;
    final cwd = cwdOverride ?? (sameForeground ? selectedAgent?.cwd : null);
    if (cwd == null) throw const LinkIssue('closed');
    final transport = transports.resolve(host.transport);
    final credential = credentialForMatchingPool(host);
    if (credential == null || !credential.hasSecret) {
      throw const LinkIssue('authentication');
    }
    return fileStaging.stageBytes(
      transport: transport,
      host: host,
      credential: credential,
      cwd: cwd,
      fileName: fileName,
      bytes: bytes,
      isImage: isImage,
      localCachePath: localCachePath,
    );
  }

  Future<List<String>> listWorkspaceFiles() async {
    final host = verifiedHost;
    final agent = selectedAgent;
    if (host == null || agent == null) return const [];
    final now = DateTime.now();
    final scope = jsonEncode([host.hostKey, _cacheKey(host, agent)]);
    if (_cachedFilesScope == scope &&
        _cachedFilesAt != null &&
        now.difference(_cachedFilesAt!) < const Duration(seconds: 15)) {
      return _cachedFiles;
    }
    final transport = transports.resolve(host.transport);
    final files = await fileStaging.listWorkspaceFiles(
      transport: transport,
      host: host,
      credential: currentCredential,
      cwd: agent.cwd,
    );
    _cachedFiles = files;
    _cachedFilesAt = DateTime.now();
    _cachedFilesScope = scope;
    return files;
  }

  Future<void> measureLatency() => refreshLatency();

  Future<void> refreshLatency() async {
    final host = verifiedHost;
    if (host == null) return;
    final transport = transports.resolve(host.transport);
    final updated = await transport.ping(host);
    if (updated != null) {
      latency = updated;
      notifyListeners();
    }
  }

  Future<void> handleAppResumed({String? preferredHostKey}) async {
    final targetKey =
        preferredHostKey ??
        _pausedHostKey ??
        verifiedHost?.hostKey ??
        lastHostKey;
    final otherHosts = _resumeHostKeys
        .where((key) => key != targetKey)
        .toList();
    _resumeHostKeys.clear();
    final shouldResumeAgent = _wasAgentOnlineBeforePause;
    _pausedHostKey = null;
    _wasAgentOnlineBeforePause = false;

    final host = resolveHost(targetKey);
    if (host == null) return;

    final transport = transports.resolve(host.transport);
    await transport.probeAllNow();
    if (_disposed) return;
    for (final key in otherHosts) {
      if (autoReconnectLastHost && !isHostConnected(key)) {
        unawaited(autoReconnectHost(key, resumeAgent: false));
      }
    }
    final updated = transport.latestLatency(host);
    if (updated != null && !isAutoReconnecting) {
      latency = updated;
      _setHostRuntimeState(host, HostLinkState.connected, latencySnap: updated);
      notifyListeners();
      // Transport is still healthy, but if agent closed during pause, resume it.
      if ((shouldResumeAgent || isAgentOnline) &&
          (isAgentOnline || autoReconnectLastHost) &&
          onReconnectResumeAgent != null) {
        unawaited(onReconnectResumeAgent!(host.hostKey));
      }
      return;
    }

    // Socket was closed while backgrounded or network transitioned: auto-reconnect!
    if (autoReconnectLastHost &&
        host.fingerprint.isNotEmpty &&
        hasAnyCredentialFor(host.hostKey)) {
      unawaited(autoReconnectHost(host.hostKey, resumeAgent: true));
    }
  }

  Future<bool> switchHost(
    HostProfile target, {
    String? password,
    AuthCredential? credential,
  }) async {
    if (isHostConnected(target.hostKey) &&
        password == null &&
        credential == null) {
      focusHost(target);
      return true;
    }
    final cred =
        credential ??
        (password != null && password.isNotEmpty
            ? AuthCredential.password(password)
            : _hostCredentials[target.hostKey]) ??
        (target.rememberCredentials
            ? await secureCredentials.read(target.hostKey)
            : null) ??
        credentialForMatchingPool(target);
    if (cred == null || !cred.hasSecret) return false;
    final stored = savedHosts[target.hostKey] ?? target;
    final effective = stored.fingerprint.isNotEmpty ? stored : target;
    if (effective.fingerprint.isEmpty) return false;
    return testAndDiscoverWithCredential(
      effective,
      cred,
      preserveOtherHosts: true,
    );
  }

  Future<void> renameHostLabel(HostProfile target, String label) async {
    final updated = target.withLabel(label);
    savedHosts[updated.hostKey] = updated;
    if (verifiedHost?.hostKey == updated.hostKey) {
      verifiedHost = updated;
    }
    if (_hostRuntimes.containsKey(updated.hostKey)) {
      _hostRuntimes[updated.hostKey]!.host = updated;
    }
    notifyListeners();
    try {
      await prefs.saveHosts(_persistableHosts);
    } catch (_) {
      storageIssue = true;
      notifyListeners();
    }
  }

  Future<void> disconnectHost(HostProfile host) async {
    clearTemporary(host);
    cancelAutoReconnect(hostKey: host.hostKey);
    _hostRequests[host.hostKey] = (_hostRequests[host.hostKey] ?? 0) + 1;
    _connectingHosts.remove(host.hostKey);
    _setHostRuntimeState(host, HostLinkState.offline);
    if (_focusRequestHostKey == host.hostKey) {
      _focusRequestHostKey = null;
      ++_focusRevision;
      busy = false;
      phase = activeSession != null
          ? 'online'
          : (verifiedHost == null ? 'offline' : 'ssh');
    }
    if (verifiedHost?.hostKey == host.hostKey) {
      activeSession = null;
      phase = 'offline';
      busy = false;
    }
    await transports.resolve(host.transport).disconnect(host.hostKey);
    notifyListeners();
  }

  Future<void> forgetHost(HostProfile target) async {
    CatalogReads.shared.invalidate(target.poolKey);
    clearTemporary(target);
    final id = target.hostKey;
    unawaited(capabilitiesCache.forgetHost(id));
    if (_focusRequestHostKey == id) {
      busy = false;
      ++_focusRevision;
      _focusRequestHostKey = null;
    }
    cancelAutoReconnect(hostKey: id);
    _hostRequests[id] = (_hostRequests[id] ?? 0) + 1;
    _connectingHosts.remove(id);
    savedHosts.remove(id);
    _hostRuntimes.remove(id);
    _hostCredentials.remove(id);
    _storedCredentialKeys.remove(id);
    if (verifiedHost?.hostKey == id) {
      _activeCredential = const AuthCredential.none();
      invalidateSession(clearHost: true, disconnectPool: true);
    } else {
      final transport = transports.resolve(target.transport);
      unawaited(transport.disconnect(id));
      notifyListeners();
    }
    await secureCredentials.delete(id);
    try {
      await prefs.saveHosts(_persistableHosts);
    } catch (_) {
      storageIssue = true;
      notifyListeners();
    }
  }

  void markUnconfirmedDisconnect({String? hostKey}) {
    final targetKey = hostKey ?? verifiedHost?.hostKey;
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    phase = verifiedHost == null ? 'offline' : 'ssh';
    errorStage = 'unconfirmed';
    if (targetKey != null) {
      final h = resolveHost(targetKey);
      if (h != null) {
        _setHostRuntimeState(
          h,
          HostLinkState.offline,
          errorStage: 'unconfirmed',
        );
      }
    }
    notifyListeners();
    if (targetKey != null &&
        autoReconnectLastHost &&
        hasAnyCredentialFor(targetKey) &&
        (resolveHost(targetKey)?.fingerprint.isNotEmpty ?? false)) {
      unawaited(autoReconnectHost(targetKey, resumeAgent: true));
    }
  }

  void markStopped(bool confirmed) {
    errorStage = confirmed ? 'stopped' : 'unconfirmed';
    notifyListeners();
  }

  void clearError() {
    if (errorStage == null && !reconnectExhausted) return;
    errorStage = null;
    reconnectExhausted = false;
    notifyListeners();
  }

  // Pausing the UI never closes a transport or cancels a remote turn.
  void handleAppPaused() {
    _resumeHostKeys.addAll(connectedHosts.map((h) => h.hostKey));
    _pausedHostKey = verifiedHost?.hostKey ?? lastHostKey;
    _wasAgentOnlineBeforePause = _wasAgentOnlineBeforePause || isAgentOnline;
  }

  void _handleTransportDrop(String hostKey) {
    final host = resolveHost(hostKey);
    if (host != null) {
      _setHostRuntimeState(host, HostLinkState.offline, errorStage: 'network');
    }
    if (verifiedHost?.hostKey == hostKey) {
      final old = activeSession;
      activeSession = null;
      if (old != null) unawaited(old.close());
      latency = null;
      if (phase == 'online') {
        phase = 'ssh';
        errorStage = 'network';
        notifyListeners();
      }
    }
    if (autoReconnectLastHost &&
        host != null &&
        host.fingerprint.isNotEmpty &&
        hasAnyCredentialFor(hostKey)) {
      unawaited(autoReconnectHost(hostKey, resumeAgent: true));
    }
  }

  void _captureError(Object error, {String fallback = 'agent'}) {
    if (error is LinkIssue) {
      errorStage = error.stage;
      observedFingerprint = error.observed;
    } else {
      errorStage = fallback;
    }
  }

  void _notify() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void notifyListeners() {
    _notify();
  }

  @override
  void dispose() {
    for (final v in _temporary.values) {
      v.revoke();
    }
    _disposed = true;
    unawaited(_lostSub?.cancel());
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    unawaited(transports.disconnectAll());
    super.dispose();
  }
}
