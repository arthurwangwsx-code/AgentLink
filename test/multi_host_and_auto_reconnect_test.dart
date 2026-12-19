import 'package:agent_chat_flutter/ui/chat/composer/composer_bar.dart';
import 'package:agent_chat_flutter/state/permission_policy_controller.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/backends/discovery_registry.dart';
import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/workspace_controller.dart';
import 'package:agent_chat_flutter/remote/remote_fs_service.dart';
import 'package:agent_chat_flutter/domain/host_workspace_models.dart';
import 'package:agent_chat_flutter/ui/workspace/workspace_browser_page.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/interface_prefs_controller.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/transport_registry.dart';
import 'package:agent_chat_flutter/ui/chat/chat_page.dart';
import 'package:agent_chat_flutter/ui/drawer/chat_drawer.dart';
import 'package:agent_chat_flutter/ui/settings/pages/host_connection_page.dart';
import 'package:agent_chat_flutter/ui/settings/pages/hosts_page.dart';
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
      if (outcome is Future<void>) {
        await outcome;
      } else if (outcome is Object) {
        throw outcome;
      }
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

class _RecordingFs extends RemoteFsService {
  @override
  Stream<List<RemoteFileEntry>> pages(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String path, {
    bool showHidden = false,
    String query = '',
  }) async* {
    yield await listDirectory(
      transport,
      host,
      credential,
      path,
      showHidden: showHidden,
    );
  }

