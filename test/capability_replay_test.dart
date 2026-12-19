import 'package:agent_chat_flutter/domain/persistent_session.dart';
import 'package:agent_chat_flutter/state/remote_history_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remote plan, image and diff replay without duplication', () {
    final snap = RemoteSessionSnapshot(
      sessionId: 's',
      state: RemoteExecutionState.idle,
      turns: [
        {
          'id': 't',
          'items': [
            {'type': 'plan', 'text': '检查', 'id': 'p'},
            {'type': 'imageView', 'path': 'image.png', 'id': 'i'},
            {
              'type': 'fileChange',
              'id': 'f',
              'changes': [
                {'path': 'a', 'diff': '--- a\n+++ b\n-x\n+y'},
              ],
            },
          ],
        },
      ],
    );
    final first = projectRemoteHistory(snap);
    final next = mergeRemoteHistory(first, snap).single;
    expect(next.toolCalls.length, 3);
    expect(next.diffs.single.addedLines, 1);
    expect(next.diffs.single.removedLines, 1);
  });
}
