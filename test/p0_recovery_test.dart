import 'package:agent_chat_flutter/backends/acp_adapter.dart';
import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/domain/persistent_session.dart';
import 'package:agent_chat_flutter/state/remote_history_projection.dart';
import 'package:flutter_test/flutter_test.dart';

import 'persistent_sessions_test.dart' show RpcFixture;

void main() {
  test('read-only survives mode selection and declines approval', () async {
    final ch = RpcFixture();
    final s = CodexAppServerSession(ch, '/tmp');
    await s.start();
    final sub = s.events.listen((_) {});
    await s.setMode('read-only');
    await s.setMode('plan');
    expect(s.readOnly, isTrue);
    await s.setMode('auto');
    expect(s.readOnly, isTrue);
    final done = s.send('hi', (_) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final request = ch.requests.firstWhere((m) => m['method'] == 'turn/start');
    expect(request['params']['sandboxPolicy']['type'], 'readOnly');
    ch.emit({
      'id': 77,
      'method': 'item/commandExecution/requestApproval',
      'params': {'threadId': 's1'},
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ch.requests.last['result']['decision'], 'decline');
    ch.emit({
      'method': 'turn/completed',
      'params': {
        'threadId': 's1',
        'turn': {'id': 'accepted-1', 'status': 'completed'},
      },
    });
    await done.timeout(const Duration(seconds: 2));
    await sub.cancel();
    await s.close();
  });
  test('ACP snapshots retain last plan, artifact, diff and usage once', () {
    final replay = AcpReplay();
    replay.add({
      'sessionUpdate': 'user_message_chunk',
      'content': {'type': 'text', 'text': 'go'},
    });
    for (final status in ['in_progress', 'completed']) {
      replay.add({
        'sessionUpdate': 'plan',
        'entries': [
          {'status': status, 'content': 'step'},
        ],
      });
      replay.add({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 'a',
        'status': status,
        'content': [
          {
            'type': 'diff',
            'path': 'x',
            'oldText': 'one\ntwo',
            'newText': 'one\nthree',
          },
          {
            'type': 'content',
            'content': {'type': 'resource_link', 'uri': 'file:///tmp/x'},
          },
        ],
      });
    }
    replay.add({
      'sessionUpdate': 'agentlink_usage',
      'usage': {'inputTokens': 20, 'outputTokens': 2},
    });
    final snap = RemoteSessionSnapshot(
      sessionId: 's',
      state: RemoteExecutionState.idle,
      turns: replay.finish(),
    );
    final m = mergeRemoteHistory(projectRemoteHistory(snap), snap).last;
    expect(m.diffs.single.addedLines, 1);
    expect(
      m.toolCalls.where((c) => c.verb == 'Plan').single.summary,
      contains('✓'),
    );
    expect(m.toolCalls.where((c) => c.verb == 'View'), hasLength(1));
    expect(m.turnUsage?.totalTokens, 22);
  });
}
