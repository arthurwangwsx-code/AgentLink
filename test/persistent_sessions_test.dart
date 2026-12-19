import 'package:agent_chat_flutter/ui/chat/widgets/floating_chat_header.dart';
import 'package:agent_chat_flutter/ui/settings/pages/agent_detail_config_page.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/backends/codex_runtime.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/custom_agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/persistent_session.dart';
import 'package:agent_chat_flutter/state/remote_history_projection.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';

class RpcFixture implements TransportChannel {
  final out = StreamController<Uint8List>();
  final err = StreamController<Uint8List>();
  final complete = Completer<void>();
  final methods = <String>[];
  final requests = <Map<String, dynamic>>[];
  bool closed = false;
  bool failResume = false;
  bool unmaterialized = false;
  int terminalExit = 0;
  bool active = true;
  int historyCalls = 0;
  List<Map<String, dynamic>> turns = [];
  @override
  Stream<Uint8List> get stdout => out.stream;
  @override
  Stream<Uint8List> get stderr => err.stream;
  @override
  Future<void> get done => complete.future;
  @override
  int? get exitCode => closed ? terminalExit : null;
  void emit(Map<String, dynamic> m) =>
      out.add(Uint8List.fromList(utf8.encode('${jsonEncode(m)}\n')));
  @override
  void write(Uint8List bytes) {
    final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    requests.add(m);
    final method = m['method'] as String?;
    if (method == null) return;
    methods.add(method);
    if (!m.containsKey('id')) return;
    if (failResume && method == 'thread/resume') {
      emit({
        'id': m['id'],
        'error': {'code': -32600, 'message': 'occupied'},
      });
      return;
    }
    if (unmaterialized && method == 'thread/turns/list') {
      emit({
        'id': m['id'],
        'error': {
          'code': -32600,
          'message': 'thread s1 is not materialized yet; thread/turns/list is unavailable before first user message',
        },
      });
      return;
    }
    if (method == 'thread/turns/list') historyCalls++;
    emit({
      'id': m['id'],
      'result': switch (method) {
        'turn/start' => {'turnId': 'accepted-1'},
        'thread/start' || 'thread/resume' => {
          'thread': {'id': 's1'},
        },
        'account/read' => {
          'account': {'type': 'chatgpt', 'planType': 'plus'},
        },
        'account/rateLimits/read' => {
          'rateLimits': {
            'primary': {'usedPercent': 25},
          },
        },
        'thread/turns/list' => {'data': turns, 'nextCursor': null},
        'thread/read' => {
          'thread': {
            'id': 's1',
            'status': {'type': active ? 'active' : 'idle'},
          },
        },
        _ => <String, dynamic>{},
      },
    });
  }

  @override
  Future<void> closeStdin() => close();
  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    unawaited(out.close());
    unawaited(err.close());
    complete.complete();
  }
}

Map<String, dynamic> turn({
  String status = 'inProgress',
  String text = 'same same',
}) => {
  'id': 't1',
  'status': status,
  'items': [
    {
      'type': 'userMessage',
      'id': 'u1',
      'content': [
        {'type': 'text', 'text': 'hello'},
      ],
    },
    {
      'type': 'commandExecution',
      'id': 'c1',
      'command': 'echo test',
      'status': status == 'inProgress' ? 'inProgress' : 'completed',
      'exitCode': status == 'inProgress' ? null : 0,
      'aggregatedOutput': 'tick\ntick\n',
    },
    {'type': 'agentMessage', 'id': 'm1', 'text': text},
  ],
};

class RecoveryConnection extends ConnectionController {
  final AgentSession recovered;
  RecoveryConnection(this.recovered);
  @override
  Future<bool> connectAgent({
    String? resumeSessionId,
    BackendDefaults? conversationOverrides,
    bool closePreviousSession = true,
  }) async {
    activeSession = recovered;
    phase = 'online';
    return true;
  }
}

