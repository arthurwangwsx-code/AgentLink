import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/backends/discovery_registry.dart';
import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/stream_events.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/transport_registry.dart';
import 'package:agent_chat_flutter/ui/chat/chat_page.dart';
import 'package:agent_chat_flutter/ui/drawer/chat_drawer.dart';
import 'package:agent_chat_flutter/ui/settings/pages/host_connection_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemSecureBackend implements SecureKeyValueBackend {
  final Map<String, String> store = {};

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> write(String key, String value) async => store[key] = value;

  @override
  Future<void> delete(String key) async => store.remove(key);
}

class _FlakyMultiHostTransport extends ChatTransport {
  final _lost = StreamController<String>.broadcast();
  final Map<String, List<Object?>> scriptedOutcomes = {};
  final List<(HostProfile, AuthCredential)> connectCalls = [];
  final Map<String, LatencySnapshot> liveLatency = {};

  void emitDrop(String hostKey) {
    liveLatency.remove(hostKey);
    if (!_lost.isClosed) _lost.add(hostKey);
  }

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
    final queue = scriptedOutcomes[host.hostKey];
    if (queue != null && queue.isNotEmpty) {
      final outcome = queue.removeAt(0);
      if (outcome is Object) throw outcome;
    }
    final snap = LatencySnapshot(
      rttMs: 14,
      reusedConnection: false,
      measuredAt: DateTime.now(),
    );
    liveLatency[host.hostKey] = snap;
    return snap;
  }

  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async => throw UnimplementedError();

  @override
  Future<LatencySnapshot?> ping(HostProfile host) async =>
      liveLatency[host.hostKey];

  @override
  Future<void> probeAllNow() async {}

  @override
  LatencySnapshot? latestLatency(HostProfile host) => liveLatency[host.hostKey];

  @override
  Future<void> disconnect(String hostKey) async {
    liveLatency.remove(hostKey);
  }

  @override
  Future<void> disconnectAll() async {
    liveLatency.clear();
  }

  Future<void> dispose() async {
    await _lost.close();
  }
}

class _PerHostDiscovery extends DiscoveryRegistry {
  final Map<String, List<AgentProfile>> byHost;
  final List<AgentProfile> fallback;

  _PerHostDiscovery({this.byHost = const {}, this.fallback = const []});

  @override
  Future<List<AgentProfile>> discover(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
  ) async => byHost[host.hostKey] ?? fallback;
}

class _RecordedSession extends AgentSession {
  final String hostKey;
  final String? resumedId;
  final _events = StreamController<AgentStreamEvent>.broadcast();
  bool closed = false;
  final List<String> sentPrompts = [];

  _RecordedSession({required this.hostKey, this.resumedId});

  @override
  String? get remoteSessionId => resumedId ?? 'remote-$hostKey';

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
  }) async {
    sentPrompts.add(input.text);
    onSessionBound?.call(remoteSessionId!);
    onDelta?.call('Reply from $hostKey: ${input.text}');
    return 'end_turn';
  }

  @override
  Future<bool> cancel() async => true;

  @override
  Future<void> close() async {
    closed = true;
    await _events.close();
  }
}

class _RecordingAdapter implements AgentBackendAdapter {
  @override
  final BackendProtocol protocol;
  final List<({HostProfile host, AgentProfile agent, String? resumeSessionId})>
  opens = [];
  final List<_RecordedSession> sessions = [];

  _RecordingAdapter(this.protocol);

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
    opens.add((host: host, agent: agent, resumeSessionId: resumeSessionId));
    final session = _RecordedSession(
      hostKey: host.hostKey,
      resumedId: resumeSessionId,
    );
    sessions.add(session);
    return session;
  }
}

