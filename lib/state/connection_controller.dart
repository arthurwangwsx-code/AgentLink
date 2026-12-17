import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backends/agent_adapter.dart';
import '../backends/discovery_registry.dart';
import '../backends/remote_file_staging.dart';
import '../core/errors.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/connection_metrics.dart';
import '../domain/host_profile.dart';
import '../storage/capabilities_cache_store.dart';
import '../storage/preferences_store.dart';
import '../transport/transport_registry.dart';
import 'permission_policy_controller.dart';

class ConnectionController extends ChangeNotifier {
  final TransportRegistry transports;
  final BackendAdapterRegistry adapters;
  final DiscoveryRegistry discovery;
  final RemoteFileStaging fileStaging;
  final PreferencesStore prefs;
  final CapabilitiesCacheStore capabilitiesCache;
  final PermissionPolicyController permissionPolicy;

  final Map<String, HostProfile> savedHosts = {};
  final List<AgentProfile> candidates = [];

  HostProfile? verifiedHost;
  AgentProfile? selectedAgent;
  AgentSession? activeSession;
  AgentCapabilities currentCapabilities = AgentCapabilities.empty;
  BackendDefaults currentDefaults = const BackendDefaults();
  String _password = '';
  final Map<String, String> _hostPasswords = {};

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
    CapabilitiesCacheStore? capabilitiesCache,
    PermissionPolicyController? permissionPolicy,
  }) : transports = transports ?? TransportRegistry(),
       adapters = adapters ?? BackendAdapterRegistry(),
       discovery = discovery ?? const DiscoveryRegistry(),
       fileStaging = fileStaging ?? const RemoteFileStaging(),
       prefs = prefs ?? PreferencesStore(),
       capabilitiesCache = capabilitiesCache ?? CapabilitiesCacheStore(),
       permissionPolicy = permissionPolicy ?? PermissionPolicyController() {
    _lostSub = this.transports
        .resolve(TransportKind.ssh)
        .onConnectionLost
        .listen(_handleTransportDrop);
  }

  String get currentPassword => _password;

  bool hasCachedPassword(String hostKey) =>
      (_hostPasswords[hostKey] ?? '').isNotEmpty;

  String? cachedPasswordFor(String hostKey) => _hostPasswords[hostKey];

  bool get isAgentOnline => activeSession != null && !activeSession!.isClosed;

  bool get isSshVerified => verifiedHost != null;

  String get statusStage => errorStage ?? phase;

  String? get currentBackendId {
    final agent = selectedAgent;
    if (agent == null) return null;
    return '${agent.protocol.wireName}:${agent.executable}';
  }

  Future<void> loadHosts() async {
    try {
      final loaded = await prefs.loadHosts();
      savedHosts
        ..clear()
        ..addAll(loaded);
      notifyListeners();
    } catch (_) {}
  }

  void setPasswordInMemory(String value) {
    if (_password == value) return;
    _password = value;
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

  Future<bool> testAndDiscover(HostProfile target, String password) async {
    if (!target.isValidEndpoint ||
        busy ||
        target.fingerprint.isEmpty ||
        password.isEmpty) {
      return false;
    }
    final rev = ++_revision;
    _password = password;
    _hostPasswords[target.hostKey] = password;
    busy = true;
    phase = 'discovering';
    errorStage = null;
    observedFingerprint = null;
    verifiedHost = null;
    candidates.clear();
    notifyListeners();

    final transport = transports.resolve(target.transport);
    final credential = AuthCredential.password(password);

    try {
      final snap = await transport.ensureConnected(target, credential);
      if (rev != _revision) return false;

      verifiedHost = target;
      latency = snap;
      phase = 'ssh';
      savedHosts[target.hostKey] = target;
      notifyListeners();

      try {
        await prefs.saveHosts(savedHosts.values);
      } catch (_) {
        storageIssue = true;
      }

      final found = await discovery.discover(transport, target, credential);
      if (rev != _revision) return false;
      candidates
        ..clear()
        ..addAll(found);
      latency = transport.latestLatency(target) ?? latency;
      return true;
    } catch (error) {
      if (rev != _revision) return false;
      phase = verifiedHost == null ? 'offline' : 'ssh';
      _captureError(error, fallback: 'discovery');
      return false;
    } finally {
      if (rev == _revision) {
        busy = false;
        notifyListeners();
      }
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
    if (_disposed || verifiedHost?.hostKey != host.hostKey || currentBackendId != bid) {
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

  void clearSelectedAgent() {
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    selectedAgent = null;
    currentCapabilities = AgentCapabilities.empty;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    notifyListeners();
  }

  Future<bool> connectAgent({
    String? resumeSessionId,
    BackendDefaults? conversationOverrides,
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
    final credential = AuthCredential.password(_password);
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
      if (prev != null) unawaited(prev.close());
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
    }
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
    if (saveAsDefault) {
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
    if (saveAsDefault) {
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
      credential: AuthCredential.password(_password),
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
      credential: AuthCredential.password(_password),
      cwd: agent.cwd,
    );
    _cachedFiles = files;
    _cachedFilesAt = DateTime.now();
    _cachedFilesCwd = agent.cwd;
    return files;
  }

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

  Future<bool> switchHost(HostProfile target, {String? password}) async {
    final secret = password ?? _hostPasswords[target.hostKey] ?? '';
    if (secret.isEmpty) return false;
    final stored = savedHosts[target.hostKey] ?? target;
    final effective = stored.fingerprint.isNotEmpty ? stored : target;
    if (effective.fingerprint.isEmpty) return false;
    invalidateSession(clearHost: true, disconnectPool: false);
    return testAndDiscover(effective, secret);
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
    _hostPasswords.remove(id);
    if (verifiedHost?.hostKey == id) {
      invalidateSession(clearHost: true, disconnectPool: true);
      _password = '';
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