class PreparationTransport implements ChatTransport {
  final RpcFixture channel;
  String? command;
  PreparationTransport(this.channel);
  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    this.command = command;
    scheduleMicrotask(channel.close);
    return channel;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('chat menu refreshes the original thread without submitting', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final channel = RpcFixture()
      ..active = false
      ..turns = [turn(status: 'completed', text: 'initial')];
    final session = CodexAppServerSession(
      channel,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await session.start();
    const host = HostProfile('h', 22, 'u', 'pin');
    const agent = AgentProfile(
      'Codex',
      'codex',
      '/tmp',
      [],
      BackendProtocol.codexJsonl,
    );
    final connection = RecoveryConnection(session)
      ..verifiedHost = host
      ..selectedAgent = agent
      ..phase = 'ssh';
    final chat = ChatController(connection: connection);
    chat.newConversation(host, agent);
    chat.activeConversation!.remoteSessionId = 's1';
    expect(await chat.connectActiveAgent(), isTrue);
    final input = TextEditingController(text: 'keep draft');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: FloatingChatHeader(
            connection: connection,
            chat: chat,
            onOpenDrawer: () {},
            onTapStatusPill: () {},
            onReconnect: () {},
            input: input,
            onNewChat: () {},
            onOpenSettings: () {},
          ),
        ),
      ),
    );
    channel.turns = [turn(status: 'completed', text: 'refreshed')];
    await tester.tap(find.byKey(const Key('chatMore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pullRemoteHistory')));
    await tester.pumpAndSettle();
    expect(chat.entries.last.body, 'refreshed');
    expect(chat.entries, hasLength(2));
    expect(input.text, 'keep draft');
    expect(channel.methods, isNot(contains('turn/start')));
    await tester.pumpWidget(const SizedBox());
    input.dispose();
    chat.dispose();
    connection.dispose();
  });
  test('auto detection checks only the selected Codex2 service', () async {
    const provider = NativeCodexRuntimeProvider();
    const host = HostProfile('host',22,'user','pin');
    const cred = AuthCredential.password('test');
    const agent = AgentProfile('Codex 2','/fixture/codex2','/project',[],BackendProtocol.codexJsonl);
    final channel = RpcFixture()..emit({'status':'running','appServerVersion':'0.179.0'});
    final transport = PreparationTransport(channel);
    expect(await provider.isRunning(transport,host,cred,agent), isTrue);
    expect(transport.command, "cd '/project' && exec '/fixture/codex2' 'app-server' 'daemon' 'version'");
    final other = PreparationTransport(RpcFixture());
    for(final profile in [agent.copyWith(executable:'agy'), agent.copyWith(args:['--profile','custom'])]) {
      expect(await provider.isRunning(other,host,cred,profile), isFalse);
    }
    expect(other.command,isNull);
    await other.channel.close();
  });

  test('automatic mode and an explicit foreground preference stay distinct', () {
    for (final value in [null,false,true]) {
      final cfg = AgentBackendConfig(persistentSessions:value);
      expect(AgentBackendConfig.fromJson(cfg.toJson()).persistencePreference, value);
    }
  });

  test('Codex account quota uses read-only RPCs and parses windows', () async {
    final fixture = RpcFixture();
    final session = CodexAppServerSession(fixture, '/fixture');
    addTearDown(session.close);
    final quota = await session.refreshQuota();
    expect(quota?.plan, 'plus');
    expect(quota?.windows.single.usedFraction, .25);
    expect(fixture.methods, ['account/read', 'account/rateLimits/read']);
    expect(fixture.requests.first['params'], {'refreshToken': false});
  });

  test('foreground capability defaults do not claim persistence', () {
    expect(const PersistentSessionCapabilities().survivesDisconnect, isFalse);
    expect(const AgentBackendConfig().persistentSessions, isFalse);
  });
  test('configuration and conversation migrations preserve opt-in', () {
    final cfg = AgentBackendConfig.fromJson(
      const AgentBackendConfig(persistentSessions: true).toJson(),
    );
    expect(cfg.copyWith(extraArgs: '').persistentSessions, isTrue);
    final c = ConversationRecord(
      id: '1',
      title: 'x',
      route: 'x',
      persistentSessions: true,
      remoteSessionId: 's1',
    );
    expect(
      ConversationRecord.fromJson('1', c.toJson()).persistentSessions,
      isTrue,
    );
    expect(
      ConversationRecord.fromJson('1', {
        'title': 'old',
        'route': 'x',
      }).persistentSessions,
      isFalse,
    );
  });
  test('profile roundtrip and copy preserve persistence', () {
    final p = AgentProfile(
      'Codex',
      'codex',
      '/tmp',
      const [],
      BackendProtocol.codexJsonl,
      const {},
      '',
      true,
    );
    expect(
      AgentProfile.fromJson(p.toJson())
          .copyWith(cwd: '/other')
          .persistentSessions,
      isTrue,
    );
  });
  test('native proxy command quotes workspace and isolates CODEX_HOME', () {
    final host = HostProfile('h', 22, 'u', 'pin');
    final p = AgentProfile(
      'Codex',
      'codex',
      "/tmp/a'b",
      const [],
      BackendProtocol.codexJsonl,
      const {'CODEX_HOME': '/private/account'},
    );
    final command = const NativeCodexRuntimeProvider().proxyCommand(host, p);
    expect(command, contains("'app-server' 'proxy'"));
    expect(command, contains("CODEX_HOME='/private/account'"));
    expect(command, isNot(contains('daemon start')));
    expect(command, isNot(contains('bootstrap')));
    expect(
      () => const NativeCodexRuntimeProvider().proxyCommand(
        host,
        p.copyWith(args: ['--profile', 'work']),
      ),
      throwsA(anything),
    );
    expect(
      () => const NativeCodexRuntimeProvider().proxyCommand(
        host,
        p.copyWith(envVars: {'OPENAI_API_KEY': 'synthetic'}),
      ),
      throwsA(anything),
    );
  });
  test(
    'snapshot projection preserves legitimate repeated text and command output',
    () {
      final snapshot = RemoteSessionSnapshot(
        sessionId: 's1',
        state: RemoteExecutionState.running,
        turns: [turn()],
      );
      final a = projectRemoteHistory(snapshot);
      final b = projectRemoteHistory(snapshot);
      expect(a.map((m) => m.body), ['hello', 'same same']);
      expect(b.last.body, a.last.body);
      expect(a.last.toolCalls.single.output, 'tick\ntick\n');
      expect(a.last.toolCalls.single.status, ToolCallStatus.running);
    },
  );
  test('failed remote turn remains failed', () {
    final a = projectRemoteHistory(
      RemoteSessionSnapshot(
        sessionId: 's1',
        state: RemoteExecutionState.idle,
        turns: [turn(status: 'failed')],
      ),
    );
    expect(a.last.failed, isTrue);
  });
  test('resume never creates a replacement on backend failure', () async {
    final ch = RpcFixture()..failResume = true;
    final s = CodexAppServerSession(
      ch,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await expectLater(s.start(), throwsA(anything));
    expect(ch.methods, isNot(contains('thread/start')));
    expect(s.remoteSessionId, 's1');
    await s.close();
  });
  test('running resume reads history without starting a model turn', () async {
    final ch = RpcFixture()..turns = [turn()];
    final s = CodexAppServerSession(
      ch,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await s.start();
    expect(s.remoteSnapshot!.state, RemoteExecutionState.running);
    expect(
      ch.methods,
      containsAllInOrder([
        'initialize',
        'initialized',
        'thread/resume',
        'thread/turns/list',
        'thread/read',
      ]),
    );
    expect(ch.methods, isNot(contains('turn/start')));
    await expectLater(
      s.sendTurn(const AgentTurnInput(text: 'do not duplicate')),
      throwsA(anything),
    );
    await s.detach();
    expect(ch.methods, isNot(contains('turn/interrupt')));
  });
  test(
    'history and delta overlap converges on final authoritative item once',
    () async {
      final ch = RpcFixture()..turns = [turn()];
      final s = CodexAppServerSession(
        ch,
        '/tmp',
        resumeThreadId: 's1',
        detachedRuntime: true,
      );
      await s.start();
      final seen = <RemoteSessionSnapshot>[];
      final sub = s.events.listen((e) {
        if (e is RemoteSnapshotEvent) seen.add(e.snapshot);
      });
      ch.emit({
        'method': 'item/agentMessage/delta',
        'params': {'threadId': 's1', 'itemId': 'm1', 'delta': 'same'},
      });
      ch.active = false;
      ch.turns = [turn(status: 'completed', text: 'same same final')];
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(seen, isNotEmpty);
      expect(projectRemoteHistory(seen.last).last.body, 'same same final');
      expect(seen.last.state, RemoteExecutionState.idle);
      await sub.cancel();
      await s.close();
    },
  );
  test('other thread events cannot mutate recovered state', () async {
    final ch = RpcFixture()..turns = [turn()];
    final s = CodexAppServerSession(
      ch,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await s.start();
    final reads = ch.historyCalls;
    ch.emit({
      'method': 'turn/completed',
      'params': {'threadId': 'other'},
    });
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(ch.historyCalls, reads);
    await s.close();
  });
  test('cancel names the resumed turn, detach does not cancel', () async {
    final ch = RpcFixture()..turns = [turn()];
    final s = CodexAppServerSession(
      ch,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await s.start();
    expect(await s.cancel(), isTrue);
    expect(ch.requests.last['params'], {'threadId': 's1', 'turnId': 't1'});
    await s.detach();
    expect(ch.methods.where((m) => m == 'turn/interrupt').length, 1);
  });
  test('scope changes reject attachment before opening a remote channel', () {
    const provider = NativeCodexRuntimeProvider();
    const host = HostProfile('h', 22, 'user', 'pin');
    const p = AgentProfile(
      'Codex',
      'codex',
      '/tmp',
      [],
      BackendProtocol.codexJsonl,
      {'CODEX_HOME': '/account-a'},
    );
    final bound = p.copyWith(persistentScope: provider.scopeIdentity(host, p));
    expect(
      () => provider.proxyCommand(
        host,
        bound.copyWith(envVars: {'CODEX_HOME': '/account-b'}),
      ),
      throwsA(anything),
    );
    expect(
      provider.scopeIdentity(host, p),
      isNot(
        provider.scopeIdentity(
          const HostProfile('other', 22, 'user', 'pin'),
          p,
        ),
      ),
    );
  });
  test('pending delivery persists as unknown after process death', () {
    final m = ChatMessage(true, 'synthetic', delivery: 'pending');
    expect(ChatMessage.fromJson(m.toJson()).delivery, 'unknown');
  });
  test('snapshot merge retains local metadata and unknown messages', () {
    final local = ChatMessage(
      false,
      'old',
      remoteTurnId: 't1',
      modelId: 'chosen-model',
    );
    final unknown = ChatMessage(true, 'unconfirmed', delivery: 'unknown');
    final merged = mergeRemoteHistory(
      [local, unknown],
      RemoteSessionSnapshot(
        sessionId: 's1',
        state: RemoteExecutionState.idle,
        turns: [turn(status: 'completed')],
      ),
    );
    expect(merged[1].modelId, 'chosen-model');
    expect(merged.last, same(unknown));
    expect(merged.where((m) => m.delivery == 'unknown'), hasLength(1));
  });
  test('replayed approval waits for an observer and expired decisions cannot be sent', () async {
    final ch = RpcFixture()..active = false;
    final s = CodexAppServerSession(
      ch,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await s.start();
    ch.emit({
      'id': 77,
      'method': 'item/commandExecution/requestApproval',
      'params': {'threadId': 's1', 'turnId': 't1', 'command': 'synthetic'},
    });
    await Future<void>.delayed(Duration.zero);
    expect(ch.requests.where((m) => m['id'] == 77), isEmpty);
    final events = <AgentStreamEvent>[];
    final sub = s.events.listen(events.add);
    s.attachObserver();
    await Future<void>.delayed(Duration.zero);
    expect(events.whereType<PermissionRequestEvent>(), hasLength(1));
    ch.emit({
      'method': 'serverRequest/resolved',
      'params': {'threadId': 's1', 'requestId': 77},
    });
    await Future<void>.delayed(Duration.zero);
    await s.respondPermission('codex-perm-77', PermissionDecision.allowOnce);
    expect(ch.requests.where((m) => m['id'] == 77), isEmpty);
    await sub.cancel();
    await s.close();
  });
  test('single user question maps to the native answers envelope', () async {
    final ch = RpcFixture()..active = false;
    final s = CodexAppServerSession(
      ch,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await s.start();
    final events = <AgentStreamEvent>[];
    final sub = s.events.listen(events.add);
    ch.emit({
      'id': 88,
      'method': 'item/tool/requestUserInput',
      'params': {
        'threadId': 's1',
        'questions': [
          {
            'id': 'choice',
            'question': 'Pick one',
            'options': [
              {'label': 'A'},
            ],
          },
        ],
      },
    });
    await Future<void>.delayed(Duration.zero);
    final q = events.whereType<QuestionPromptEvent>().single.question;
    await s.answerQuestion(q.requestId, ['A']);
    expect(ch.requests.last['result'], {
      'answers': {
        'choice': {
          'answers': ['A'],
        },
      },
    });
    await sub.cancel();
    await s.close();
  });
  test('turn acceptance binds user and reply before persistence', () async {
    SharedPreferences.setMockInitialValues({});
    final channel = RpcFixture()..active = false;
    final session = CodexAppServerSession(
      channel,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await session.start();
    const host = HostProfile('h', 22, 'u', 'pin');
    const agent = AgentProfile(
      'Codex',
      'codex',
      '/tmp',
      [],
      BackendProtocol.codexJsonl,
    );
    final connection = RecoveryConnection(session)
      ..verifiedHost = host
      ..selectedAgent = agent
      ..phase = 'ssh';
    final chat = ChatController(connection: connection);
    chat.newConversation(host, agent);
    final conv = chat.activeConversation!..remoteSessionId = 's1';
    expect(await chat.connectActiveAgent(), isTrue);
    final sending = chat.sendMessage('one');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    channel.emit({
      'method': 'turn/completed',
      'params': {'threadId': 's1', 'turn': {'id':'accepted-1','status':'completed'}},
    });
    await sending.timeout(const Duration(seconds: 2));
    expect(conv.entries.first.delivery, 'accepted');
    expect(conv.entries.map((m) => m.remoteTurnId), ['accepted-1', 'accepted-1']);
    chat.dispose();
    connection.dispose();
  });
  test('controller restores running history, preserves legacy archive, then becomes stale on drop', () async {
    SharedPreferences.setMockInitialValues({});
    final channel = RpcFixture()..turns = [turn()];
    final session = CodexAppServerSession(
      channel,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await session.start();
    const host = HostProfile('h', 22, 'u', 'pin');
    const agent = AgentProfile(
      'Codex',
      'codex',
      '/tmp',
      [],
      BackendProtocol.codexJsonl,
    );
    final connection = RecoveryConnection(session)
      ..verifiedHost = host
      ..selectedAgent = agent
      ..phase = 'ssh';
    final chat = ChatController(connection: connection);
    chat.newConversation(host, agent);
    final conv = chat.activeConversation!..remoteSessionId = 's1';
    conv.entries.add(ChatMessage(true, 'legacy cache'));
    expect(await chat.connectActiveAgent(), isTrue);
    expect(chat.running, isTrue);
    expect(conv.entries.last.body, 'same same');
    expect(conv.recoveryBackup.single.body, 'legacy cache');
    final reads=channel.historyCalls;
    expect(await Future.wait([chat.pullRemoteHistory(conv.id), chat.pullRemoteHistory(conv.id)]),[true,true]);
    expect(channel.historyCalls,reads+1);
    expect(conv.entries.last.body, 'same same');
    expect(channel.methods, isNot(contains('turn/start')));
    await session.close();
    await Future<void>.delayed(Duration.zero);
    expect(chat.running, isFalse);
    expect(chat.activeTurnInterrupted, isTrue);
    expect(conv.entries.last.body, 'same same');
    chat.dispose();
    connection.dispose();
  });
  test(
    'invalid saved session identity is rejected instead of creating a thread',
    () {
      final channel = RpcFixture();
      expect(
        () => CodexAppServerSession(
          channel,
          '/tmp',
          resumeThreadId: '../invalid',
        ),
        throwsA(anything),
      );
      expect(channel.methods, isEmpty);
      unawaited(channel.close());
    },
  );
  test('strict mode constrains the actual native turn sandbox', () async {
    final channel = RpcFixture()..active = false;
    final session = CodexAppServerSession(
      channel,
      '/tmp',
      detachedRuntime: true,
      strictDenyPermissions: true,
    );
    await session.start();
    final sending = session.sendTurn(const AgentTurnInput(text: 'read only'));
    await Future<void>.delayed(Duration.zero);
    final params =
        channel.requests.firstWhere(
              (r) => r['method'] == 'turn/start',
            )['params']
            as Map;
    expect(params['sandboxPolicy'], {'type': 'readOnly'});
    expect(params['approvalPolicy'], 'never');
    channel.emit({
      'method': 'turn/completed',
      'params': {
        'threadId': 's1',
        'turn': {'status': 'completed'},
      },
    });
    await sending;
    await session.close();
  });
  test(
    'human checkpoint is never covered by automatic session approval',
    () async {
      final channel = RpcFixture()..active = false;
      final session = CodexAppServerSession(
        channel,
        '/tmp',
        resumeThreadId: 's1',
        detachedRuntime: true,
      );
      await session.start();
      final events = <AgentStreamEvent>[];
      final sub = session.events.listen(events.add);
      channel.emit({
        'id': 55,
        'method': 'item/commandExecution/requestApproval',
        'params': {'threadId': 's1', 'command': 'first'},
      });
      await Future<void>.delayed(Duration.zero);
      await session.respondPermission(
        'codex-perm-55',
        PermissionDecision.allowForChat,
      );
      channel.emit({
        'id': 56,
        'method': 'item/commandExecution/requestApproval',
        'params': {
          'threadId': 's1',
          'kind': 'humanCommand',
          'command': 'checkpoint',
        },
      });
      await Future<void>.delayed(Duration.zero);
      expect(
        events
            .whereType<PermissionRequestEvent>()
            .last
            .request
            .requiresHumanDecision,
        isTrue,
      );
      expect(channel.requests.where((m) => m['id'] == 56), isEmpty);
      await sub.cancel();
      await session.close();
    },
  );
  test(
    'explicit service preparation starts only the existing native daemon',
    () async {
      final channel = RpcFixture();
      final transport = PreparationTransport(channel);
      await const NativeCodexRuntimeProvider().prepare(
        transport,
        const HostProfile('h', 22, 'u', 'pin'),
        const AuthCredential.password('synthetic'),
        const AgentProfile(
          'Codex',
          'codex',
          '/tmp',
          [],
          BackendProtocol.codexJsonl,
        ),
      );
      expect(transport.command, contains("'app-server' 'daemon' 'start'"));
      expect(transport.command, isNot(contains('bootstrap')));
      expect(transport.command, isNot(contains('update')));
      expect(channel.closed, isTrue);
    },
  );
  test(
    'native preparation failure is reported and its channel is released',
    () async {
      final channel = RpcFixture()..terminalExit = 1;
      await expectLater(
        const NativeCodexRuntimeProvider().prepare(
          PreparationTransport(channel),
          const HostProfile('h', 22, 'u', 'pin'),
          const AuthCredential.password('synthetic'),
          const AgentProfile(
            'Codex',
            'codex',
            '/tmp',
            [],
            BackendProtocol.codexJsonl,
          ),
        ),
        throwsA(anything),
      );
      expect(channel.closed, isTrue);
    },
  );
  testWidgets(
    'persistent mode is explicitly opted into and saved in Agent settings',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const host = HostProfile('h', 22, 'u', 'pin');
      const agent = AgentProfile(
        'Codex',
        'codex',
        '/tmp',
        [],
        BackendProtocol.codexJsonl,
      );
      final connection = ConnectionController()..verifiedHost = host;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AgentDetailConfigPage(
            connection: connection,
            agent: agent,
            onOpenAgent: (_) {},
          ),
        ),
      );
      final toggle = find.byKey(const Key('persistentSessionsToggle'));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final save = find.text('Save');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        connection
            .backendConfigFor(
              host.hostKey,
              ConnectionController.backendIdFor(agent),
            )
            .persistentSessions,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
      connection.dispose();
    },
  );
  test('new unmaterialized native thread starts empty, but existing history failure is not hidden', () async {
    final freshChannel = RpcFixture()..unmaterialized = true;
    final fresh = CodexAppServerSession(
      freshChannel,
      '/tmp',
      detachedRuntime: true,
    );
    await fresh.start();
    expect(fresh.remoteSnapshot!.turns, isEmpty);
    expect(fresh.remoteSnapshot!.state, RemoteExecutionState.idle);
    await fresh.close();
    final oldChannel = RpcFixture()..unmaterialized = true;
    final old = CodexAppServerSession(
      oldChannel,
      '/tmp',
      resumeThreadId: 's1',
      detachedRuntime: true,
    );
    await expectLater(old.start(), throwsA(isA<CodexRpcFailure>()));
    expect(oldChannel.methods, isNot(contains('thread/start')));
    await old.close();
  });
}
