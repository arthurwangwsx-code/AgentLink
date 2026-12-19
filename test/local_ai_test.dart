import 'package:agent_chat_flutter/remote/remote_environment.dart';
import 'package:agent_chat_flutter/runtime/context_builder.dart';

import 'dart:convert';
import 'dart:io';

import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/runtime/local_catalog.dart';
import 'package:agent_chat_flutter/runtime/local_agent_session.dart';
import 'package:agent_chat_flutter/runtime/model_provider.dart';
import 'package:agent_chat_flutter/runtime/tool_registry.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/transport/http_ws/gateway_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

ModelChannelProfile channel(
  GatewayProtocol p, [
  String url = 'https://example.org/v1',
]) => ModelChannelProfile(
  id: 'id',
  name: 'test',
  protocol: p,
  baseUrl: url,
  modelIds: ['model'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('declining AI disclosure preserves history and draft before send or retries', () async {
    final profile = channel(GatewayProtocol.openAiChat);
    SharedPreferences.setMockInitialValues({
      LocalCatalog.channelsKey: [jsonEncode(profile.toJson())],
    });
    final conn = ConnectionController();
    addTearDown(conn.dispose);
    var requests = 0;
    final chat = ChatController(
      connection: conn,
      requestSharing: (target, remote) async {
        expect(target, 'https://example.org · model');
        expect(remote, isFalse);
        requests++;
        return false;
      },
    );
    addTearDown(chat.dispose);
    chat.openLocal(
      profile,
      'model',
      LocalCatalog.defaults.first,
      draft: 'not sent',
    );
    final conv = chat.activeConversation!;
    conv.entries.addAll([
      ChatMessage(true, 'first'),
      ChatMessage(false, 'answer'),
    ]);
    await chat.sendMessage('not sent', onAccepted: () => fail('accepted'));
    await chat.editAndResend(0, 'changed');
    await chat.regenerateReply(1);
    expect(requests, 3);
    expect(conv.entries.map((e) => e.body), ['first', 'answer']);
    expect(conv.draft, 'not sent');
    expect(chat.running, isFalse);
  });
  test('Only keyless private LAN can use HTTP', () {
    for (final url in [
      'http://example.org',
      'http://192.168.1.1.example.org',
      'https://user:token@example.org',
      'https://example.org?key=A',
    ]) {
      expect(
        () => channel(GatewayProtocol.openAiChat, url).endpoint('models', ''),
        throwsFormatException,
      );
    }
    final lan = channel(
      GatewayProtocol.openAiChat,
      'http://192.168.1.10:11434/v1',
    );
    expect(lan.endpoint('models', '').port, 11434);
    expect(() => lan.endpoint('models', 'token'), throwsFormatException);
  });
  for (final protocol in [
    GatewayProtocol.openAiChat,
    GatewayProtocol.anthropicMessages,
    GatewayProtocol.responses,
  ]) {
    test('$protocol streaming tool reconstruction and result pairing', () async {
      final ch = channel(protocol);
      final result = <Json>[];
      final client = MockClient((req) async {
        expect(req.followRedirects, isFalse);
        expect(
          req.headers['x-api-key'] ?? req.headers['Authorization'],
          contains('fixture'),
        );
        final events = <Json>[
          if (protocol == GatewayProtocol.openAiChat) ...[
            for (final fragment in ['{"path":', '"a"}'])
              {
                'choices': [
                  {
                    'delta': {
                      'tool_calls': [
                        {
                          'index': 0,
                          if (fragment.startsWith('{')) 'id': 'c1',
                          'function': {
                            if (fragment.startsWith('{')) 'name': 'read_text',
                            'arguments': fragment,
                          },
                        },
                      ],
                    },
                  },
                ],
              },
          ] else if (protocol == GatewayProtocol.anthropicMessages) ...[
            {
              'content_block': {
                'type': 'tool_use',
                'id': 'c1',
                'name': 'read_text',
                'input': {},
              },
            },
            {
              'delta': {
                'type': 'input_json_delta',
                'partial_json': '{"path":"a"}',
              },
            },
            {'type': 'message_stop'},
          ] else
            {
              'type': 'response.completed',
              'response': {
                'output': [
                  {
                    'type': 'function_call',
                    'call_id': 'c1',
                    'name': 'read_text',
                    'arguments': '{"path":"a"}',
                  },
                ],
              },
            },
        ];
        return http.Response(
          '${events.map((e) => "data: ${jsonEncode(e)}\n\n").join()}data: [DONE]\n\n',
          200,
        );
      });
      final provider = ModelProvider(ch, 'fixture', client);
      final calls = await provider.complete(
        result,
        '',
        'model',
        [],
        (_) {},
        (_) {},
      );
      expect(calls.single.args, {'path': 'a'});
      provider.results(result, {calls.single: 'read result'});
      expect(jsonEncode(result.last), contains('c1'));
      expect(jsonEncode(result.last), contains('read result'));
    });
  }
  test('Truncated stream must not appear complete', () async {
    final client = MockClient(
      (_) async => http.Response(
        'data: {"choices":[{"delta":{"content":"hi"}}]}\n',
        200,
      ),
    );
    await expectLater(
      ModelProvider(
        channel(GatewayProtocol.openAiChat),
        '',
        client,
      ).complete([], '', 'model', [], (_) {}, (_) {}),
      throwsA(isA<ModelFailure>()),
    );
  });
  test('v4 migration and v5 local session require fresh SSH scope', () async {
    final dir = await Directory.systemTemp.createTemp('agentlink-');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/history.json');
    final legacy = jsonEncode({
      'version': 4,
      'chats': {
        'old': {'title': 'legacy', 'route': 'route'},
      },
    });
    await f.writeAsString(legacy);
    final conn = ConnectionController();
    addTearDown(conn.dispose);
    final chat = ChatController(
      connection: conn,
      archiveStore: ArchiveStore(f),
    );
    addTearDown(chat.dispose);
    await chat.loadArchive();
    chat.openLocal(
      channel(GatewayProtocol.openAiChat),
      'model',
      LocalCatalog.defaults.first,
      draft: 'hi',
      source: 'old',
    );
    chat.configureLocal(
      mode: 'standard',
      scope: ToolScope(
        const HostProfile('example', 22, 'fixture', 'pin'),
        '/tmp',
        true,
      ),
    );
    await chat.archiveFlushed;
    expect(await File('${f.path}.before-v5').readAsString(), legacy);
    final next = ChatController(
      connection: conn,
      archiveStore: ArchiveStore(f),
    );
    addTearDown(next.dispose);
    await next.loadArchive();
    expect(next.local, isTrue);
    expect(next.toolScope, isNull);
    expect(next.activeConversation!.sourceId, 'old');
    expect(next.activeConversation!.draft, 'hi');
    expect(next.conversations['old']!.isLocal, isFalse);
  });
  test(
    'No scope escalation or traversal, denied and stale approvals fail closed',
    () async {
      for (final path in [
        '../key',
        '/private',
        'a/../b',
        '.ssh/id_rsa',
        'a/.env',
        'a/secret.txt',
        'a/key.pem',
      ]) {
        expect(() => ToolRegistry.relative(path), throwsFormatException);
      }
      const host = HostProfile('host', 22, 'u', 'pin');
      final conn = ConnectionController()..verifiedHost = host;
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      chat.openLocal(
        channel(GatewayProtocol.openAiChat),
        'model',
        LocalCatalog.defaults.first,
      );
      final registry = ToolRegistry(
        conn,
        chat.commandPolicy,
        ToolScope(host, '/tmp', false),
        () => true,
      );
      await expectLater(
        registry.execute('run_command', {
          'command': 'pwd',
        }, (a, b) async => true),
        throwsFormatException,
      );
      final session = LocalAgentSession(
        chat.activeConversation!,
        chat.catalog,
        registry,
      );
      addTearDown(session.close);
      final future = session.ask('fixture', 'details');
      await session.respondPermission('wrong', PermissionDecision.allowOnce);
      expect(session.pending!.isCompleted, isFalse);
      await session.respondPermission(
        session.ticket!,
        PermissionDecision.allowForChat,
      );
      expect(await future, isFalse);
      final wait = session.ask('fixture', 'details');
      await session.cancel();
      expect(await wait, isFalse);
      conn.verifiedHost = host.pinned('other');
      expect(registry.check, throwsA(isA<ModelFailure>()));
    },
  );
  test(
    'compact context preserves latest pairs without mutating transcript',
    () {
      final entries = [
        for (var i = 0; i < 6; i++) ...[
          ChatMessage(true, 'question $i'),
          ChatMessage(false, 'answer $i'),
        ],
      ];
      final result = buildHistory(entries, 1000, compact: true);
      expect(result.last['content'], 'answer 5');
      expect(jsonEncode(result), contains('question 1'));
      expect(jsonEncode(result), isNot(contains('answer 1')));
      expect(entries.length, 12);
    },
  );
  test(
    'disabled channels and preferred assistant survive catalog reload',
    () async {
      final conn = ConnectionController();
      addTearDown(conn.dispose);
      final catalog = LocalCatalog(conn.secureCredentials);
      await catalog.prefer('id', 'model', 'ops');
      await catalog.toggle('id');
      final next = LocalCatalog(conn.secureCredentials);
      expect(await next.preferred(), ['id', 'model', 'ops']);
      expect(await next.disabled(), contains('id'));
      await next.toggle('id');
      expect(await catalog.disabled(), isEmpty);
    },
  );

  test('Legacy templates stay resolvable, pins and model overrides are independent', () async {
    final conn = ConnectionController();
    addTearDown(conn.dispose);
    final catalog = LocalCatalog(conn.secureCredentials);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(LocalCatalog.assistantsKey, [
      jsonEncode(['old', 'Legacy', 'prompt']),
    ]);
    await prefs.setStringList(LocalCatalog.channelsKey, [
      jsonEncode({
        ...channel(GatewayProtocol.responses).toJson(),
        'models': ['m1', 'm2'],
      }),
    ]);
    expect((await catalog.visible()).map((a) => a.id), ['general', 'old']);
    expect(
      (await catalog.assistants()).map((a) => a.id),
      containsAll(['code', 'ops']),
    );
    await catalog.prefer('id', 'm1', 'new');
    await catalog.updateAssistant(
      const Assistant(
        'new',
        'Dev',
        'code',
        binding: ('id', 'm2'),
        pinned: true,
        mode: 'plan',
      ),
    );
    final list = await catalog.visible();
    expect(list.first.mode, 'plan');
    expect((await catalog.resolve(list.first))?.$2, 'm2');
    expect((await catalog.resolve(list.last))?.$2, 'm1');
    await catalog.toggle('id');
    expect(await catalog.resolve(list.first), isNull);
    await catalog.updateAssistant(list.first, remove: true);
    expect(await catalog.preferred(), ['id', 'm1', 'general']);
  });
  test('Remote profiles enforce protocol and TLS boundaries', () {
    expect(
      RemoteEnvironment.compatible(
        'codex',
        channel(GatewayProtocol.openAiChat),
      ),
      isFalse,
    );
    expect(
      RemoteEnvironment.compatible('codex', channel(GatewayProtocol.responses)),
      isTrue,
    );
    expect(
      RemoteEnvironment.compatible(
        'claude',
        channel(GatewayProtocol.anthropicMessages),
      ),
      isTrue,
    );
    expect(
      RemoteEnvironment.compatible(
        'claude',
        channel(GatewayProtocol.anthropicMessages, 'http://localhost/v1'),
      ),
      isFalse,
    );
  });
}
