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

  String phase = 'offline';
  String? errorStage;
  String? observedFingerprint;
  LatencySnapshot? latency;
  bool busy = false;
  bool storageIssue = false;

  int _revision = 0;
  bool _disposed = false;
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

  Future<bool> tryAutoReconnectLastHost() async {
    if (!autoReconnectLastHost || verifiedHost != null || busy) return false;

    // 1. Try the explicitly remembered last host first.
    HostProfile? target;
    AuthCredential? cred;
    final preferredKey = lastHostKey;
    if (preferredKey != null) {
      final candidate = savedHosts[preferredKey];
      if (candidate != null &&
          candidate.rememberCredentials &&
          candidate.fingerprint.isNotEmpty) {
        final c = await secureCredentials.read(candidate.hostKey);
        if (c != null && c.hasSecret) {
          target = candidate;
          cred = c;
        }
      }
    }

    // Legacy profiles without a last host may restore only when unambiguous.
    // A failed or unavailable preferred host never silently selects another.
    if ((target == null || cred == null) && preferredKey == null) {
      final eligible = savedHosts.values.where(
        (h) => h.rememberCredentials && h.fingerprint.isNotEmpty,
      );
      if (eligible.length == 1) {
        final candidate = eligible.single;
        final c = await secureCredentials.read(candidate.hostKey);
        if (c != null && c.hasSecret) {
          target = candidate;
          cred = c;
        }
      }
    }

    if (target == null || cred == null) return false;
    return testAndDiscoverWithCredential(target, cred);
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
    final oldSession = activeSession;
    activeSession = null;
    if (oldSession != null) unawaited(oldSession.close());

    if (disconnectPool && verifiedHost != null) {
      final transport = transports.resolve(verifiedHost!.transport);
      unawaited(transport.disconnect(verifiedHost!.hostKey));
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
    AuthCredential credential,
  ) async {
    if (!target.isValidEndpoint ||
        busy ||
        target.fingerprint.isEmpty ||
        !credential.hasSecret) {
      return false;
    }
    final rev = ++_revision;
    _activeCredential = credential;
    _hostCredentials[target.hostKey] = credential;
    busy = true;
    phase = 'discovering';
    errorStage = null;
    observedFingerprint = null;
    verifiedHost = null;
    candidates.clear();
    linkProgress = const [
      LinkProgressStep(id: 'tcp', status: LinkStepStatus.running),
      LinkProgressStep(id: 'fingerprint'),
      LinkProgressStep(id: 'auth'),
      LinkProgressStep(id: 'discovery'),
    ];
    notifyListeners();

    final transport = transports.resolve(target.transport);
    final connectSw = Stopwatch()..start();

    try {
      final snap = await transport.ensureConnected(target, credential);
      connectSw.stop();
      if (rev != _revision) return false;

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
        const LinkProgressStep(id: 'discovery', status: LinkStepStatus.running),
      ];

      verifiedHost = target;
      latency = snap;
      phase = 'ssh';
      savedHosts[target.hostKey] = target;
      lastHostKey = target.hostKey;
      notifyListeners();

      try {
        _storedCredentialKeys.remove(target.hostKey);
        await prefs.saveHosts(savedHosts.values);
        await prefs.saveLastHostKey(target.hostKey);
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
      _rebuildCandidates(target, found);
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
      return true;
    } catch (error) {
      if (rev != _revision) return false;
      phase = verifiedHost == null ? 'offline' : 'ssh';
      _captureError(error, fallback: 'discovery');
      _markProgressFailed(errorStage ?? 'network');
      return false;
    } finally {
      if (rev == _revision) {
        busy = false;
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

  void _rebuildCandidates(HostProfile host, List<AgentProfile> discovered) {
    final fallbackCwd = host.defaultCwd.trim().isNotEmpty
        ? host.defaultCwd.trim()
        : (discovered.isNotEmpty ? discovered.first.cwd : '/');
    final merged = <AgentProfile>[...discovered];
    for (final custom in customAgentsForHost(host.hostKey)) {
      final profile = custom.toAgentProfile(fallbackCwd: fallbackCwd);
      if (profile.executable.isEmpty) continue;
      merged.add(profile);
    }
    candidates
      ..clear()
      ..addAll(merged);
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
  Future<AgentSession?> openIndependentSession({
    AgentProfile? agentOverride,
    String? resumeSessionId,
    BackendDefaults? conversationOverrides,
  }) async {
    final host = verifiedHost;
    final agent = agentOverride ?? selectedAgent;
    if (host == null || agent == null) return null;

    final transport = transports.resolve(host.transport);
    final adapter = adapters.resolve(agent.protocol);
    final credential = currentCredential;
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
      activeSession = session;
      latency = transport.latestLatency(host) ?? latency;
      phase = 'online';
      onCapabilitiesUpdated(session.capabilities);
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

    final rev = ++_revision;
    busy = true;
    phase = 'agentConnecting';
    errorStage = null;
    notifyListeners();

    final transport = transports.resolve(host.transport);
    final adapter = adapters.resolve(agent.protocol);
    final credential = currentCredential;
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
  }) async {
    final host = verifiedHost;
    final agent = selectedAgent;
    if (host == null || agent == null) throw const LinkIssue('closed');
    final transport = transports.resolve(host.transport);
    return fileStaging.stageBytes(
      transport: transport,
      host: host,
      credential: currentCredential,
      cwd: agent.cwd,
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

  Future<void> handleAppResumed() async {
    final host = verifiedHost;
    if (host == null) return;
    final transport = transports.resolve(host.transport);
    await transport.probeAllNow();
    final updated = transport.latestLatency(host);
    if (updated != null) {
      latency = updated;
      notifyListeners();
    }
  }

  Future<bool> switchHost(
    HostProfile target, {
    String? password,
    AuthCredential? credential,
  }) async {
    final cred =
        credential ??
        (password != null && password.isNotEmpty
            ? AuthCredential.password(password)
            : _hostCredentials[target.hostKey]) ??
        (target.rememberCredentials
            ? await secureCredentials.read(target.hostKey)
            : null);
    if (cred == null || !cred.hasSecret) return false;
    final stored = savedHosts[target.hostKey] ?? target;
    final effective = stored.fingerprint.isNotEmpty ? stored : target;
    if (effective.fingerprint.isEmpty) return false;
    invalidateSession(clearHost: true, disconnectPool: false);
    return testAndDiscoverWithCredential(effective, cred);
  }

  Future<void> renameHostLabel(HostProfile target, String label) async {
    final updated = target.withLabel(label);
    savedHosts[updated.hostKey] = updated;
    if (verifiedHost?.hostKey == updated.hostKey) {
      verifiedHost = updated;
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

  void markUnconfirmedDisconnect() {
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    phase = verifiedHost == null ? 'offline' : 'ssh';
    errorStage = 'unconfirmed';
    notifyListeners();
  }

  void markStopped(bool confirmed) {
    errorStage = confirmed ? 'stopped' : 'unconfirmed';
    notifyListeners();
  }

  void clearError() {
    if (errorStage == null) return;
    errorStage = null;
    notifyListeners();
  }

  void handleAppPaused() {
    ++_revision;
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    unawaited(transports.disconnectAll());
    busy = false;
    latency = null;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    notifyListeners();
  }

  void _handleTransportDrop(String hostKey) {
    if (verifiedHost?.hostKey != hostKey) return;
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
