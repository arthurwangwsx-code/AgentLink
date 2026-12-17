import 'dart:io';

import 'package:agent_chat_flutter/archive.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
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
        'version': 2,
        'selected': 'first',
        'chats': {
          'first': {'title': 'First', 'route': 'r1', 'draft': '第一条', 'entries': []},
        },
      });
      final b = store.write({
        'version': 2,
        'selected': 'second',
        'chats': {
          'second': {'title': 'Second', 'route': 'r2', 'draft': '第二条', 'entries': []},
        },
      });
      await Future.wait([a, b]);
      final restored = await ArchiveStore(file).read();
      expect(restored?['selected'], 'second');
      expect((restored?['chats'] as Map)['second']['draft'], '第二条');
      expect(await File('${file.path}.tmp').exists(), isFalse);
    },
  );

  test('legacy v1 archive migrates losslessly into v2 conversation models', () async {
    final dir = await Directory.systemTemp.createTemp('archive-v1');
    addTearDown(() async => dir.delete(recursive: true));
    final file = File('${dir.path}/history.json');
    await file.writeAsString(
      '{"version":1,"selected":"c1","chats":{"c1":{"title":"Old Chat","route":"[\\"host\\"]","draft":"hello","entries":[{"user":true,"body":"hi"}]}}}',
    );
    final raw = await ArchiveStore(file).read();
    expect(raw, isNotNull);
    final restored = ConversationRecord.fromJson(
      'c1',
      (raw!['chats'] as Map<String, dynamic>)['c1'] as Map<String, dynamic>,
    );
    expect(restored.title, 'Old Chat');
    expect(restored.draft, 'hello');
    expect(restored.protocol, BackendProtocol.acp);
    expect(restored.entries.single.body, 'hi');
  });

  test('corrupt or future archive is never overwritten', () async {
    final dir = await Directory.systemTemp.createTemp('archive-qa');
    addTearDown(() async => dir.delete(recursive: true));
    final file = File('${dir.path}/history.json');
    for (final existing in ['not valid JSON', '{"version":7,"chats":{}}']) {
      await file.writeAsString(existing);
      final store = ArchiveStore(file);
      await expectLater(store.read(), throwsFormatException);
      await expectLater(
        store.write({'version': 2, 'chats': {}}),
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

  testWidgets('completed Markdown code block renders copy action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReplyText('```dart\nvoid main() {}\n```'),
        ),
      ),
    );
    expect(find.text('dart'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
  });
}
