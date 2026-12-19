import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/backends/acp_adapter.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/persistent_session.dart';
import 'package:agent_chat_flutter/state/remote_history_projection.dart';
import 'package:agent_chat_flutter/ui/chat/composer/workflow_sheet.dart';

import 'persistent_sessions_test.dart' show RpcFixture;

void main() {
  testWidgets(
    'old recipe previews Chinese IME input without storing the value',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'agentlink.workflow.v1': '检查 {{目录}}\n---\n总结',
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('home'))),
      );
      final choice = chooseRecipe(
        tester.element(find.text('home')),
        prefs,
        true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & preview'));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField));
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'mu',
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: '目录甲'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send in order'));
      await tester.pumpAndSettle();
      final result = await choice;
      expect(result!.prompts, ['检查 目录甲', '总结']);
      expect(result.run, isTrue);
      expect(prefs.getStringList('agentlink.recipes.v2'), [
        '检查 {{目录}}\n---\n总结',
      ]);
      expect(prefs.containsKey('agentlink.workflow.v1'), isFalse);
    },
  );

  test('parameters cannot insert new steps', () {
    final recipe = PromptRecipe('检查 {{目录}}\n---\n总结 {{目录}}');
    expect(recipe.fields, ['目录']);
    expect(() => recipe.render({}), throwsFormatException);
    expect(recipe.render({'目录': 'a\n---\nb'}).length, 2);
    expect(() => PromptRecipe('a\n---\n').render({}), throwsFormatException);
    expect(
      () => PromptRecipe(List.filled(9, 'a').join('\n---\n')).render({}),
      throwsFormatException,
    );
  });
  for (final delta in [true, false]) {
    test('inline review keeps exactly one answer, delta $delta', () async {
      final channel = RpcFixture()..active = false;
      final session = CodexAppServerSession(
        channel,
        '/tmp',
        detachedRuntime: true,
      );
      await session.start();
      final answer = StringBuffer();
      final done = session.sendTurn(
        const AgentTurnInput(text: '/review', reviewChanges: true),
        onDelta: answer.write,
      );
      await Future<void>.delayed(Duration.zero);
      expect(channel.methods, contains('review/start'));
      expect(channel.methods, isNot(contains('turn/start')));
      void emit(String method, Map body) => channel.emit({
        'method': method,
        'params': {'threadId': 's1', ...body},
      });
      emit('item/completed', {
        'item': {'type': 'exitedReviewMode', 'review': 'result'},
      });
      if (delta) emit('item/agentMessage/delta', {'delta': 'result'});
      emit('turn/completed', {
        'turn': {'status': 'completed'},
      });
      expect(await done, 'completed');
      expect(answer.toString(), 'result');
      await session.close();
    });
  }
  test('review cannot bypass strict permissions', () async {
    final channel = RpcFixture()..active = false;
    final session = CodexAppServerSession(
      channel,
      '/tmp',
      strictDenyPermissions: true,
    );
    await session.start();
    await expectLater(
      session.sendTurn(
        const AgentTurnInput(text: '/review', reviewChanges: true),
      ),
      throwsA(anything),
    );
    expect(channel.methods, isNot(contains('review/start')));
    await session.close();
  });
  test(
    'two projections preserve review and artifact without duplicate body',
    () {
      final path = AcpReplay.resourcePath({
        'type': 'resource_link',
        'uri': 'file:///tmp/output.pdf?token=secret',
      });
      expect(path, 'file:///tmp/output.pdf');
      final snapshot = RemoteSessionSnapshot(
        sessionId: 's1',
        state: RemoteExecutionState.idle,
        turns: [
          {
            'id': 't',
            'items': [
              {'type': 'enteredReviewMode'},
              {'type': 'exitedReviewMode', 'review': 'ok'},
              {'type': 'agentMessage', 'text': 'ok'},
              {'type': 'artifact', 'path': path},
            ],
          },
        ],
      );
      for (var i = 0; i < 2; i++) {
        final view = projectRemoteHistory(snapshot);
        expect(view.map((e) => e.body), ['/review', 'ok']);
        expect(view.last.toolCalls.single.summary, path);
      }
    },
  );
}
