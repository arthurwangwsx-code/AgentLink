import 'dart:io';

import 'package:agent_chat_flutter/archive.dart';
import 'package:agent_chat_flutter/reply_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'history is atomically replaced in write order and can reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('archive-qa');
      addTearDown(() async => dir.delete(recursive: true));
      final file = File('${dir.path}/history.json');
      final store = ArchiveStore(file);
      final a = store.write({
        'version': 1,
        'selected': 'first',
        'chats': {
          'first': {'draft': '第一条'},
        },
      });
      final b = store.write({
        'version': 1,
        'selected': 'second',
        'chats': {
          'second': {'draft': '第二条'},
        },
      });
      await Future.wait([a, b]);
      final restored = await ArchiveStore(file).read();
      expect(restored?['selected'], 'second');
      expect(restored?['chats'], {
        'second': {'draft': '第二条'},
      });
      expect(await File('${file.path}.tmp').exists(), isFalse);
    },
  );

  test('corrupt or future archive is never overwritten', () async {
    final dir = await Directory.systemTemp.createTemp('archive-qa');
    addTearDown(() async => dir.delete(recursive: true));
    final file = File('${dir.path}/history.json');
    for (final existing in ['not valid JSON', '{"version":7,"chats":{}}']) {
      await file.writeAsString(existing);
      final store = ArchiveStore(file);
      await expectLater(store.read(), throwsFormatException);
      await expectLater(
        store.write({'version': 1, 'chats': {}}),
        throwsStateError,
      );
      expect(await file.readAsString(), existing);
    }
  });

  testWidgets('Markdown remote image is replaced with a local placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReplyText(
            '![label](https://example.invalid/never-fetch.png)\n\n**bold**',
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets(
    'active stream stays plain and large Markdown preview is bounded',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ReplyText('**partial**', streaming: true)),
        ),
      );
      expect(
        find.byWidgetPredicate(
          (x) => x is SelectableText && x.data == '**partial**',
        ),
        findsOneWidget,
      );
      final long = List.filled(ReplyText.sizeLimit + 32, 'A').join();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ReplyText(long))),
      );
      final preview = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(preview.data!.length, lessThan(long.length + 70));
      expect(preview.data, contains('Preview limited'));
    },
  );
}