  final calls = <(String, String?)>[];
  @override
  Future<List<RemoteFileEntry>> listDirectory(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String path, {
    bool showHidden = false,
  }) async {
    calls.add((host.hostKey, credential.password));
    if (path == '/files') {
      return const [
        RemoteFileEntry(
          name: "Sam's notes.md",
          path: "/files/Sam's notes.md",
          isDirectory: false,
        ),
      ];
    }
    if (path == '/demo') {
      return List.generate(
        40,
        (i) => RemoteFileEntry(
          name: 'folder-$i',
          path: '/demo/folder-$i',
          isDirectory: true,
        ),
      );
    }
    return const [];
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
  final decisions = <(String, PermissionDecision)>[];
  Completer<void>? holdTurn;

  _RecordedSession({required this.hostKey, this.resumedId});

  @override
  String? get remoteSessionId => resumedId ?? 'remote-$hostKey';

  @override
  bool get isClosed => closed;

  @override
  AgentCapabilities get capabilities => AgentCapabilities.empty;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  void emit(AgentStreamEvent event) => _events.add(event);

  @override
  Future<void> respondPermission(
    String id,
    PermissionDecision decision,
  ) async => decisions.add((id, decision));

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    sentPrompts.add(input.promptTextWithFileRefs);
    final pending = holdTurn;
    if (pending != null) await pending.future;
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
    '100.64.0.28',
    22,
    'demo',
    'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    TransportKind.ssh,
    'Codex Mac',
    SshAuthMethod.password,
    true,
    '/Users/demo/work',
  );
  const hostB = HostProfile(
    '100.64.0.99',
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
    '/Users/demo/work',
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

  group('Explicit host contexts', () {
    late _FlakyMultiHostTransport transport;
    late ConnectionController conn;
    setUp(() {
      transport = _FlakyMultiHostTransport();
      conn = ConnectionController(
        transports: TransportRegistry(
          transports: {TransportKind.ssh: transport},
        ),
        discovery: _PerHostDiscovery(
          byHost: {
            hostA.hostKey: [codex],
            hostB.hostKey: [claude],
          },
        ),
        secureCredentials: SecureCredentialsStore(backend: _MemSecureBackend()),
      );
    });
    tearDown(() {
      conn.dispose();
      transport.dispose();
    });

    test(
      'legacy history with no host remains unassigned instead of using focus',
      () async {
        await conn.testAndDiscover(hostA, 'a');
        final chat = ChatController(connection: conn);
        addTearDown(chat.dispose);
        chat.openForAgent(hostA, codex);
        final data = chat.activeConversation!.toJson()
          ..remove('hostKey')
          ..remove('hostLabel');
        final legacy = ConversationRecord.fromJson('legacy', data);
        chat.conversations['legacy'] = legacy;
        chat.selectConversation('legacy');
        expect(await chat.connectConversation('legacy'), isFalse);
        await chat.sendMessage(
          'must stay local',
          targetConversationId: 'legacy',
        );
        expect(legacy.entries, isEmpty);
        expect(chat.hostLabelFor(legacy), 'Unassigned host');
      },
    );

    test('late discovery cannot steal focus from another host', () async {
      await conn.testAndDiscover(hostA, 'a');
      final hold = Completer<void>();
      transport.scriptedOutcomes[hostB.hostKey] = [hold.future];
      final pending = conn.testAndDiscover(hostB, 'b');
      conn.focusHost(hostA);
      hold.complete();
      expect(await pending, isTrue);
      expect(conn.verifiedHost?.hostKey, hostA.hostKey);
      expect(conn.candidates.single.title, codex.title);
      expect(conn.candidatesForHost(hostB.hostKey).single.title, claude.title);
      expect((await conn.credentialForHost(hostB)).password, 'b');
      expect(conn.busy, isFalse);
    });

    test('disconnecting a pending host allows an explicit retry', () async {
      final hold = Completer<void>();
      transport.scriptedOutcomes[hostB.hostKey] = [hold.future];
      final pending = conn.testAndDiscover(hostB, 'first');
      await conn.disconnectHost(hostB);
      expect(conn.busy, isFalse);
      expect(await conn.testAndDiscover(hostB, 'second'), isTrue);
      hold.complete();
      expect(await pending, isFalse);
      expect((await conn.credentialForHost(hostB)).password, 'second');
    });

    test('a stale saved secret cannot override an opt-out', () async {
      final host = hostA.copyWith(rememberCredentials: false);
      await conn.saveHostProfile(host);
      await conn.secureCredentials.save(
        host.hostKey,
        const AuthCredential.password('stale-fixture'),
      );
      await expectLater(conn.credentialForHost(host), throwsStateError);
    });

    test('forgotten in-flight host is never resurrected', () async {
      await conn.saveHostProfile(hostB);
      final hold = Completer<void>();
      transport.scriptedOutcomes[hostB.hostKey] = [hold.future];
      final pending = conn.testAndDiscover(hostB, 'b');
      await conn.forgetHost(hostB);
      hold.complete();
      expect(await pending, isFalse);
      expect(conn.resolveHost(hostB.hostKey), isNull);
      expect(conn.savedHosts.containsKey(hostB.hostKey), isFalse);
      expect(conn.busy, isFalse);
      await expectLater(conn.credentialForHost(hostB), throwsStateError);
    });

    test(
      'the most recent explicit connection keeps foreground ownership',
      () async {
        final hold = Completer<void>();
        transport.scriptedOutcomes[hostA.hostKey] = [hold.future];
        final a = conn.testAndDiscover(hostA, 'a');
        expect(await conn.testAndDiscover(hostB, 'b'), isTrue);
        hold.complete();
        expect(await a, isTrue);
        expect(conn.verifiedHost?.hostKey, hostB.hostKey);
        expect(conn.candidates.single.title, claude.title);
        expect(conn.connectedHostCount, 2);
      },
    );

    test(
      'switching focus does not carry another host reconnect error',
      () async {
        await conn.testAndDiscover(hostA, 'a');
        await conn.testAndDiscover(hostB, 'b');
        conn.focusHost(hostA);
        transport.scriptedOutcomes[hostA.hostKey] = [
          const LinkIssue('authentication'),
        ];
        expect(
          await conn.autoReconnectHost(hostA.hostKey, resumeAgent: false),
          isFalse,
        );
        expect(conn.reconnectExhausted, isTrue);
        conn.focusHost(hostB);
        expect(conn.reconnectExhausted, isFalse);
        expect(conn.isAutoReconnecting, isFalse);
        expect(conn.errorStage, isNull);
        conn.focusHost(hostA);
        expect(conn.reconnectExhausted, isTrue);
        expect(conn.errorStage, 'authentication');
      },
    );

    test(
      'simultaneous reconnects preserve both hosts and credentials',
      () async {
        await conn.testAndDiscover(hostA, 'a');
        await conn.testAndDiscover(hostB, 'b');
        final hold = Completer<void>();
        transport.scriptedOutcomes[hostA.hostKey] = [hold.future];
        final a = conn.autoReconnectHost(hostA.hostKey, resumeAgent: false);
        final b = conn.autoReconnectHost(hostB.hostKey, resumeAgent: false);
        expect(await b, isTrue);
        hold.complete();
        expect(await a, isTrue);
        expect(conn.verifiedHost?.hostKey, hostB.hostKey);
        expect(conn.connectedHostCount, 2);
        expect((await conn.credentialForHost(hostA)).password, 'a');
        expect((await conn.credentialForHost(hostB)).password, 'b');
      },
    );

    test(
      'existing host and workspace format reloads repeatedly without remapping',
      () async {
        final remembered = hostA.copyWith(rememberCredentials: true);
        await conn.saveHostProfile(
          remembered,
          credential: const AuthCredential.password('a'),
        );
        await conn.saveHostProfile(hostB);
        final workspaces = WorkspaceController(connection: conn);
        addTearDown(workspaces.dispose);
        await workspaces.addOrSelectWorkspace(
          hostKey: hostA.hostKey,
          remotePath: '/same',
        );
        await workspaces.addOrSelectWorkspace(
          hostKey: hostB.hostKey,
          remotePath: '/same',
        );
        await conn.loadHosts();
        await conn.loadHosts();
        final restored = WorkspaceController(connection: conn);
        addTearDown(restored.dispose);
        await restored.load();
        await restored.load();
        expect(conn.savedHosts.length, 2);
        expect(
          restored.workspacesForHost(hostA.hostKey).single.remotePath,
          '/same',
        );
        expect(
          restored.workspacesForHost(hostB.hostKey).single.remotePath,
          '/same',
        );
        expect(
          restored.workspacesForHost(hostA.hostKey).single.id,
          isNot(restored.workspacesForHost(hostB.hostKey).single.id),
        );
      },
    );

    for (final language in ['zh', 'en']) {
      testWidgets(
        'host overview supports small screens and large text in $language',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await conn.saveHostProfile(
            hostA.withLabel('Long host name for development workstation'),
          );
          final chat = ChatController(connection: conn);
          addTearDown(chat.dispose);
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(language),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.7)),
                child: child!,
              ),
              home: HostsPage(
                connection: conn,
                chat: chat,
                onOpenAgent: (_) {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey('hostDetail_${hostA.hostKey}')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'long press copies the absolute folder path without opening it',
      (tester) async {
        await conn.testAndDiscover(hostA, 'a');
        conn.focusHost(hostA);
        final workspaces = WorkspaceController(
          connection: conn,
          fs: _RecordingFs(),
        );
        addTearDown(workspaces.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: WorkspaceBrowserPage(
              workspaces: workspaces,
              rootPath: '/demo',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final first = find.text('folder-0');
        String? copied;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'];
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.longPress(first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy path'));
        await tester.pumpAndSettle();
        expect(copied, '/demo/folder-0');
        expect(first, findsOneWidget);
      },
    );

    testWidgets(
      'long press copies the exact file path including spaces and apostrophes without opening it',
      (tester) async {
        await conn.testAndDiscover(hostA, 'a');
        conn.focusHost(hostA);
        final workspaces = WorkspaceController(
          connection: conn,
          fs: _RecordingFs(),
        );
        addTearDown(workspaces.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: WorkspaceBrowserPage(
              workspaces: workspaces,
              rootPath: '/files',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final first = find.text("Sam's notes.md");
        String? copied;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'];
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.longPress(first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy path'));
        await tester.pumpAndSettle();
        expect(copied, "/files/Sam's notes.md");
        expect(first, findsOneWidget);
      },
    );

    testWidgets(
      'composer picks remote paths and isolates the attachment draft',
      (tester) async {
        await conn.testAndDiscover(hostA, 'a');
        conn.focusHost(hostA);
        final ws = WorkspaceController(connection: conn, fs: _RecordingFs());
        final chat = ChatController(connection: conn);
        final input = TextEditingController();
        addTearDown(ws.dispose);
        addTearDown(chat.dispose);
        addTearDown(input.dispose);
        chat.openForAgent(hostA, codex.copyWith(cwd: '/files'));
        final origin = chat.activeId;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ListenableBuilder(
                  listenable: chat,
                  builder: (c, _) => ComposerBar(
                    workspaces: ws,
                    chat: chat,
                    connection: conn,
                    controller: input,
                    onSend: () {},
                    onStop: () {},
                    onInterruptAndSend: () {},
                    onOpenModelSheet: () {},
                    onNewChat: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('attachPlus')));
        await tester.pumpAndSettle();
        expect(find.text('Folders'), findsOneWidget);
        await tester.tap(find.text('Remote files'));
        await tester.pumpAndSettle();
        await tester.tap(find.text("Sam's notes.md"));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add (1)'));
        await tester.pumpAndSettle();
        expect(find.text("Sam's notes.md"), findsOneWidget);
        expect(chat.pendingAttachments.single.remote!.body, isNull);
        expect(
          chat.pendingAttachments.single.remote!.path,
          "/files/Sam's notes.md",
        );
        expect(input.text, isEmpty);
        chat.newConversation(hostA, codex);
        expect(chat.pendingAttachments, isEmpty);
        chat.selectConversation(origin);
        expect(chat.pendingAttachments.single.remote!.pool, hostA.poolKey);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
    for (final mode in [PickMode.files, PickMode.directories]) {
      testWidgets(
        'remote picker returns typed ${mode.name} without changing directory',
        (tester) async {
          await conn.testAndDiscover(hostA, 'a');
          conn.focusHost(hostA);
          final ws = WorkspaceController(connection: conn, fs: _RecordingFs());
          addTearDown(ws.dispose);
          List<RemoteFileEntry>? selected;
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (c) => TextButton(
                  onPressed: () async {
                    selected = await Navigator.push<List<RemoteFileEntry>>(
                      c,
                      MaterialPageRoute(
                        builder: (_) => WorkspaceBrowserPage(
                          workspaces: ws,
                          rootPath: '/files',
                          mode: mode,
                        ),
                      ),
                    );
                  },
                  child: const Text('pick'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('pick'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(
              mode == PickMode.files
                  ? "Sam's notes.md"
                  : 'Select current folder',
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add (1)'));
          await tester.pumpAndSettle();
          expect(
            selected!.single.path,
            mode == PickMode.files ? "/files/Sam's notes.md" : '/files',
          );
          expect(selected!.single.isDirectory, mode == PickMode.directories);
        },
      );
    }
    testWidgets('file manager preserves folder stack and favorites', (
      tester,
    ) async {
      await conn.testAndDiscover(hostA, 'a');
      conn.focusHost(hostA);
      final workspaces = WorkspaceController(
        connection: conn,
        fs: _RecordingFs(),
      );
      addTearDown(workspaces.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WorkspaceBrowserPage(workspaces: workspaces, rootPath: '/demo'),
        ),
      );
      await tester.pumpAndSettle();
      final first = find.text('folder-0');
      await tester.longPress(first);
      await tester.pumpAndSettle();
      expect(find.text('Copy path'), findsOneWidget);
      await tester.tap(find.text('More copy options'));
      await tester.pumpAndSettle();
      expect(find.text('Copy name'), findsOneWidget);
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('No items'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      await tester.tap(find.text('Browse'));
      await tester.pumpAndSettle();
      await tester.drag(first, const Offset(0, -240));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets(
      'file browser refresh stays on its original host after focus changes',
      (tester) async {
        await conn.testAndDiscover(hostA, 'a');
        await conn.testAndDiscover(hostB, 'b');
        conn.focusHost(hostA);
        final fs = _RecordingFs();
        final workspaces = WorkspaceController(connection: conn, fs: fs);
        addTearDown(workspaces.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: WorkspaceBrowserPage(
              workspaces: workspaces,
              rootPath: '/same',
            ),
          ),
        );
        await tester.pumpAndSettle();
        conn.focusHost(hostB);
        await tester.tap(find.byIcon(Icons.refresh_rounded));
        await tester.pumpAndSettle();
        expect(fs.calls.length, 2);
        expect(
          fs.calls.every((c) => c.$1 == hostA.hostKey && c.$2 == 'a'),
          isTrue,
        );
        await conn.forgetHost(hostA);
        await tester.tap(find.byIcon(Icons.refresh_rounded));
        await tester.pumpAndSettle();
        expect(fs.calls.length, 2);
      },
    );

    testWidgets('host navigation separates detail and add form', (
      tester,
    ) async {
      await conn.saveHostProfile(hostA);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HostsPage(connection: conn, chat: chat, onOpenAgent: (_) {}),
        ),
      );
      expect(find.byKey(const Key('host')), findsNothing);
      await tester.tap(find.byKey(ValueKey('hostDetail_${hostA.hostKey}')));
      await tester.pumpAndSettle();
      expect(find.text('工作区'), findsOneWidget);
      expect(find.byKey(const Key('host')), findsNothing);
      Navigator.of(tester.element(find.text('工作区'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('新增主机'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('host')), findsOneWidget);
      expect(find.text('已保存主机 (1)'), findsNothing);
    });
  });

  group('Multi-Host Management & Cross-Host Conversations', () {
    test('background agent stream state stays in its conversation after switching hosts', () async {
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
      expect(await conn.testAndDiscover(hostA, 'fixture-a'), isTrue);
      chat.openForAgent(hostA, codex);
      final owner = chat.activeId;
      expect(await chat.connectConversation(owner), isTrue);
      final session = adapter.sessions.single;
      final hold = Completer<void>();
      session.holdTurn = hold;
      final completed = <String>[];
      final requested = <String>[];
      chat.onTurnCompleted = (conversation, _) =>
          completed.add(conversation.id);
      chat.onPermissionRequested = (conversation, _) =>
          requested.add(conversation.id);
      final inProgress = chat.sendMessage('Inspect test fixture');
      expect(chat.isConversationRunning(owner), isTrue);
      const tool = ToolCallState(
        id: 'step',
        verb: 'Inspect',
        summary: 'fixture',
      );
      session.emit(const ToolCallUpdateEvent(tool));
      session.emit(
        ToolCallUpdateEvent(
          tool.copyWith(status: ToolCallStatus.completed, exitCode: 0),
        ),
      );
      session.emit(const ThinkingDeltaEvent('synthetic thought'));
      session.emit(const SessionBoundEvent('fixture-remote-id'));
      session.emit(
        const UsageUpdateEvent(
          TokenUsageSnapshot(
            inputTokens: 10,
            outputTokens: 6,
            contextWindow: 100,
          ),
        ),
      );
      session.emit(
        const TurnDiffSummaryEvent([
          FileDiffSummary(
            path: 'fixture.txt',
            addedLines: 1,
            removedLines: 0,
            unifiedDiff: '+fixture',
          ),
        ]),
      );
      session.emit(
        const PermissionRequestEvent(
          PendingPermission(
            requestId: 'approval',
            title: 'Review',
            commandOrPath: 'synthetic-command',
          ),
        ),
      );
      session.emit(
        const QuestionPromptEvent(
          PendingQuestion(requestId: 'question', prompt: 'Choose'),
        ),
      );
      session.emit(
        const PlanReviewEvent(
          PendingPlanReview(
            requestId: 'plan',
            title: 'Review',
            planMarkdown: '# Steps',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(chat.pendingPermission?.requestId, 'approval');
      expect(chat.pendingQuestion?.requestId, 'question');
      expect(chat.pendingPlanReview?.requestId, 'plan');
      expect(requested, [owner]);
      chat.newConversation(hostB, claude);
      final foreground = chat.activeId;
      expect(foreground, isNot(owner));
      expect(chat.pendingPermission, isNull);
      expect(chat.pendingQuestion, isNull);
      expect(chat.pendingPlanReview, isNull);
      hold.complete();
      await inProgress;
      final background = chat.conversations[owner]!;
      expect(background.latestUsage?.totalTokens, 16);
      expect(
        background.entries.last.toolCalls.single.status,
        ToolCallStatus.completed,
      );
      expect(background.entries.last.diffs.single.path, 'fixture.txt');
      expect(background.entries.last.thinking, 'synthetic thought');
      expect(completed, [owner]);
      expect(chat.hasUnreadReply(owner), isTrue);
      expect(chat.conversations[foreground]?.entries, isEmpty);
    });

    test(
      'automatic denial and allow-once decisions target only the event session',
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
          secureCredentials: SecureCredentialsStore(
            backend: _MemSecureBackend(),
          ),
        );
        addTearDown(conn.dispose);
        final chat = ChatController(connection: conn);
        addTearDown(chat.dispose);
        expect(await conn.testAndDiscover(hostA, 'fixture-a'), isTrue);
        chat.openForAgent(hostA, codex);
        expect(await chat.connectActiveAgent(), isTrue);
        final session = adapter.sessions.single;
        chat.setPermissionPreset(ChatPermissionPreset.readOnly);
        session.emit(
          const PermissionRequestEvent(
            PendingPermission(
              requestId: 'deny',
              title: 'Confirm',
              commandOrPath: 'synthetic-command',
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(session.decisions, [('deny', PermissionDecision.deny)]);
        expect(chat.pendingPermission, isNull);
        chat.setPermissionPreset(ChatPermissionPreset.fullAccess);
        session.emit(
          const PermissionRequestEvent(
            PendingPermission(
              requestId: 'allow',
              title: 'Confirm',
              commandOrPath: 'pwd',
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(session.decisions.last, ('allow', PermissionDecision.allowOnce));
        chat.setPermissionPreset(ChatPermissionPreset.workspaceEdit);
        await conn.permissionPolicy.setPolicy(
          GlobalPermissionPolicy.autoApprove,
        );
        final restored = PermissionPolicyController();
        await restored.load();
        expect(restored.isAutoApprove, isTrue);
        restored.dispose();
        session.emit(
          const PermissionRequestEvent(
            PendingPermission(
              requestId: 'global',
              title: 'Confirm',
              commandOrPath: 'pwd',
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(session.decisions.last, (
          'global',
          PermissionDecision.allowOnce,
        ));
        session.emit(
          const PermissionRequestEvent(
            PendingPermission(
              requestId: 'unknown',
              title: 'review',
              commandOrPath: 'synthetic-command',
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(chat.pendingPermission?.requestId, 'unknown');
        await chat.respondPermission(PermissionDecision.deny);
        await conn.permissionPolicy.setPolicy(GlobalPermissionPolicy.ask);
        expect(chat.pendingPermission, isNull);
      },
    );

    test(
      'credentials stay with the verified host during a failed switch',
      () async {
        final transport = _FlakyMultiHostTransport();
        addTearDown(transport.dispose);
        final conn = ConnectionController(
          transports: TransportRegistry(
            transports: {TransportKind.ssh: transport},
          ),
          discovery: _PerHostDiscovery(fallback: const [codex]),
          secureCredentials: SecureCredentialsStore(
            backend: _MemSecureBackend(),
          ),
        );
        addTearDown(conn.dispose);
        final established = await conn.testAndDiscoverWithCredential(
          hostA,
          const AuthCredential.password('fixture-a'),
        );
        expect(established, isTrue);
        final hold = Completer<void>();
        transport.scriptedOutcomes[hostB.hostKey] = [hold.future];
        final pending = conn.testAndDiscoverWithCredential(
          hostB,
          const AuthCredential.password('fixture-b'),
        );
        expect(conn.verifiedHost?.hostKey, hostA.hostKey);
        expect(conn.currentPassword, 'fixture-a');
        expect(conn.cachedCredentialFor(hostB.hostKey), isNull);
        hold.completeError(const LinkIssue('authentication'));
        expect(await pending, isFalse);
        expect(conn.verifiedHost?.hostKey, hostA.hostKey);
        expect(conn.currentPassword, 'fixture-a');
        expect(conn.cachedCredentialFor(hostB.hostKey), isNull);
      },
    );

    test(
      'duplicate reconnect shares one attempt; unknown host does not cancel it',
      () async {
        final transport = _FlakyMultiHostTransport();
        addTearDown(transport.dispose);
        final conn = ConnectionController(
          transports: TransportRegistry(
            transports: {TransportKind.ssh: transport},
          ),
          discovery: _PerHostDiscovery(fallback: const [codex]),
          secureCredentials: SecureCredentialsStore(
            backend: _MemSecureBackend(),
          ),
          reconnectDelays: const [Duration.zero, Duration.zero],
        );
        addTearDown(conn.dispose);
        expect(await conn.testAndDiscover(hostA, 'fixture-a'), isTrue);
        var resumes = 0;
        conn.onReconnectResumeAgent = (hostKey) async {
          expect(hostKey, hostA.hostKey);
          resumes++;
          return true;
        };
        final hold = Completer<void>();
        transport.scriptedOutcomes[hostA.hostKey] = [hold.future];
        final first = conn.autoReconnectHost(hostA.hostKey);
        final second = conn.autoReconnectHost(hostA.hostKey);
        expect(await conn.autoReconnectHost('missing.example.test'), isFalse);
        expect(transport.connectCalls, hasLength(2));
        hold.complete();
        expect(await Future.wait([first, second]), everyElement(isTrue));
        expect(resumes, 1);
        expect(conn.hostLinkState(hostA.hostKey), HostLinkState.connected);
        expect(conn.isAutoReconnecting, isFalse);
      },
    );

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

    test(
      'Workspace execution, organization and remote references are independent',
      () async {
        final transport = _FlakyMultiHostTransport();
        addTearDown(transport.dispose);
        final codexAdapter = _RecordingAdapter(BackendProtocol.codexJsonl);
        final claudeAdapter = _RecordingAdapter(
          BackendProtocol.claudeStreamJson,
        );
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

        expect(
          await conn.testAndDiscoverWithCredential(
            hostA,
            const AuthCredential.password('pw-a'),
          ),
          isTrue,
        );

        chat.openForAgent(hostA, codex);
        final ws = WorkspaceRecord(
          id: 'test',
          hostKey: hostA.hostKey,
          remotePath: '/tmp/My App',
          lastUsedAtMs: 0,
        );
        expect(chat.startWorkspace(ws, 'draft'), 'draft');
        final id = chat.activeId;
        expect(chat.activeConversation!.cwd, ws.remotePath);
        expect(chat.activeConversation!.workspaceId, ws.id);
        chat.addAttachment(
          ComposerAttachment(
            id: 'ref',
            kind: AttachmentKind.file,
            name: 'My App',
            mimeType: 'inode/directory',
            sizeBytes: 0,
            remote: RemoteContext(
              hostA.poolKey,
              ws.remotePath,
              directory: true,
            ),
          ),
        );
        await chat.sendMessage('inspect');
        expect(codexAdapter.opens.last.agent.cwd, ws.remotePath);
        expect(
          codexAdapter.sessions.last.sentPrompts.single,
          contains('"type":"directory"'),
        );
        expect(
          codexAdapter.sessions.last.sentPrompts.single,
          contains(ws.remotePath),
        );
        chat.classify(id, null);
        expect(chat.activeConversation!.workspaceId, isNull);
        expect(chat.activeConversation!.cwd, ws.remotePath);
        expect(chat.startWorkspace(null, ''), '');
        expect(chat.activeId, isNot(id));
        expect(chat.activeConversation!.cwd, codex.cwd);
        expect(chat.conversations[id]!.cwd, ws.remotePath);
        expect(
          chat.conversations[id]!.entries.first.attachments.single.remotePath,
          ws.remotePath,
        );
        expect(chat.conversations[id]!.entries.first.body, 'inspect');
      },
    );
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
        '/Users/demo/custom-repo',
        ['exec', '--json'],
        BackendProtocol.codexJsonl,
      );
      chat1.openForAgent(hostA, customCwdAgent);
      chat1.activeConversation!.remoteSessionId = 'remote_custom_99';
      chat1.persistNow();
      await chat1.archiveFlushed;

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
      expect(chat2.activeConversation?.cwd, '/Users/demo/custom-repo');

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
      expect(adapter2.opens.first.agent.cwd, '/Users/demo/custom-repo');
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

      final live = conn.activeSession;
      final session = adapter.sessions.single;
      final hold = Completer<void>();
      session.holdTurn = hold;
      final sending = chat.sendMessage('resume once');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      chat.pendingPermission = const PendingPermission(
        requestId: 'keep',
        title: 'Review',
        commandOrPath: 'synthetic',
      );
      chat.handleAppPaused(currentDraft: 'draft');
      chat.handleAppPaused();
      expect(chat.activeConversation!.draft, 'draft');
      expect(chat.pendingPermission?.requestId, 'keep');
      expect(chat.running, isTrue);
      expect(conn.isAgentOnline, isTrue);
      expect(conn.activeSession, same(live));

      await conn.handleAppResumed(preferredHostKey: hostA.hostKey);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(conn.isHostConnected(hostA.hostKey), isTrue);
      expect(chat.isActiveConversationOnline, isTrue);
      expect(conn.activeSession, same(live));
      expect(chat.pendingPermission?.requestId, 'keep');
      expect(session.sentPrompts, ['resume once']);
      hold.complete();
      await sending;
      expect(chat.running, isFalse);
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
        await tester.drag(find.byType(ListView).first, const Offset(0, 800));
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
        await tester.tap(find.byKey(const Key("drawerHostFilterBar")));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('drawerHostFilter_${hostB.hostKey}')));
        await tester.pumpAndSettle();

        expect(find.text('GPU Training Task'), findsOneWidget);
        expect(find.text('Mac Build Task'), findsNothing);
      },
    );

    testWidgets(
      'ChatPage keeps reconnect in navigation and prevents concurrent retries',
      (tester) async {
        var taps = 0;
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
                onConnectOrSetup: () => taps++,
              ),
            ),
          ),
        );
        await tester.pump();

        final retry = find.byKey(const Key('retryReconnectButton'));
        expect(tester.widget<InkWell>(retry).onTap, isNull);
        expect(find.textContaining('自动重连中'), findsOneWidget);
        // Transition to exhausted failure state.
        conn.isAutoReconnecting = false;
        conn.reconnectExhausted = true;
        conn.errorStage = 'network';
        conn.notifyListeners();
        await tester.pump();

        expect(find.byKey(const Key('autoReconnectingBanner')), findsNothing);
        expect(
          find.byKey(const Key('autoReconnectFailedBanner')),
          findsNothing,
        );
        expect(find.textContaining('重连失败'), findsOneWidget);
        expect(tester.widget<InkWell>(retry).onTap, isNotNull);
        await tester.tap(retry);
        expect(taps, 1);
      },
    );
  });
}