void main() {
  const hostA = HostProfile(
    '192.0.2.214',
    22,
    'ai',
    'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    TransportKind.ssh,
    'Codex Mac',
    SshAuthMethod.password,
    true,
    '/home/demo/work',
  );
  const hostB = HostProfile(
    '192.0.2.126',
    22,
    'ubuntu',
    'SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB',
    TransportKind.ssh,
    'GPU Linux',
    SshAuthMethod.password,
    true,
    '/srv/gpu',
  );
  const codex = AgentProfile(
    'Codex',
    '/usr/local/bin/codex',
    '/home/demo/work',
    ['exec', '--json'],
    BackendProtocol.codexJsonl,
  );
  const claude = AgentProfile(
    'Claude Code',
    '/usr/local/bin/claude',
    '/srv/gpu',
    ['-p'],
    BackendProtocol.claudeStreamJson,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'an orphaned conversation never falls back to an unrelated live host',
    () async {
      final transport = _FlakyMultiHostTransport();
      addTearDown(transport.dispose);
      final adapter = _RecordingAdapter(BackendProtocol.codexJsonl);
      final conn = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport},
        ),
        adapters: BackendAdapterRegistry(
          adapters: {BackendProtocol.codexJsonl: adapter},
        ),
        discovery: _PerHostDiscovery(fallback: const [codex]),
        secureCredentials: SecureCredentialsStore(backend: _MemSecureBackend()),
      );
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      expect(
        await conn.testAndDiscoverWithCredential(
          hostA,
          const AuthCredential.password('fixture'),
        ),
        isTrue,
      );
      conn.selectAgent(codex);
      chat.openForAgent(hostB, codex);
      final id = chat.activeId;
      expect(await chat.connectConversation(id), isFalse);
      await chat.sendMessage('local-only', targetConversationId: id);
      expect(adapter.opens, isEmpty);
      expect(chat.activeConversation?.entries, isEmpty);
      expect(
        await conn.resolveLaunchAutoReconnectHostKey(
          preferredHostKey: hostB.hostKey,
        ),
        isNull,
      );
      expect(
        await conn.openIndependentSession(
          hostOverride: hostB,
          agentOverride: codex,
        ),
        isNull,
      );
      await expectLater(
        conn.stageFile(
          hostOverride: hostB,
          cwdOverride: '/demo',
          fileName: 'fixture.txt',
          bytes: Uint8List(1),
        ),
        throwsA(
          isA<LinkIssue>().having((e) => e.stage, 'stage', 'authentication'),
        ),
      );
      expect(transport.connectCalls.length, 1);
    },
  );

  group('Multi-Host Management & Cross-Host Conversations', () {
    test('HostProfile.cloneAsNew coexists alongside original host even on same IP/user/port', () async {
      final secure = SecureCredentialsStore(backend: _MemSecureBackend());
      final conn = ConnectionController(secureCredentials: secure);
      addTearDown(conn.dispose);

      await conn.saveHostProfile(
        hostA,
        credential: const AuthCredential.password('pw-mac'),
      );
      final sibling = hostA
          .cloneAsNew(copySuffix: '副本', newProfileId: 'p_claude')
          .withLabel('Claude Mac');
      expect(sibling.hostKey, isNot(hostA.hostKey));
      expect(sibling.poolKey, hostA.poolKey);

      await conn.saveHostProfile(
        sibling,
        credential: conn.credentialForMatchingPool(sibling),
      );
      expect(conn.savedHosts.length, 2);
      expect(conn.savedHosts[hostA.hostKey]?.displayLabel, 'Codex Mac');
      expect(conn.savedHosts[sibling.hostKey]?.displayLabel, 'Claude Mac');

      // Verify persistence across reload.
      final conn2 = ConnectionController(secureCredentials: secure);
      addTearDown(conn2.dispose);
      await conn2.loadHosts();
      expect(conn2.savedHosts.length, 2);
      expect(conn2.hasSavedCredentialFor(hostA.hostKey), isTrue);
      expect(conn2.hasSavedCredentialFor(sibling.hostKey), isTrue);
    });

    test('Maintains concurrent connections across multiple hosts and routes chats to their bound host', () async {
      final transport = _FlakyMultiHostTransport();
      addTearDown(transport.dispose);
      final codexAdapter = _RecordingAdapter(BackendProtocol.codexJsonl);
      final claudeAdapter = _RecordingAdapter(BackendProtocol.claudeStreamJson);
      final secure = SecureCredentialsStore(backend: _MemSecureBackend());

      final conn = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport},
        ),
        adapters: BackendAdapterRegistry(
          adapters: {
            BackendProtocol.codexJsonl: codexAdapter,
            BackendProtocol.claudeStreamJson: claudeAdapter,
          },
        ),
        discovery: _PerHostDiscovery(
          byHost: {
            hostA.hostKey: [codex],
            hostB.hostKey: [claude],
          },
        ),
        secureCredentials: secure,
        reconnectDelays: const [Duration.zero, Duration.zero],
      );
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      conn.onReconnectResumeAgent = chat.reconnectActiveConversationForHost;

      // Connect both hosts and verify both stay live concurrently.
      expect(
        await conn.testAndDiscoverWithCredential(
          hostA,
          const AuthCredential.password('pw-a'),
        ),
        isTrue,
      );
      expect(
        await conn.testAndDiscoverWithCredential(
          hostB,
          const AuthCredential.password('pw-b'),
          preserveOtherHosts: true,
        ),
        isTrue,
      );
      expect(conn.connectedHostCount, 2);
      expect(conn.isHostConnected(hostA.hostKey), isTrue);
      expect(conn.isHostConnected(hostB.hostKey), isTrue);

      // Create one conversation on Host A and one on Host B.
      chat.openForAgent(hostA, codex);
      final convAId = chat.activeId;
      await chat.sendMessage('Hello Mac');
      expect(codexAdapter.opens.last.host.hostKey, hostA.hostKey);

      chat.openForAgent(hostB, claude);
      final convBId = chat.activeId;
      await chat.sendMessage('Hello GPU');
      expect(claudeAdapter.opens.last.host.hostKey, hostB.hostKey);

      // Both conversations retain their own host labels and filtering works.
      expect(chat.hostLabelFor(chat.conversations[convAId]), 'Codex Mac');
      expect(chat.hostLabelFor(chat.conversations[convBId]), 'GPU Linux');
      expect(chat.filteredConversations(hostKey: hostA.hostKey), hasLength(1));
      expect(chat.filteredConversations(hostKey: hostB.hostKey), hasLength(1));

      // Switching back to Host A conversation focuses Host A without dropping Host B.
      chat.selectConversation(convAId, autoConnectIfOffline: true);
      expect(conn.verifiedHost?.hostKey, hostA.hostKey);
      expect(conn.isHostConnected(hostB.hostKey), isTrue);
    });
  });

  group('Automatic Reconnection & Cold-Start Conversation Resume', () {
    test('Retries automatically with backoff and resumes active conversation with remoteSessionId', () async {
      final transport = _FlakyMultiHostTransport();
      addTearDown(transport.dispose);
      final codexAdapter = _RecordingAdapter(BackendProtocol.codexJsonl);
      final secure = SecureCredentialsStore(backend: _MemSecureBackend());

      final conn = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport},
        ),
        adapters: BackendAdapterRegistry(
          adapters: {BackendProtocol.codexJsonl: codexAdapter},
        ),
        discovery: _PerHostDiscovery(fallback: [codex]),
        secureCredentials: secure,
        reconnectDelays: const [
          Duration.zero,
          Duration.zero,
          Duration.zero,
          Duration.zero,
        ],
      );
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      conn.onReconnectResumeAgent = chat.reconnectActiveConversationForHost;

      await conn.testAndDiscoverWithCredential(
        hostA,
        const AuthCredential.password('pw-a'),
      );
      chat.openForAgent(hostA, codex);
      chat.activeConversation!.remoteSessionId = 'sess_resume_42';
      await chat.connectActiveAgent();
      expect(chat.isActiveConversationOnline, isTrue);

      // Script 2 transient failures followed by recovery on attempt 3.
      transport.scriptedOutcomes[hostA.hostKey] = [
        const LinkIssue('network'),
        const LinkIssue('network'),
        null,
      ];

      final ok = await conn.autoReconnectHost(hostA.hostKey, resumeAgent: true);
      expect(ok, isTrue);
      expect(conn.isAutoReconnecting, isFalse);
      expect(conn.reconnectExhausted, isFalse);
      expect(chat.isActiveConversationOnline, isTrue);
      // 1 initial + 3 reconnect attempts = 4 transport connect calls.
      expect(transport.connectCalls.length, 4);
      expect(codexAdapter.opens.last.resumeSessionId, 'sess_resume_42');
    });

    test('Surfaces explicit error state when all auto-reconnect retries are exhausted', () async {
      final transport = _FlakyMultiHostTransport();
      addTearDown(transport.dispose);
      final secure = SecureCredentialsStore(backend: _MemSecureBackend());
      await secure.save(hostA.hostKey, const AuthCredential.password('pw-a'));

      final conn = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport},
        ),
        discovery: _PerHostDiscovery(fallback: [codex]),
        secureCredentials: secure,
        reconnectDelays: const [Duration.zero, Duration.zero, Duration.zero],
      );
      addTearDown(conn.dispose);
      await conn.prefs.saveHosts([hostA]);
      await conn.loadHosts();

      transport.scriptedOutcomes[hostA.hostKey] = [
        const LinkIssue('network'),
        const LinkIssue('network'),
        const LinkIssue('network'),
      ];

      final ok = await conn.autoReconnectHost(hostA.hostKey);
      expect(ok, isFalse);
      expect(conn.isAutoReconnecting, isFalse);
      expect(conn.reconnectExhausted, isTrue);
      expect(conn.errorStage, 'network');
      expect(conn.hostLinkState(hostA.hostKey), HostLinkState.error);
      expect(transport.connectCalls.length, 3);
    });

    test(
      'Fails fast on non-retryable authentication errors instead of looping',
      () async {
        final transport = _FlakyMultiHostTransport();
        addTearDown(transport.dispose);
        final secure = SecureCredentialsStore(backend: _MemSecureBackend());
        await secure.save(hostA.hostKey, const AuthCredential.password('bad'));

        final conn = ConnectionController(
          transports: TransportRegistry(
            transports: {TransportKind.ssh: transport},
          ),
          discovery: _PerHostDiscovery(fallback: [codex]),
          secureCredentials: secure,
          reconnectDelays: const [Duration.zero, Duration.zero, Duration.zero],
        );
        addTearDown(conn.dispose);
        await conn.prefs.saveHosts([hostA]);
        await conn.loadHosts();

        transport.scriptedOutcomes[hostA.hostKey] = [
          const LinkIssue('authentication'),
        ];

        final ok = await conn.autoReconnectHost(hostA.hostKey);
        expect(ok, isFalse);
        expect(conn.reconnectExhausted, isTrue);
        expect(conn.errorStage, 'authentication');
        expect(transport.connectCalls.length, 1);
      },
    );

    test('Cold-start restores previous active conversation on its bound host (even with custom cwd)', () async {
      final tmpDir = await Directory.systemTemp.createTemp('acf_cold_resume');
      addTearDown(() async => tmpDir.delete(recursive: true));
      final archiveFile = File('${tmpDir.path}/history.json');

      final secureBackend = _MemSecureBackend();
      final secure = SecureCredentialsStore(backend: secureBackend);
      final transport1 = _FlakyMultiHostTransport();
      addTearDown(transport1.dispose);
      final adapter1 = _RecordingAdapter(BackendProtocol.codexJsonl);

      final conn1 = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport1},
        ),
        adapters: BackendAdapterRegistry(
          adapters: {BackendProtocol.codexJsonl: adapter1},
        ),
        discovery: _PerHostDiscovery(fallback: [codex]),
        secureCredentials: secure,
        reconnectDelays: const [Duration.zero, Duration.zero],
      );
      addTearDown(conn1.dispose);
      final chat1 = ChatController(
        connection: conn1,
        archiveStore: ArchiveStore(archiveFile),
      );
      addTearDown(chat1.dispose);

      await conn1.testAndDiscoverWithCredential(
        hostA,
        const AuthCredential.password('pw-a'),
      );
      const customCwdAgent = AgentProfile(
        'Codex',
        '/usr/local/bin/codex',
        '/home/demo/custom-repo',
        ['exec', '--json'],
        BackendProtocol.codexJsonl,
      );
      chat1.openForAgent(hostA, customCwdAgent);
      chat1.activeConversation!.remoteSessionId = 'remote_custom_99';
      chat1.persistNow();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Simulate full app close & cold restart.
      final transport2 = _FlakyMultiHostTransport();
      addTearDown(transport2.dispose);
      final adapter2 = _RecordingAdapter(BackendProtocol.codexJsonl);
      final conn2 = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport2},
        ),
        adapters: BackendAdapterRegistry(
          adapters: {BackendProtocol.codexJsonl: adapter2},
        ),
        discovery: _PerHostDiscovery(fallback: [customCwdAgent]),
        secureCredentials: SecureCredentialsStore(backend: secureBackend),
        reconnectDelays: const [Duration.zero, Duration.zero],
      );
      addTearDown(conn2.dispose);
      final chat2 = ChatController(
        connection: conn2,
        archiveStore: ArchiveStore(archiveFile),
      );
      addTearDown(chat2.dispose);
      conn2.onReconnectResumeAgent = chat2.reconnectActiveConversationForHost;

      await conn2.loadHosts();
      await chat2.loadArchive();
      expect(chat2.activeConversation?.cwd, '/home/demo/custom-repo');

      final launchKey = await conn2.resolveLaunchAutoReconnectHostKey(
        preferredHostKey: chat2.activeConversation?.hostKey,
      );
      expect(launchKey, hostA.hostKey);

      final restored = await conn2.autoReconnectHost(
        launchKey!,
        resumeAgent: true,
      );
      expect(restored, isTrue);
      expect(chat2.isActiveConversationOnline, isTrue);
      expect(adapter2.opens, hasLength(1));
      expect(adapter2.opens.first.agent.cwd, '/home/demo/custom-repo');
      expect(adapter2.opens.first.resumeSessionId, 'remote_custom_99');
    });

    test('App pause followed by resume automatically reconnects SSH and restores conversation', () async {
      final transport = _FlakyMultiHostTransport();
      addTearDown(transport.dispose);
      final adapter = _RecordingAdapter(BackendProtocol.codexJsonl);
      final secure = SecureCredentialsStore(backend: _MemSecureBackend());

      final conn = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport},
        ),
        adapters: BackendAdapterRegistry(
          adapters: {BackendProtocol.codexJsonl: adapter},
        ),
        discovery: _PerHostDiscovery(fallback: [codex]),
        secureCredentials: secure,
        reconnectDelays: const [Duration.zero, Duration.zero],
      );
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      conn.onReconnectResumeAgent = chat.reconnectActiveConversationForHost;

      await conn.testAndDiscoverWithCredential(
        hostA,
        const AuthCredential.password('pw-a'),
      );
      chat.openForAgent(hostA, codex);
      await chat.connectActiveAgent();
      expect(chat.isActiveConversationOnline, isTrue);

      chat.handleAppPaused();
      expect(conn.isAgentOnline, isFalse);

      await conn.handleAppResumed(preferredHostKey: hostA.hostKey);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(conn.isHostConnected(hostA.hostKey), isTrue);
      expect(chat.isActiveConversationOnline, isTrue);
    });
  });

  group('Multi-Host & Auto-Reconnect UI Flows', () {
    testWidgets(
      'HostConnectionPage supports adding/cloning a second host without dropping active host',
      (tester) async {
        final secure = SecureCredentialsStore(backend: _MemSecureBackend());
        await secure.save(hostA.hostKey, const AuthCredential.password('pw-a'));
        final conn = ConnectionController(secureCredentials: secure);
        addTearDown(conn.dispose);
        await conn.saveHostProfile(
          hostA,
          credential: const AuthCredential.password('pw-a'),
        );
        conn.verifiedHost = hostA;
        conn.phase = 'ssh';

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

        expect(find.byKey(const Key('addNewHostAction')), findsOneWidget);
        expect(find.text('已保存主机 (1)'), findsOneWidget);

        // Clone Codex Mac -> keep same host endpoint, rename to Claude Mac, save!
        await tester.tap(find.byKey(Key('cloneHost_${hostA.hostKey}')));
        await tester.pumpAndSettle();
        expect(find.text('复制并新建主机'), findsOneWidget);
        expect(find.text('Codex Mac (副本)'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('hostLabel')),
          'Claude Mac',
        );
        final saveOnly = find.byKey(const Key('saveHostOnly'));
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        await tester.ensureVisible(saveOnly);
        await tester.pumpAndSettle();
        await tester.tap(saveOnly);
        await tester.pumpAndSettle();

        expect(conn.savedHosts.length, 2);
        // Active host remained connected!
        expect(conn.verifiedHost?.hostKey, hostA.hostKey);
        await tester.drag(find.byType(ListView).first, const Offset(0, 500));
        await tester.pumpAndSettle();
        expect(find.text('已保存主机 (2)'), findsOneWidget);
        expect(find.text('Claude Mac'), findsWidgets);
      },
    );

    testWidgets(
      'ChatDrawer displays host badges on conversations and filters by host',
      (tester) async {
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        conn.savedHosts[hostA.hostKey] = hostA;
        conn.savedHosts[hostB.hostKey] = hostB;
        conn.verifiedHost = hostA;
        conn.phase = 'ssh';

        final chat = ChatController(connection: conn);
        addTearDown(chat.dispose);
        chat.openForAgent(hostA, codex);
        final convAId = chat.activeId;
        chat.conversations[convAId]!.title = 'Mac Build Task';

        chat.openForAgent(hostB, claude);
        final convBId = chat.activeId;
        chat.conversations[convBId]!.title = 'GPU Training Task';

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ChatDrawer(
                connection: conn,
                chat: chat,
                onClose: () {},
                onNewChat: () {},
                onSelectConversation: (_) {},
                onSelectHost: (_) {},
                onOpenSettings: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('drawerHostFilterBar')), findsOneWidget);
        expect(find.byKey(Key('convHostBadge_$convAId')), findsOneWidget);
        expect(find.byKey(Key('convHostBadge_$convBId')), findsOneWidget);
        expect(find.text('Mac Build Task'), findsOneWidget);
        expect(find.text('GPU Training Task'), findsOneWidget);

        // Filter to GPU Linux only.
        await tester.tap(find.byKey(Key('drawerHostFilter_${hostB.hostKey}')));
        await tester.pumpAndSettle();

        expect(find.text('GPU Training Task'), findsOneWidget);
        expect(find.text('Mac Build Task'), findsNothing);
      },
    );

    testWidgets(
      'ChatPage shows calm auto-reconnecting status and only shows error banner after retries fail',
      (tester) async {
        final conn = ConnectionController(
          reconnectDelays: const [Duration.zero, Duration.zero, Duration.zero],
        );
        addTearDown(conn.dispose);
        conn.savedHosts[hostA.hostKey] = hostA;
        conn.isAutoReconnecting = true;
        conn.reconnectAttempt = 2;
        conn.reconnectHostKey = hostA.hostKey;

        final chat = ChatController(connection: conn);
        addTearDown(chat.dispose);
        chat.openForAgent(hostA, codex);
        final input = TextEditingController();
        addTearDown(input.dispose);

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ListenableBuilder(
              listenable: Listenable.merge([conn, chat]),
              builder: (_, _) => ChatPage(
                connection: conn,
                chat: chat,
                inputController: input,
                onOpenDrawer: () {},
                onOpenSettings: () {},
                onNewChat: () {},
                onConnectOrSetup: () {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('autoReconnectingBanner')), findsOneWidget);
        expect(find.textContaining('正在自动重连 Codex Mac'), findsOneWidget);
        expect(find.byKey(const Key('connect')), findsNothing);

        // Transition to exhausted failure state.
        conn.isAutoReconnecting = false;
        conn.reconnectExhausted = true;
        conn.errorStage = 'network';
        conn.notifyListeners();
        await tester.pump();

        expect(find.byKey(const Key('autoReconnectingBanner')), findsNothing);
        expect(
          find.byKey(const Key('autoReconnectFailedBanner')),
          findsOneWidget,
        );
        expect(find.textContaining('自动重连失败'), findsOneWidget);
        expect(find.byKey(const Key('retryReconnectButton')), findsOneWidget);
      },
    );
  });
}
