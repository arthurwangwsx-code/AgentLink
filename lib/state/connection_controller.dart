import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backends/agent_adapter.dart';
import '../backends/discovery_registry.dart';
import '../core/errors.dart';
import '../domain/agent_profile.dart';
import '../domain/connection_metrics.dart';
import '../domain/host_profile.dart';
import '../storage/preferences_store.dart';
import '../transport/transport_registry.dart';

class ConnectionController extends ChangeNotifier {
  final TransportRegistry transports;
  final BackendAdapterRegistry adapters;
  final DiscoveryRegistry discovery;
  final PreferencesStore prefs;

  final Map<String, HostProfile> savedHosts = {};
  final List<AgentProfile> candidates = [];

  HostProfile? verifiedHost;
  AgentProfile? selectedAgent;
  AgentSession? activeSession;
  String _password = '';

  String phase = 'offline';
  String? errorStage;
  String? observedFingerprint;
  LatencySnapshot? latency;
  bool busy = false;
  bool storageIssue = false;

  int _revision = 0;
  bool _disposed = false;
  StreamSubscription<String>? _lostSub;

  void _notify() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void notifyListeners() {
    _notify();
  }

  ConnectionController({
    TransportRegistry? transports,
    BackendAdapterRegistry? adapters,
    DiscoveryRegistry? discovery,
    PreferencesStore? prefs,
  }) : transports = transports ?? TransportRegistry(),
       adapters = adapters ?? BackendAdapterRegistry(),
       discovery = discovery ?? const DiscoveryRegistry(),
       prefs = prefs ?? PreferencesStore() {
    _lostSub = this.transports
        .resolve(TransportKind.ssh)
        .onConnectionLost
        .listen(_handleTransportDrop);
  }

  String get currentPassword => _password;

  bool get isAgentOnline => activeSession != null && !activeSession!.isClosed;

  bool get isSshVerified => verifiedHost != null;

  String get statusStage => errorStage ?? phase;

  Future<void> loadHosts() async {
    try {
      final loaded = await prefs.loadHosts();
      savedHosts
        ..clear()
        ..addAll(loaded);
      _notify();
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
        _notify();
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
      _notify();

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
        _notify();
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
    notifyListeners();
  }

  void clearSelectedAgent() {
    final old = activeSession;
    activeSession = null;
    if (old != null) unawaited(old.close());
    selectedAgent = null;
    phase = verifiedHost == null ? 'offline' : 'ssh';
    notifyListeners();
  }

  Future<bool> connectAgent({String? resumeSessionId}) async {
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

    try {
      final session = await adapter.open(
        transport: transport,
        host: host,
        credential: credential,
        agent: agent,
        resumeSessionId: resumeSessionId,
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
      return true;
    } catch (error) {
      if (rev != _revision) return false;
      phase = 'ssh';
      _captureError(error, fallback: 'agent');
      return false;
    } finally {
      if (rev == _revision) {
        busy = false;
        _notify();
      }
    }
  }

  Future<void> refreshLatency() async {
    final host = verifiedHost;
    if (host == null) return;
    final transport = transports.resolve(host.transport);
    final updated = await transport.ping(host);
    if (updated != null) {
      latency = updated;
      _notify();
    }
  }

  Future<void> forgetHost(HostProfile target) async {
    final id = target.hostKey;
    savedHosts.remove(id);
    if (verifiedHost?.hostKey == id) {
      invalidateSession(clearHost: true, disconnectPool: true);
      _password = '';
    } else {
      final transport = transports.resolve(target.transport);
      unawaited(transport.disconnect(id));
      _notify();
    }
    try {
      await prefs.saveHosts(savedHosts.values);
    } catch (_) {
      storageIssue = true;
      _notify();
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
      _notify();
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
