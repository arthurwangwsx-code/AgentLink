import 'dart:typed_data';

import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/ui/preview/attachment_preview.dart';
import 'package:agent_chat_flutter/domain/content_reference.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/remote/preview_file_reader.dart';
import 'package:agent_chat_flutter/state/content_preview_source.dart';
import 'package:agent_chat_flutter/ui/files/catalog.dart';
import 'package:agent_chat_flutter/ui/files/filters.dart';
import 'package:agent_chat_flutter/ui/files/file_preferences.dart';
import 'package:agent_chat_flutter/ui/preview/content_preview.dart';
import 'package:agent_chat_flutter/ui/preview/reader_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Source extends Fake implements ContentPreviewSource {
  @override
  bool get active => true;
  @override
  String get hostLabel => 'host';
  @override
  Future<PreviewFile> read(
    FileReference item,
    PreviewCancellation cancellation,
  ) async => PreviewFile(
    item.path,
    PreviewFileKind.text,
    Uint8List.fromList(('0123456789' * 50).codeUnits),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await filePrefs.ready;
  });
  test('headings ignore fences and duplicate labels remain distinct', () {
    final parts = splitMarkdown(['# Test', '~~~', '# skip', '~~~', '# Test']);
    expect(parts.map((p) => p.title), ['Test', 'Test']);
    expect(parts.first.body, contains('# skip'));
  });
  test('combine kind, date, favorite and size constraints', () {
    final now = DateTime(2026, 1, 7);
    final e = Entry(
      name: 'test.txt',
      path: '/test.txt',
      isDirectory: false,
      sizeBytes: 1048576,
      modifiedAtMs: DateTime(2026, 1, 1).millisecondsSinceEpoch,
    );
    final f = FileFilter()
      ..kinds.addAll([Kind.text, Kind.image])
      ..days = 7
      ..starred = true
      ..bytes = 2;
    expect(f.matches(e, true, now), isTrue);
    expect(f.matches(e, false, now), isFalse);
    expect(f.matches(e, true, DateTime(2026, 1, 8)), isFalse);
    f.bytes = 1;
    expect(f.matches(e, true, now), isFalse);
  });
  test(
    'preferences persist and history limit is applied immediately',
    () async {
      final catalog = Catalog('qa');
      await catalog.load();
      catalog.visit(
        Entry(
          path: '/a',
          name: 'a',
          isDirectory: false,
          sizeBytes: 0,
          modifiedAtMs: 0,
        ),
      );
      await filePrefs.set('recent', 0);
      expect(catalog.recent, isEmpty);
      final other = FilePreferences();
      await other.ready;
      expect(other.get('recent'), 0);
      catalog.dispose();
      await filePrefs.reset();
    },
  );
  test(
    'local preview cannot resolve siblings or read a different attachment',
    () async {
      final a = AttachmentOrigin(
        ComposerAttachment(
          id: '1',
          kind: AttachmentKind.file,
          name: 'a.md',
          mimeType: 'text/markdown',
          sizeBytes: 3,
          bytes: Uint8List.fromList('# A'.codeUnits),
        ),
        'Local',
      );
      final f = await a.read(
        const FileReference('a.md', 'a.md'),
        PreviewCancellation(),
      );
      expect(f.kind, PreviewFileKind.markdown);
      expect(a.inside('a.md'), isNull);
      await expectLater(
        a.read(const FileReference('other', 'other'), PreviewCancellation()),
        throwsA(isA<PreviewFileException>()),
      );
    },
  );
  testWidgets('settings change on a small screen without obscuring content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const FileSettings(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Folders first'));
    await tester.pumpAndSettle();
    expect(filePrefs.flag('folders'), isFalse);
    await tester.runAsync(filePrefs.reset);
    await tester.pumpAndSettle();
    expect(filePrefs.flag('folders'), isTrue);
  });
  testWidgets(
    'root preview covers tabs, allows horizontal scrolling and edge back',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            bottomNavigationBar: const Text('Tabs'),
            body: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (c) => Center(
                  child: TextButton(
                    onPressed: () => openContentReference(
                      c,
                      reference: const FileReference('/a.txt', '/a.txt'),
                      label: 'a.txt',
                      source: _Source(),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Tabs'), findsNothing);
      expect(find.text('a.txt'), findsOneWidget);
      final row = find.text('0123456789' * 50);
      final x = tester.getTopLeft(row).dx;
      await tester.dragFrom(
        Offset(290, tester.getCenter(row).dy),
        const Offset(-150, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(row).dx, lessThan(x));
      await tester.dragFrom(const Offset(2, 300), const Offset(650, 0));
      await tester.pumpAndSettle();
      expect(find.text('Tabs'), findsOneWidget);
    },
  );
}
