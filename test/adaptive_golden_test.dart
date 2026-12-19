import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:agent_chat_flutter/ui/files/file_tile.dart';
import 'package:agent_chat_flutter/ui/files/catalog.dart';
import 'package:agent_chat_flutter/domain/host_workspace_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'non-dismissible adaptive sheet preserves result with reduced motion',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: Text('Home')),
          ),
        ),
      );
      final result = adaptiveSheet<int>(
        context: tester.element(find.text('Home')),
        isDismissible: false,
        enableDrag: false,
        builder: (context) => TextButton(
          onPressed: () => Navigator.pop(context, 42),
          child: const Text('Select'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      expect(await result, 42);
    },
  );
  setUpAll(() async {
    final config = File('.dart_tool/package_config.json');
    final packages = jsonDecode(config.readAsStringSync())['packages'] as List;
    final flutter = config.absolute.uri.resolve(
      packages.singleWhere((v) => v['name'] == 'flutter')['rootUri'] as String,
    );
    final fonts = Uri.directory(File.fromUri(flutter).path)
        .resolve('../../bin/cache/artifacts/material_fonts/');
    for (final family in [
      'Roboto',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      'MaterialIcons',
    ]) {
      final loader = FontLoader(family);
      final names = family == 'MaterialIcons'
          ? ['MaterialIcons-Regular.otf']
          : ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'];
      for (final name in names) {
        loader.addFont(
          File.fromUri(fonts.resolve(name))
              .readAsBytes()
              .then((bytes) => ByteData.sublistView(bytes)),
        );
      }
      await loader.load();
    }
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final b in Brightness.values) {
      test('file contrast ${platform.name} ${b.name}', () {
        final scheme = const UiTokens()
            .theme(b, platform: platform)
            .colorScheme;
        for (final kind in Kind.values) {
          final ratio =
              (scheme.iconOnSurface(kind.color).computeLuminance() + .05) /
              (scheme.surface.computeLuminance() + .05);
          expect(ratio >= 3 || ratio <= 1 / 3, isTrue, reason: kind.name);
        }
      });
      testWidgets('adaptive surfaces ${platform.name} ${b.name}', (
        tester,
      ) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: const UiTokens().theme(
              b,
              platform: platform,
              seed: 0xff8055e8,
            ),
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 360,
                  height: 510,
                  child: Material(
                    child: Column(
                      children: [
                        SettingsSectionGroup(
                          title: 'UI',
                          children: [
                            SettingsRadioRow(
                              title: 'Mode',
                              selected: true,
                              onTap: () {},
                            ),
                            const SettingsInfoRow(
                              label: 'Host',
                              value: 'Studio',
                            ),
                          ],
                        ),
                        AccentPicker(
                          value: 0xff8055e8,
                          onChanged: (_) {},
                          labels: const [
                            'Blue',
                            'Purple',
                            'Green',
                            'Orange',
                            'Pink',
                            'Teal',
                            'Gray',
                            'Mono',
                          ],
                        ),
                        FileTile(
                          entry: const RemoteFileEntry(
                            name: 'docs',
                            path: '/docs',
                            isDirectory: true,
                          ),
                          grid: false,
                          starred: true,
                          selected: false,
                          tap: () {},
                          more: () {},
                          star: () {},
                          showPath: false,
                        ),
                        const Expanded(
                          child: AdaptiveEmptyState(
                            icon: Icons.terminal,
                            title: 'Terminal',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/${platform.name}_${b.name}.png'),
        );
      });
    }
  }
}
