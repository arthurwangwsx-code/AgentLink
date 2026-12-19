import 'dart:async';

import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/backends/discovery_registry.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/stream_events.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/ssh/key_generator.dart';
import 'package:agent_chat_flutter/transport/transport_registry.dart';
import 'package:agent_chat_flutter/ui/settings/pages/host_connection_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemorySecureBackend implements SecureKeyValueBackend {
  final Map<String, String> store = {};

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> write(String key, String value) async => store[key] = value;

  @override
  Future<void> delete(String key) async => store.remove(key);
}

class _FakeTransport extends ChatTransport {
  final _lost = StreamController<String>.broadcast();
  final List<(HostProfile, AuthCredential)> connectCalls = [];

  @override
  TransportKind get kind => TransportKind.ssh;

  @override
  Stream<String> get onConnectionLost => _lost.stream;

  @override
  Future<void> verifyHost(HostProfile host) async {}

  @override
  Future<LatencySnapshot> ensureConnected(
    HostProfile host,
    AuthCredential credential,
  ) async {
    connectCalls.add((host, credential));
    return LatencySnapshot(
      rttMs: 18,
      reusedConnection: false,
      measuredAt: DateTime.now(),
    );
  }

  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async => throw UnimplementedError();

  @override
  Future<LatencySnapshot?> ping(HostProfile host) async => null;

  @override
  Future<void> probeAllNow() async {}

  @override
  LatencySnapshot? latestLatency(HostProfile host) => null;

  @override
  Future<void> disconnect(String hostKey) async {}

  @override
  Future<void> disconnectAll() async {
    await _lost.close();
  }
}

class _FakeDiscovery extends DiscoveryRegistry {
  final List<AgentProfile> found;
  _FakeDiscovery(this.found);

  @override
  Future<List<AgentProfile>> discover(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
  ) async => found;
}

class _FakeOnlineSession extends AgentSession {
  final _events = StreamController<AgentStreamEvent>.broadcast();
  bool closed = false;

  @override
  String? get remoteSessionId => 'remote-1';

  @override
  bool get isClosed => closed;

  @override
  AgentCapabilities get capabilities => AgentCapabilities.empty;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async => 'end_turn';

  @override
  Future<bool> cancel() async => true;

  @override
  Future<void> close() async {
    closed = true;
    await _events.close();
  }
}

class _FakeAdapter implements AgentBackendAdapter {
  @override
  final BackendProtocol protocol;
  int openCount = 0;

  _FakeAdapter(this.protocol);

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
    openCount++;
    return _FakeOnlineSession();
  }
}

TransportRegistry _reg(_FakeTransport t) =>
    TransportRegistry(transports: {TransportKind.ssh: t});

BackendAdapterRegistry _adapters(List<_FakeAdapter> list) =>
    BackendAdapterRegistry(adapters: {for (final a in list) a.protocol: a});

