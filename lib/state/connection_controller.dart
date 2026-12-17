import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';

import '../backends/agent_adapter.dart';
import '../backends/discovery_registry.dart';
import '../backends/remote_env_prefix.dart';
import '../backends/remote_file_staging.dart';
import '../core/errors.dart';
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
import 'permission_policy_controller.dart';

enum LinkStepStatus { pending, running, ok, failed }

enum HostLinkState { offline, connecting, connected, reconnecting, error }

class HostRuntime {
  HostProfile host;
  List<AgentProfile> candidates;
  LatencySnapshot? latency;
  HostLinkState state;
  String? errorStage;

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

  int _revision = 0;
  int _reconnectGen = 0;
  bool _disposed = false;
  String? _pausedHostKey;
  bool _wasAgentOnlineBeforePause = false;
  final Map<String, Future<bool>> _inflightReconnects = {};
  StreamSubscription<String>? _lostSub;

  // Short-lived workspace file cache for `@` mention picker (15s TTL).
  List<String> _cachedFiles = const [];
  DateTime? _cachedFilesAt;
  String? _cachedFilesCwd;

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
    return const [];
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

  static String backendIdFor(AgentProfile agent) =>
      '${agent.protocol.wireName}:${agent.executable}';

  String _backendConfigKey(String hostKey, String backendId) =>
      '$hostKey::$backendId';

  AgentBackendConfig backendConfigFor(String hostKey, String backendId) =>
      backendConfigs[_backendConfigKey(hostKey, backendId)] ??
      const AgentBackendConfig();

  List<CustomAgentConfig> customAgentsForHost(String hostKey) =>
      customAgents.where((a) => a.hostKey == hostKey).toList(growable: false);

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

