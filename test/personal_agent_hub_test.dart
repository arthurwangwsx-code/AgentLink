import 'package:agent_chat_flutter/runtime/permission_broker.dart';
import 'package:agent_chat_flutter/runtime/recall.dart';
import 'package:agent_chat_flutter/runtime/skill_library.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/state/command_policy_engine.dart';
import 'package:agent_chat_flutter/runtime/model_provider.dart';
import 'package:agent_chat_flutter/transport/http_ws/gateway_transport.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:agent_chat_flutter/runtime/local_agent_session.dart';
import 'package:agent_chat_flutter/runtime/local_catalog.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';

import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agent_chat_flutter/runtime/hub_network.dart';
import 'package:agent_chat_flutter/runtime/hub_store.dart';
import 'package:agent_chat_flutter/runtime/tool_registry.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';

class Vault implements SecureKeyValueBackend {
  final data = <String, String>{};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late SecureCredentialsStore keys;
  late HubStore store;
  late ToolRegistry tools;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp();
    keys = SecureCredentialsStore(backend: Vault());
    store = HubStore(keys, directory: root);
    await store.ready();
    expect(store.unavailable, isFalse);
    final connection = ConnectionController();
    final chat = ChatController(connection: connection);
    tools = ToolRegistry(
      connection,
      chat.commandPolicy,
      null,
      () => true,
      hub: store,
    );
    addTearDown(() async {
      await tools.stop();
      chat.dispose();
      connection.dispose();
      store.dispose();
      await root.delete(recursive: true);
    });
  });

  test(
    'auto skills respect assistant, workspace, enabled state and revision',
    () async {
      final item = <String, dynamic>{
        'kind': 'skill',
        'agent': 'general',
        'name': 'deep-read',
        'id': 'demo-skill',
        'description': 'read sources',
        'version': 1,
        'enabled': true,
        'auto': true,
        'project': 'a',
        'body': 'fixture',
      };
      await store.save(item);
      final library = SkillLibrary(store, 'general', 'a');
      expect(library.resolve('deep-read').single['body'], 'fixture');
      expect(SkillLibrary(store, 'other', 'a').resolve('deep-read'), isEmpty);
      expect(SkillLibrary(store, 'general', 'b').resolve('deep-read'), isEmpty);
      final token = SkillLibrary.token(item);
      await store.save({...item, 'version': 2});
      expect(() => library.resolve(token), throwsA(isA<ModelFailure>()));
      await store.save({...item, 'enabled': false});
      expect(library.resolve('deep-read'), isEmpty);
    },
  );
  test('hard denials and explicit review survive elevation', () {
    final broker = PermissionBroker(tools.policy);
    for (final level in AccessLevel.values) {
      expect(
        broker.scan('pwd', level: level, strict: true).action,
        CommandRuleAction.deny,
      );
      expect(
        broker.scan('rm -rf /', level: level, strict: false).action,
        CommandRuleAction.deny,
      );
    }
    for (final level in [AccessLevel.smart, AccessLevel.full]) {
      expect(
        broker.scan('pwd', level: level, strict: false).action,
        CommandRuleAction.allow,
      );
      expect(
        broker.scan('pwd; echo example', level: level, strict: false).action,
        CommandRuleAction.ask,
      );
      expect(
        broker.scan('pwd', level: level, strict: false, human: true).action,
        CommandRuleAction.ask,
      );
    }
    expect(
      broker
          .scan(
            'write file',
            level: AccessLevel.full,
            strict: false,
            fileWrite: true,
          )
          .action,
      CommandRuleAction.allow,
    );
  });
  test(
    'scoped workspace rejects forged ids, refused copy and key rotation',
    () async {
      final conn = tools.connection;
      final a = HostProfile('one.example', 22, 'test', 'pin1');
      final b = HostProfile('two.example', 22, 'test', 'pin2');
      for (final host in [a, b]) {
        conn.savedHosts[host.hostKey] = host;
      }
      final secondary = ToolScope(b, '/work', true);
      final primary = ToolScope(a, '/home/test', true, additional: [secondary]);
      final registry = ToolRegistry(
        conn,
        tools.policy,
        primary,
        () => true,
        hub: store,
      );
      addTearDown(registry.stop);
      expect(registry.scoped(secondary.id).scope, secondary);
      expect(() => registry.scoped('invalid'), throwsA(isA<ModelFailure>()));
      var asked = false;
      expect(
        await registry.execute(
          'files_transfer',
          {
            'source': primary.id,
            'target': secondary.id,
            'path': 'file',
            'destination': 'copy',
          },
          (title, body) async {
            asked = true;
            expect(body, contains('/work/copy'));
            return false;
          },
        ),
        'Denied',
      );
      expect(asked, isTrue);
      conn.savedHosts[b.hostKey] = HostProfile(
        'two.example',
        22,
        'test',
        'different',
      );
      expect(() => registry.scoped(secondary.id), throwsA(isA<ModelFailure>()));
    },
  );
  test(
    'history searches archived messages and respects host and agent filters',
    () {
      final c = ConversationRecord(
        id: '1',
        title: 'example',
        route: 'local',
        hostKey: 'a',
        assistantId: 'general',
        isArchived: true,
        entries: [ChatMessage(true, '资料检索')],
      );
      expect(
        Recall.history([c], '检索', host: 'a', agent: 'general').single['index'],
        0,
      );
      expect(Recall.history([c], '检索', archived: false), isEmpty);
      expect(Recall.history([c], '检索', agent: 'other'), isEmpty);
      expect(Recall.history([c], '检索', host: 'b'), isEmpty);
      expect(const ContextSnapshot(5, 10, true).fraction, .5);
      expect(const ContextSnapshot(null, 10, true).fraction, isNull);
    },
  );
  test('automatic recall respects ownership, project scope, disabled state and preview', () async {
    for (final id in ['mine', 'foreign', 'off', 'scoped']) {
      await store.save({
        'id': id,
        'kind': 'memory',
        'agent': id == 'foreign' ? 'other' : 'general',
        'grants': ['general'],
        'automatic': true,
        'pinned': true,
        'disabled': id == 'off',
        if (id == 'scoped') 'project': 'p',
        'title': id,
        'text': '项目偏好',
      });
    }
    expect(
      (jsonDecode(
        Recall.automatic(store, 'general', 'unrelated', null),
      ) as List).single['id'],
      'mine',
    );
    expect(
      jsonDecode(Recall.automatic(store, 'general', '项目', 'p')),
      hasLength(2),
    );
    expect(
      await tools.execute('memory_search', {'query': '项目'}, (t, d) async {
        expect(d, contains('foreign'));
        return false;
      }),
      'Denied',
    );
    final plan = ToolRegistry(
      tools.connection,
      tools.policy,
      null,
      () => true,
      hub: store,
      mode: 'plan',
    );
    addTearDown(plan.stop);
    expect(plan.enabled('memory_search'), isTrue);
    expect(plan.enabled('memory_delete'), isFalse);
    expect(plan.enabled('save_memory'), isFalse);
  });
  test('private endpoints and unsafe URLs are blocked', () {
    for (final s in [
      '127.0.0.1',
      '192.168.42.2',
      '10.0.0.1',
      '169.254.169.254',
      '::1',
      '100.64.0.51',
    ]) {
      expect(HubNetwork.public(InternetAddress(s)), isFalse);
    }
    for (final u in [
      'http://example.org',
      'https://token@example.org',
      'https://example.org:8000',
    ]) {
      expect(() => HubNetwork.endpoint(u), throwsFormatException);
    }
  });
  test('encrypted journal survives reopen without replay', () async {
    final run = RunControl(store, () async {}, '1', 'secret fixture text');
    await run.mark('waiting');
    store.dispose();
    expect(
      utf8.decode(
        await File('${root.path}/agent-hub.sqlite').readAsBytes(),
        allowMalformed: true,
      ),
      isNot(contains('secret fixture text')),
    );
    store = HubStore(keys, directory: root);
    await store.ready();
    expect(store.get(run.id)?['state'], 'interrupted');
    expect(store.get(run.id)?['goal'], 'secret fixture text');
  });
  test('discovery, workflow substitution, denial and agent policy', () async {
    expect(tools.enabled('run_command'), isFalse);
    expect(tools.discover('网页').length, greaterThanOrEqualTo(2));
    await store.save({
      'kind': 'tool',
      'id': 'user_flow',
      'name': 'example',
      'type': 'flow',
      'template': '',
      'steps': [
        {
          'name': 'calculate',
          'args': {'a': '{{input}}', 'op': '+', 'b': '3'},
        },
        {
          'name': 'save_memory',
          'args': {'title': 'test', 'text': '{{previous}}'},
        },
        {'name': 'clock', 'args': {}},
      ],
    });
    var calls = 0;
    expect(
      await tools.execute('user_flow', {'input': '4'}, (t, d) async {
        calls++;
        expect(d, '7.0');
        return false;
      }),
      'Denied',
    );
    expect(calls, 1);
    expect(store.list('memory'), isEmpty);
    await store.save({
      'kind': 'policy',
      'id': 'policy-general',
      'disabled': ['calculate'],
    });
    expect(tools.enabled('calculate'), isFalse);
    await expectLater(
      tools.execute('user_flow', {'input': '1'}, (_, _) async => true),
      throwsFormatException,
    );
  });
  test('knowledge scope and sharing approval', () async {
    for (final id in ['general', 'other']) {
      await store.save({
        'id': id,
        'kind': 'knowledge',
        'agent': id,
        'title': id,
        'text': 'example',
      });
    }
    final text = await tools.execute('knowledge_search', {
      'query': 'example',
    }, (t, d) async => true);
    expect(text, contains('general'));
    expect(text, isNot(contains('other')));
    expect(
      await tools.execute('knowledge_search', {
        'query': 'example',
      }, (_, _) async => false),
      'Denied',
    );
  });

  test('the screenshot question reports only actually enabled tools without model traffic', () async {
    final conv = ConversationRecord(
      id: 'chat',
      title: 'demo',
      route: 'local',
      channelId: 'fixture',
      assistantId: 'general',
    );
    final session = LocalAgentSession(
      conv,
      LocalCatalog(keys),
      tools,
      createClient: () => throw StateError('unexpected network'),
    );
    addTearDown(session.close);
    final response = await session.sendTurn(
      const AgentTurnInput(text: '你有什么工具可以调用呢？'),
    );
    expect(response, contains('阅读网页'));
    expect(response, contains('委派任务'));
    expect(response, isNot(contains('执行命令')));
    expect(store.live, isEmpty);
    expect(store.list('run').single['state'], 'completed');
  });

  test('MCP discovery and calls use negotiated session and version', () async {
    final net = FakeMcp();
    final uri = Uri.parse('https://example.org/mcp');
    expect(await net.mcpCall(uri, '', 'tools/list', {}), contains('echo'));
    expect(
      await net.mcpCall(uri, '', 'tools/call', {
        'name': 'echo',
        'arguments': {},
      }),
      contains('done'),
    );
    expect(net.calls, [
      'initialize',
      'notifications/initialized',
      'tools/list',
      'initialize',
      'notifications/initialized',
      'tools/call',
    ]);
  });
  test(
    'model loop matches parallel results and stops identical calls',
    () async {
      final catalog = LocalCatalog(keys);
      final channel = ModelChannelProfile(
        id: 'demo',
        name: 'demo',
        protocol: GatewayProtocol.openAiChat,
        baseUrl: 'https://example.org/v1',
        modelIds: ['fixture'],
      );
      await catalog.save(channel, 'fixture');
      final conv = ConversationRecord(
        id: 'chat',
        title: 'fixture',
        route: 'local',
        channelId: 'demo',
        assistantId: 'general',
        modelId: 'fixture',
        entries: [ChatMessage(true, 'test'), ChatMessage(false, '')],
      );
      int calls = 0;
      String? prefix;
      final session = LocalAgentSession(
        conv,
        catalog,
        tools,
        createClient: () => MockClient((r) async {
          final current = calls++;
          final body = jsonDecode(r.body);
          final schemas = body['tools'] as List;
          final stable = jsonEncode([schemas, body['messages'].first]);
          prefix ??= stable;
          expect(stable, prefix);
          expect(schemas.length, lessThan(tools.schemas.length));
          expect(stable, contains('context_status'));
          expect(stable, contains('tool_search'));
          if (current == 1) {
            final msgs = body['messages'] as List;
            expect(msgs.last['tool_call_id'], 'b');
            expect(msgs[msgs.length - 2]['tool_call_id'], 'a0');
          }
          final delta = {
            'tool_calls': [
              {
                'id': 'a$current',
                'index': 0,
                'type': 'function',
                'function': {'name': 'clock', 'arguments': '{}'},
              },
              if (current == 0)
                {
                  'id': 'b',
                  'index': 1,
                  'type': 'function',
                  'function': {
                    'name': 'calculate',
                    'arguments': jsonEncode({'op': '+', 'a': '1', 'b': '2'}),
                  },
                },
            ],
          };
          return http.Response(
            'data: ${jsonEncode({
              "choices": [
                {"delta": delta},
              ],
            })}\n\ndata: [DONE]\n\n',
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        }),
      );
      addTearDown(session.close);
      await expectLater(
        session.sendTurn(const AgentTurnInput(text: 'test')),
        throwsA(
          isA<ModelFailure>().having(
            (e) => e.message,
            'reason',
            contains('Repeated'),
          ),
        ),
      );
      expect(calls, 4);
      expect(store.list('run').single['steps'], hasLength(4));
      expect(store.list('run').single['state'], 'failed');
    },
  );
}

class FakeMcp extends HubNetwork {
  final calls = <String>[];
  @override
  Future<(String, String?)> request(
    Uri uri, {
    String? body,
    Map<String, String> headers = const {},
    int? rpc,
  }) async {
    final req = jsonDecode(body!);
    calls.add(req['method']);
    if (rpc != 1) {
      expect(headers['Mcp-Session-Id'], 'fixture');
      expect(headers['MCP-Protocol-Version'], '2025-06-18');
    }
    if (rpc == 0) {
      expect(req.containsKey('id'), isFalse);
      return ('', null);
    }
    final result = rpc == 1
        ? {'protocolVersion': '2025-06-18'}
        : req['method'] == 'tools/list'
        ? {
            'tools': [
              {
                'name': 'echo',
                'inputSchema': {'type': 'object'},
              },
            ],
          }
        : {
            'content': [
              {'type': 'text', 'text': 'done'},
            ],
          };
    return (
      jsonEncode({'id': rpc, 'jsonrpc': '2.0', 'result': result}),
      'fixture',
    );
  }
}
