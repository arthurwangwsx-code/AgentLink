import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/ui/chat/composer/composer_bar.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/runtime/local_catalog.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:agent_chat_flutter/runtime/request_budget.dart';
import 'package:agent_chat_flutter/runtime/skill_library.dart';
import 'package:agent_chat_flutter/runtime/phone_bridge.dart';
import 'package:agent_chat_flutter/runtime/model_provider.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/run_protocol.dart';
import 'package:agent_chat_flutter/transport/http_ws/gateway_transport.dart';
import 'package:agent_chat_flutter/backends/codex_adapter.dart';

import 'persistent_sessions_test.dart' show RpcFixture;

void main() {
  testWidgets('local skill picker does not depend on an SSH connection', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final conn = ConnectionController();
    final chat = ChatController(connection: conn);
    final input = TextEditingController();
    addTearDown(conn.dispose);
    addTearDown(chat.dispose);
    addTearDown(input.dispose);
    chat.openLocal(
      ModelChannelProfile(
        id: 'test',
        name: 'Test',
        protocol: GatewayProtocol.openAiChat,
        baseUrl: 'https://example.org/v1',
        modelIds: ['model'],
      ),
      'model',
      LocalCatalog.defaults.first,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ComposerBar(
              connection: conn,
              chat: chat,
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
    );
    await tester.enterText(find.byKey(const Key('chatInput')), '@');
    await tester.pumpAndSettle();
    expect(conn.isSshVerified, isFalse);
    expect(find.text('Choose skill'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  test('partial updates preserve metadata and terminal failure', () {
    const first = ToolCallState(
      id: '1',
      verb: 'Edit',
      summary: 'Patch',
      argsJson: '{}',
    );
    final done = RunProtocol.merge(
      first,
      const ToolCallState(
        id: '1',
        verb: 'Tool',
        summary: 'Tool',
        output: 'failed',
        status: ToolCallStatus.failed,
      ),
    );
    expect(done.summary, 'Patch');
    expect(done.argsJson, '{}');
    expect(RunProtocol.merge(done, first).status, ToolCallStatus.failed);
    expect(
      RunProtocol.codex({
        'type': 'commandExecution',
        'id': '2',
        'exitCode': 1,
      }, true).status,
      ToolCallStatus.failed,
    );
    expect(
      RunProtocol.codex({
        'type': 'mcpToolCall',
        'id': '3',
        'result': {'isError': true},
      }, true).status,
      ToolCallStatus.failed,
    );
  });
  test('unknown cache and context differ from zero; weighted read ratio', () {
    final old = TokenUsageSnapshot.fromJson({
      'in': 200,
      'out': 5,
      'ctxWindow': 1000,
    });
    expect(old.contextFraction, isNull);
    expect(old.hitRate, '—');
    final meter = UsageMeter()
      ..add(
        const TokenUsageSnapshot(
          inputTokens: 900,
          cachedTokens: 720,
          cacheWrite: 40,
        ),
      )
      ..add(
        const TokenUsageSnapshot(
          inputTokens: 100,
          cacheReported: true,
          cacheWrite: 30,
        ),
      );
    final value = TokenUsageSnapshot.fromJson(
      meter.snapshot(used: 100, window: 1000).toJson(),
    );
    expect(value.hitRate, '72.0%');
    expect(value.cacheWrite, 70);
    expect(value.contextFraction, .1);
    meter.add(old);
    expect(meter.snapshot().hitRate, '—');
  });
  test('budget reserves tools, images and output without changing original messages', () {
    final b = RequestBudget(16000);
    final messages = [
      for (int i = 0; i < 12; i++) ChatMessage(i.isEven, '$i original'),
    ];
    final small = RequestBudget.compact(messages);
    expect(small.length, 6);
    expect(messages.first.body, '0 original');
    b.measure(
      small,
      'system',
      [
        {'name': 'read'},
      ],
      '',
      1,
    );
    expect(b.parts['attachments'], 1600);
    expect(b.parts['tools'], greaterThan(0));
    expect(b.remaining, 16000 - b.used - b.reserved);
    b.measure(
      [
        {'role': 'tool', 'content': '数' * 12000},
      ],
      '',
      [],
      '',
      0,
    );
    expect(b.remaining, 0);
  });
  test('SKILL.md front matter and scope-bound version', () {
    final data = SkillLibrary.parse(
      '---\nname: deep-read\ndescription: 阅读\n---\nSummarize sources.',
    );
    expect(data['body'], 'Summarize sources.');
    expect(
      SkillLibrary.token({...data, 'id': 'uuid', 'version': 3}),
      '@{skill:deep-read#uuid.3}',
    );
    expect(
      () => SkillLibrary.parse(
        '---\nname: ../invalid\ndescription: test\n---\nbody',
      ),
      throwsFormatException,
    );
  });
  test(
    'revocation during review returns nothing and requests cannot overlap',
    () async {
      final wait = Completer<String?>();
      final request = {'collection': 'history', 'query': 'private'};
      final b = PhoneBridge(
        (_, _, _) => wait.future,
        (_) => true,
        () => throw StateError('unused'),
        () {},
      )..bind(Object());
      final pending = b.request('1', request);
      expect(await b.request('2', request), isNull);
      await b.close();
      wait.complete('private');
      expect(await pending, isNull);
      expect(await b.request('3', request), isNull);
    },
  );
  test(
    'Codex dynamic tool requires matching thread, turn and explicit selection',
    () async {
      final ch = RpcFixture(), s = CodexAppServerSession(ch, '/tmp');
      var reviews = 0;
      final link = PhoneBridge(
        (k, q, valid) async {
          reviews++;
          return q == 'allow' ? 'selected only' : null;
        },
        (v) => identical(v, s),
        () => throw StateError('unused'),
        () {},
      );
      addTearDown(s.close);
      await link.open(() => s.start());
      expect(
        ch.requests
            .firstWhere(
              (e) => e['method'] == 'thread/start',
            )['params']['dynamicTools']
            .single['name'],
        PhoneBridge.name,
      );
      final sub = s.events.listen((_) {});
      addTearDown(sub.cancel);
      final turn = s.send('fixture', (_) {});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      Future<Json> call(int id, String turn, String query) async {
        ch.emit({
          'id': id,
          'method': 'item/tool/call',
          'params': {
            'tool': PhoneBridge.name,
            'threadId': 's1',
            'turnId': turn,
            'callId': 'c$id',
            'arguments': {'collection': 'history', 'query': query},
          },
        });
        for (int i = 0; i < 100; i++) {
          final reply = ch.requests
              .where((r) => r['id'] == id && r.containsKey('result'))
              .firstOrNull;
          if (reply != null) return reply['result'];
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        throw StateError('Missing reply');
      }

      expect((await call(500, 'other', 'allow'))['success'], false);
      final denied = await call(501, 'accepted-1', 'private');
      expect(denied['success'], false);
      expect(jsonEncode(denied), isNot(contains('private')));
      expect(
        (await call(502, 'accepted-1', 'allow'))['contentItems'].single['text'],
        'selected only',
      );
      expect(reviews, 2);
      ch.emit({
        'method': 'turn/completed',
        'params': {
          'threadId': 's1',
          'turn': {'id': 'accepted-1', 'status': 'completed'},
        },
      });
      await turn.timeout(const Duration(seconds: 2));
    },
  );
  for (final protocol in [
    GatewayProtocol.anthropicMessages,
    GatewayProtocol.openAiChat,
    GatewayProtocol.responses,
  ]) {
    test('$protocol streaming cache accounting and default retention', () async {
      final profile = ModelChannelProfile(
        id: 'test',
        name: 'test',
        protocol: protocol,
        baseUrl: 'https://example.org/v1',
      );
      final client = MockClient((req) async {
        final data = jsonDecode(req.body);
        expect(data.containsKey('prompt_cache_retention'), false);
        expect(req.body, isNot(contains('cache_control')));
        final events = protocol == GatewayProtocol.anthropicMessages
            ? [
                {
                  'type': 'message_start',
                  'message': {
                    'usage': {
                      'input_tokens': 10,
                      'cache_read_input_tokens': 60,
                      'cache_creation_input_tokens': 30,
                    },
                  },
                },
                {
                  'type': 'content_block_delta',
                  'delta': {'type': 'text_delta', 'text': 'ok'},
                },
                {
                  'type': 'message_delta',
                  'usage': {'output_tokens': 3},
                },
                {'type': 'message_stop'},
              ]
            : protocol == GatewayProtocol.responses
            ? [
                {'type': 'response.output_text.delta', 'delta': 'ok'},
                {
                  'type': 'response.completed',
                  'response': {
                    'output': [],
                    'usage': {
                      'input_tokens': 100,
                      'input_tokens_details': {
                        'cached_tokens': 60,
                        'cache_write_tokens': 30,
                      },
                      'output_tokens': 3,
                    },
                  },
                },
              ]
            : [
                {
                  'choices': [
                    {
                      'delta': {'content': 'ok'},
                    },
                  ],
                },
                {
                  'choices': [],
                  'usage': {
                    'prompt_tokens': 100,
                    'prompt_tokens_details': {'cached_tokens': 60},
                    'completion_tokens': 3,
                  },
                },
              ];
        return http.Response(
          '${events.map((e) => "data: ${jsonEncode(e)}\n\n").join()}data: [DONE]\n\n',
          200,
        );
      });
      addTearDown(client.close);
      late TokenUsageSnapshot result;
      await ModelProvider(profile, '', client).complete(
        <Json>[],
        'stable',
        'model',
        [],
        (_) {},
        (e) {
          if (e is UsageUpdateEvent) result = e.usage;
        },
      );
      expect(result.inputTokens, 100);
      expect(result.outputTokens, 3);
      expect(result.hitRate, '60.0%');
      expect(
        result.cacheWrite,
        protocol == GatewayProtocol.openAiChat ? null : 30,
      );
    });
  }
}