  void cancelAutoReconnect() {
    ++_reconnectGen;
    _inflightReconnects.clear();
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
    final gen = ++_reconnectGen;
    final host = savedHosts[hostKey] ?? _hostRuntimes[hostKey]?.host;
    if (host == null) return false;

    if (host.fingerprint.isEmpty) {
      isAutoReconnecting = false;
      reconnectExhausted = true;
      reconnectHostKey = hostKey;
      errorStage = 'pin';
      _setHostRuntimeState(host, HostLinkState.error, errorStage: 'pin');
      notifyListeners();
      return false;
    }

    var cred = _hostCredentials[hostKey];
    if ((cred == null || !cred.hasSecret) && host.rememberCredentials) {
      cred = await secureCredentials.read(hostKey);
      if (cred != null && cred.hasSecret) {
        _hostCredentials[hostKey] = cred;
        _storedCredentialKeys.add(hostKey);
      }
    }
    if (cred == null || !cred.hasSecret) {
      cred = credentialForMatchingPool(host);
    }
    if (cred == null || !cred.hasSecret) {
      isAutoReconnecting = false;
      reconnectExhausted = true;
      reconnectHostKey = hostKey;
      errorStage = 'authentication';
      _setHostRuntimeState(
        host,
        HostLinkState.error,
        errorStage: 'authentication',
      );
      notifyListeners();
      return false;
    }

    final maxAttempts = reconnectDelays.isEmpty ? 1 : reconnectDelays.length;
    isAutoReconnecting = true;
    reconnectExhausted = false;
    reconnectHostKey = hostKey;
    reconnectAttempt = 0;
    errorStage = null;
    _setHostRuntimeState(host, HostLinkState.reconnecting);
    notifyListeners();

    String? lastErr;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (_disposed || gen != _reconnectGen) {
        if (!_disposed && reconnectHostKey == hostKey) {
          isAutoReconnecting = false;
          notifyListeners();
        }
        return false;
      }

      reconnectAttempt = attempt;
      _setHostRuntimeState(host, HostLinkState.reconnecting);
      notifyListeners();

      final ok = await testAndDiscoverWithCredential(
        host,
        cred,
        preserveOtherHosts: true,
        fromAutoReconnect: true,
      );
      if (_disposed || gen != _reconnectGen) return false;

      if (ok) {
        var agentOk = true;
        if (resumeAgent && onReconnectResumeAgent != null) {
          try {
            agentOk = await onReconnectResumeAgent!(hostKey);
          } catch (_) {
            agentOk = false;
          }
        }
        if (_disposed || gen != _reconnectGen) return false;
        if (agentOk) {
          isAutoReconnecting = false;
          reconnectAttempt = 0;
          reconnectHostKey = null;
          reconnectExhausted = false;
          errorStage = null;
          notifyListeners();
          return true;
        }
        lastErr = errorStage ?? 'agent';
      } else {
        lastErr = errorStage ?? 'network';
        if (_isNonRetryableReconnectStage(lastErr)) {
          break;
        }
      }

      if (attempt < maxAttempts) {
        final delay = reconnectDelays[attempt - 1];
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
        }
      }
    }

    if (!_disposed && gen == _reconnectGen) {
      isAutoReconnecting = false;
      reconnectExhausted = true;
      reconnectHostKey = hostKey;
      errorStage = lastErr ?? 'network';
      _setHostRuntimeState(host, HostLinkState.error, errorStage: errorStage);
      notifyListeners();
    }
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
      await prefs.saveHosts(savedHosts.values);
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
    if (session != null && !session.isClosed) {
      phase = 'online';
      currentCapabilities = session.capabilities;
    } else if (rt?.state == HostLinkState.connected) {
      phase = 'ssh';
    } else {
      phase = 'offline';
    }
    errorStage = null;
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
  }) {
    if (candidates.isEmpty) return null;
    if (preferredExecutable != null && preferredExecutable.isNotEmpty) {
      final exact = candidates.where(
        (c) =>
            c.executable == preferredExecutable &&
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
    cancelAutoReconnect();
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
        busy ||
        target.fingerprint.isEmpty ||
        !credential.hasSecret) {
      return false;
    }
    if (!fromAutoReconnect) {
      cancelAutoReconnect();
    }
    final rev = ++_revision;
    _hostCredentials[target.hostKey] = credential;
    if (focusResult) {
      _activeCredential = credential;
      busy = true;
      phase = 'discovering';
      errorStage = null;
      observedFingerprint = null;
      if (!preserveOtherHosts || verifiedHost?.hostKey == target.hostKey) {
        verifiedHost = null;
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
      if (rev != _revision) return false;

      if (focusResult) {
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
        latency = snap;
        phase = 'ssh';
        lastHostKey = target.hostKey;
      }
      savedHosts[target.hostKey] = target;
      _setHostRuntimeState(target, HostLinkState.connected, latencySnap: snap);
      notifyListeners();

      try {
        _storedCredentialKeys.remove(target.hostKey);
        await prefs.saveHosts(savedHosts.values);
        if (focusResult) {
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
      if (rev != _revision) return false;
      final merged = _buildMergedCandidates(target, found);
      _setHostRuntimeState(
        target,
        HostLinkState.connected,
        latencySnap: transport.latestLatency(target) ?? snap,
        hostCandidates: merged,
      );
      if (focusResult) {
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
      if (rev != _revision) return false;
      if (focusResult) {
        phase = verifiedHost == null ? 'offline' : 'ssh';
      }
      _captureError(error, fallback: 'discovery');
      _setHostRuntimeState(
        target,
        HostLinkState.error,
        errorStage: errorStage ?? 'network',
      );
      if (focusResult) {
        _markProgressFailed(errorStage ?? 'network');
      }
      return false;
    } finally {
      if (rev == _revision) {
        if (focusResult) {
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
          .where(
            (c) => !customAgentsForHost(config.hostKey).any(
              (custom) =>
                  custom.toAgentProfile().executable == c.executable &&
                  custom.title == c.title,
            ),
          )
          .toList();
      _rebuildCandidates(verifiedHost!, discoveredOnly);
    }
    notifyListeners();
    try {
      await prefs.saveCustomAgents(customAgents);
    } catch (_) {}
  }

  Future<void> deleteCustomAgent(String id) async {
    customAgents.removeWhere((a) => a.id == id);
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

  Future<String?> readRemoteTextFile(String remotePath) async {
    final host = verifiedHost;
    if (host == null) return null;
    final transport = transports.resolve(host.transport);
    final envPrefix = buildRemoteEnvPrefix(
      extraPath: host.extraPath,
      envVars: host.envVars,
    );
    final q = posixShellQuote(remotePath);
    final ch = await transport.openCommand(
      host,
      currentCredential,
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

  Future<bool> writeRemoteTextFile(String remotePath, String content) async {
    final host = verifiedHost;
    if (host == null) return false;
    final transport = transports.resolve(host.transport);
    final q = posixShellQuote(remotePath);
    final tmp = posixShellQuote('$remotePath.acf.tmp');
    final b64 = base64Encode(utf8.encode(content));
    final cmd =
        'printf %s ${posixShellQuote(b64)} | base64 -d > $tmp && mv $tmp $q';
    final ch = await transport.openCommand(host, currentCredential, cmd);
    try {
      await ch.done.timeout(const Duration(seconds: 15));
      return ch.exitCode == null || ch.exitCode == 0;
    } finally {
      await ch.close();
    }
  }

  void selectAgent(AgentProfile agent) {
    agent.validatePaths();
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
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
    notifyListeners();
    unawaited(_loadCachedCapabilities());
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

  Future<void> _loadCachedCapabilities() async {
    final host = verifiedHost;
    final bid = currentBackendId;
    if (host == null || bid == null) return;
    final cached = await capabilitiesCache.load(host.hostKey, bid);
    if (_disposed ||
        verifiedHost?.hostKey != host.hostKey ||
        currentBackendId != bid) {
      return;
    }
    if (cached != null) {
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
    final old = activeSession;
    activeSession = null;
    if (closeSession && old != null) unawaited(old.close());
    selectedAgent = null;
    currentCapabilities = AgentCapabilities.empty;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    notifyListeners();
  }

  /// Switches the foreground session view when jumping between concurrent
  /// conversations without closing any background running sessions.
  void focusSessionView({AgentProfile? agent, AgentSession? session}) {
    if (agent != null) {
      selectedAgent = agent;
    }
    activeSession = session;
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
    final host = hostOverride ?? verifiedHost;
    if (host == null) return null;
    final sameForeground = verifiedHost?.poolKey == host.poolKey;
    final agent = agentOverride ?? (sameForeground ? selectedAgent : null);
    if (agent == null) return null;

    final transport = transports.resolve(host.transport);
    final adapter = adapters.resolve(agent.protocol);
    final credential = credentialForMatchingPool(host);
    if (credential == null || !credential.hasSecret) return null;
    final effectiveDefaults = BackendDefaults(
      modelId: conversationOverrides?.modelId ?? currentDefaults.modelId,
      effortId: conversationOverrides?.effortId ?? currentDefaults.effortId,
      modeId: conversationOverrides?.modeId ?? currentDefaults.modeId,
    );

    try {
      final session = await adapter.open(
        transport: transport,
        host: host,
        credential: credential,
        agent: agent,
        resumeSessionId: resumeSessionId,
        defaults: effectiveDefaults,
        strictDenyPermissions: permissionPolicy.isStrictDeny,
      );
      if (updateForeground && verifiedHost?.hostKey == host.hostKey) {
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
      final session = await adapter.open(
        transport: transport,
        host: host,
        credential: credential,
        agent: agent,
        resumeSessionId: resumeSessionId,
        defaults: effectiveDefaults,
        strictDenyPermissions: permissionPolicy.isStrictDeny,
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
    currentCapabilities = next;
    notifyListeners();
    final host = verifiedHost;
    final bid = currentBackendId;
    if (host != null && bid != null) {
      unawaited(
        capabilitiesCache.save(
          host.hostKey,
          bid,
          CachedBackendProfile(capabilities: next, defaults: currentDefaults),
        ),
      );
    }
  }

  Future<void> setModel(String modelId, {bool saveAsDefault = false}) async {
    final session = activeSession;
    if (session != null && !session.isClosed) {
      final updated = await session.setModel(modelId);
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
      await capabilitiesCache.saveDefaults(host.hostKey, bid, currentDefaults);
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
    if (_cachedFilesCwd == agent.cwd &&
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
    _cachedFilesCwd = agent.cwd;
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
    final shouldResumeAgent = _wasAgentOnlineBeforePause;
    _pausedHostKey = null;
    _wasAgentOnlineBeforePause = false;

    final host = resolveHost(targetKey);
    if (host == null) return;

    final transport = transports.resolve(host.transport);
    await transport.probeAllNow();
    final updated = transport.latestLatency(host);
    if (updated != null && !isAutoReconnecting) {
      latency = updated;
      _setHostRuntimeState(host, HostLinkState.connected, latencySnap: updated);
      notifyListeners();
      // Transport is still healthy, but if agent closed during pause, resume it.
      if (shouldResumeAgent &&
          !isAgentOnline &&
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
      await prefs.saveHosts(savedHosts.values);
    } catch (_) {
      storageIssue = true;
      notifyListeners();
    }
  }

  Future<void> forgetHost(HostProfile target) async {
    final id = target.hostKey;
    savedHosts.remove(id);
    _hostRuntimes.remove(id);
    _hostCredentials.remove(id);
    _storedCredentialKeys.remove(id);
    await secureCredentials.delete(id);
    if (verifiedHost?.hostKey == id) {
      invalidateSession(clearHost: true, disconnectPool: true);
      _activeCredential = const AuthCredential.none();
    } else {
      final transport = transports.resolve(target.transport);
      unawaited(transport.disconnect(id));
      notifyListeners();
    }
    try {
      await prefs.saveHosts(savedHosts.values);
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

  void handleAppPaused() {
    ++_revision;
    cancelAutoReconnect();
    _pausedHostKey = verifiedHost?.hostKey ?? lastHostKey;
    _wasAgentOnlineBeforePause = isAgentOnline;
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    for (final rt in _hostRuntimes.values) {
      rt.state = HostLinkState.offline;
      rt.latency = null;
    }
    unawaited(transports.disconnectAll());
    busy = false;
    latency = null;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    notifyListeners();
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
    _disposed = true;
    unawaited(_lostSub?.cancel());
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    unawaited(transports.disconnectAll());
    super.dispose();
  }
}