void main() {
  const host = HostProfile(
    '100.64.0.28',
    22,
    'demo',
    'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    TransportKind.ssh,
    'Mac Mini',
    SshAuthMethod.password,
    true,
  );
  const codex = AgentProfile('Codex', '/usr/local/bin/codex', '/work', [
    'exec',
    '--json',
  ], BackendProtocol.codexJsonl);
  const claude = AgentProfile('Claude Code', '/usr/local/bin/claude', '/work', [
    '-p',
  ], BackendProtocol.claudeStreamJson);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Cold-Start Auto-Reconnect & Credential Persistence', () {
    test('Password login persists credentials and cold-start auto-reconnects SSH + last Agent', () async {
      final secureBackend = _InMemorySecureBackend();
      final transport1 = _FakeTransport();
      final codexAdapter1 = _FakeAdapter(BackendProtocol.codexJsonl);
      final claudeAdapter1 = _FakeAdapter(BackendProtocol.claudeStreamJson);

      final conn1 = ConnectionController(
        transports: _reg(transport1),
        adapters: _adapters([codexAdapter1, claudeAdapter1]),
        discovery: _FakeDiscovery([codex, claude]),
        secureCredentials: SecureCredentialsStore(backend: secureBackend),
      );
      addTearDown(conn1.dispose);

      final connected = await conn1.testAndDiscoverWithCredential(
        host,
        const AuthCredential.password('my-ssh-secret'),
      );
      expect(connected, isTrue);
      conn1.selectAgent(claude);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(secureBackend.store, isNotEmpty);

      // Cold restart with brand-new controllers sharing persistent storage!
      final transport2 = _FakeTransport();
      final codexAdapter2 = _FakeAdapter(BackendProtocol.codexJsonl);
      final claudeAdapter2 = _FakeAdapter(BackendProtocol.claudeStreamJson);
      final conn2 = ConnectionController(
        transports: _reg(transport2),
        adapters: _adapters([codexAdapter2, claudeAdapter2]),
        discovery: _FakeDiscovery([codex, claude]),
        secureCredentials: SecureCredentialsStore(backend: secureBackend),
      );
      addTearDown(conn2.dispose);
      final chat2 = ChatController(connection: conn2);
      addTearDown(chat2.dispose);

      await conn2.loadHosts();
      expect(conn2.hasSavedCredentialFor(host.hostKey), isTrue);

      final reconnected = await conn2.tryAutoReconnectLastHost();
      expect(reconnected, isTrue);
      expect(conn2.verifiedHost?.hostKey, host.hostKey);
      expect(transport2.connectCalls, hasLength(1));
      expect(transport2.connectCalls.first.$2.password, 'my-ssh-secret');

      // Restores previously selected Claude Code (not first candidate Codex).
      final restoredAgent = conn2.resolveBestAutoConnectAgent();
      expect(restoredAgent?.executable, claude.executable);
      expect(
        conn2.resolveBestAutoConnectAgent(
          preferredExecutable: claude.executable,
          preferredProtocolWire: claude.protocol.wireName,
          preferredCwd: '/other-workspace',
          preferredArgs: claude.args,
        ),
        isNull,
      );
      expect(
        conn2.resolveBestAutoConnectAgent(
          preferredExecutable: claude.executable,
          preferredProtocolWire: claude.protocol.wireName,
          preferredCwd: claude.cwd,
          preferredArgs: const ['different-args'],
        ),
        isNull,
      );
      conn2.selectAgent(restoredAgent!);
      chat2.openForAgent(conn2.verifiedHost!, restoredAgent);
      final agentOnline = await chat2.connectActiveAgent();
      expect(agentOnline, isTrue);
      expect(conn2.isAgentOnline, isTrue);
      expect(claudeAdapter2.openCount, 1);
    });

    test(
      'Private key + passphrase persists and auto-reconnects after restart',
      () async {
        final pair = await SshKeyGenerator.generateEd25519(
          comment: 'auto@test',
        );
        final keyHost = host.copyWith(
          authMethod: SshAuthMethod.privateKey,
          rememberCredentials: true,
        );
        final secureBackend = _InMemorySecureBackend();
        final transport1 = _FakeTransport();

        final conn1 = ConnectionController(
          transports: _reg(transport1),
          discovery: _FakeDiscovery([codex]),
          secureCredentials: SecureCredentialsStore(backend: secureBackend),
        );
        addTearDown(conn1.dispose);

        final ok1 = await conn1.testAndDiscoverWithCredential(
          keyHost,
          AuthCredential.privateKey(
            pair.privateKeyOpenSshPem,
            passphrase: 'key-pass-123',
          ),
        );
        expect(ok1, isTrue);

        final transport2 = _FakeTransport();
        final conn2 = ConnectionController(
          transports: _reg(transport2),
          discovery: _FakeDiscovery([codex]),
          secureCredentials: SecureCredentialsStore(backend: secureBackend),
        );
        addTearDown(conn2.dispose);

        await conn2.loadHosts();
        final ok2 = await conn2.tryAutoReconnectLastHost();
        expect(ok2, isTrue);
        expect(transport2.connectCalls, hasLength(1));
        final usedCred = transport2.connectCalls.first.$2;
        expect(usedCred.method, SshAuthMethod.privateKey);
        expect(usedCred.privateKeyPem, pair.privateKeyOpenSshPem);
        expect(usedCred.passphrase, 'key-pass-123');
      },
    );

    test(
      'Falls back to saved host with credentials when lastHostKey is missing',
      () async {
        final secureBackend = _InMemorySecureBackend();
        final credsStore = SecureCredentialsStore(backend: secureBackend);
        await credsStore.save(
          host.hostKey,
          const AuthCredential.password('fallback-pw'),
        );

        final transport = _FakeTransport();
        final conn = ConnectionController(
          transports: _reg(transport),
          discovery: _FakeDiscovery([codex]),
          secureCredentials: credsStore,
        );
        addTearDown(conn.dispose);
        await conn.prefs.saveHosts([host]);

        await conn.loadHosts();
        expect(conn.lastHostKey, isNull);
        final ok = await conn.tryAutoReconnectLastHost();
        expect(ok, isTrue);
        expect(conn.verifiedHost?.hostKey, host.hostKey);
      },
    );

    test('Respects explicit opt-out (rememberCredentials: false)', () async {
      final secureBackend = _InMemorySecureBackend();
      final transport1 = _FakeTransport();
      final conn1 = ConnectionController(
        transports: _reg(transport1),
        discovery: _FakeDiscovery([codex]),
        secureCredentials: SecureCredentialsStore(backend: secureBackend),
      );
      addTearDown(conn1.dispose);

      await conn1.testAndDiscoverWithCredential(
        host,
        const AuthCredential.password('secret-1'),
      );
      expect(secureBackend.store, isNotEmpty);

      await conn1.testAndDiscoverWithCredential(
        host.copyWith(rememberCredentials: false),
        const AuthCredential.password('secret-1'),
      );
      expect(secureBackend.store, isEmpty);

      final transport2 = _FakeTransport();
      final conn2 = ConnectionController(
        transports: _reg(transport2),
        discovery: _FakeDiscovery([codex]),
        secureCredentials: SecureCredentialsStore(backend: secureBackend),
      );
      addTearDown(conn2.dispose);
      await conn2.loadHosts();
      expect(await conn2.tryAutoReconnectLastHost(), isFalse);
      expect(transport2.connectCalls, isEmpty);
    });

    test(
      'Never auto-reconnects an unpinned host lacking SHA256 fingerprint',
      () async {
        final secureBackend = _InMemorySecureBackend();
        final credsStore = SecureCredentialsStore(backend: secureBackend);
        final unpinned = host.pinned('');
        await credsStore.save(
          unpinned.hostKey,
          const AuthCredential.password('pw'),
        );

        final transport = _FakeTransport();
        final conn = ConnectionController(
          transports: _reg(transport),
          discovery: _FakeDiscovery([codex]),
          secureCredentials: credsStore,
        );
        addTearDown(conn.dispose);
        await conn.prefs.saveHosts([unpinned]);
        await conn.prefs.saveLastHostKey(unpinned.hostKey);
        await conn.loadHosts();

        expect(await conn.tryAutoReconnectLastHost(), isFalse);
        expect(transport.connectCalls, isEmpty);
      },
    );

    test(
      'Stale Keychain entry never revives opt-out or selects another host',
      () async {
        final store = SecureCredentialsStore(backend: _InMemorySecureBackend());
        final transport = _FakeTransport();
        final conn = ConnectionController(
          transports: _reg(transport),
          discovery: _FakeDiscovery([codex]),
          secureCredentials: store,
        );
        addTearDown(conn.dispose);
        final optedOut = host.copyWith(rememberCredentials: false);
        final other = host.copyWith(host: 'trusted-other.test');
        await store.save(
          optedOut.hostKey,
          const AuthCredential.password('stale'),
        );
        await store.save(
          other.hostKey,
          const AuthCredential.password('different'),
        );
        await conn.prefs.saveHosts([optedOut, other]);
        await conn.prefs.saveLastHostKey(optedOut.hostKey);
        await conn.loadHosts();
        expect(conn.hasSavedCredentialFor(optedOut.hostKey), isFalse);
        expect(conn.savedHosts[optedOut.hostKey]?.rememberCredentials, isFalse);
        expect(await conn.tryAutoReconnectLastHost(), isFalse);
        expect(transport.connectCalls, isEmpty);
      },
    );
  });

  group('HostConnectionPage UX: Prefill & 1-Tap Reconnect', () {
    testWidgets(
      'Preserves explicit Remember Credentials preference and prefills saved host',
      (tester) async {
        final secureBackend = _InMemorySecureBackend();
        final credsStore = SecureCredentialsStore(backend: secureBackend);
        await credsStore.save(
          host.hostKey,
          const AuthCredential.password('saved-pw'),
        );

        final transport = _FakeTransport();
        final conn = ConnectionController(
          transports: _reg(transport),
          discovery: _FakeDiscovery([codex]),
          secureCredentials: credsStore,
        );
        addTearDown(conn.dispose);
        await conn.prefs.saveHosts([host]);
        await conn.prefs.saveLastHostKey(host.hostKey);
        await conn.loadHosts();

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HostConnectionPage(
              connection: conn,
              chatRunning: false,
              onOpenAgent: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('· 已保存凭据'), findsOneWidget);
        final quickBtn = find.byKey(Key('quickConnectHost_${host.hostKey}'));
        expect(quickBtn, findsOneWidget);

        expect(find.text('100.64.0.28'), findsOneWidget);
        final listScroll = find.byType(Scrollable).first;
        final rememberTile = find.byKey(const Key('rememberCredentialsSwitch'));
        await tester.scrollUntilVisible(
          rememberTile,
          250,
          scrollable: listScroll,
        );
        final sw = tester.widget<SwitchListTile>(rememberTile);
        expect(sw.value, isTrue);

        await tester.scrollUntilVisible(quickBtn, -250, scrollable: listScroll);
        await tester.ensureVisible(quickBtn);
        await tester.pumpAndSettle();
        await tester.tap(quickBtn);
        await tester.pumpAndSettle();
        expect(conn.verifiedHost?.hostKey, host.hostKey);
        expect(transport.connectCalls, hasLength(1));
      },
    );
  });
}
