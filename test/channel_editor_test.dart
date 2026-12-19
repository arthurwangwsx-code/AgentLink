import 'package:agent_chat_flutter/runtime/local_catalog.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/ui/settings/pages/channel_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final size in [const Size(320, 568), const Size(834, 1112)]) {
    testWidgets(
      'Channel editor scrolls with large text, dark theme and keyboard on $size',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: const TextScaler.linear(1.35)),
              child: child!,
            ),
            home: ChannelEditor(
              LocalCatalog(SecureCredentialsStore()),
              const [],
              null,
            ),
          ),
        );
        final openAI = find.byKey(const Key('provider-OpenAI'));
        await tester.tap(openAI);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('local-name')))
              .controller!
              .text,
          'OpenAI',
        );
        expect(find.text('https://api.openai.com/v1'), findsOneWidget);
        expect(find.byKey(const Key('local-baseUrl')), findsNothing);
        final models = find.byKey(const Key('local-models'));
        await tester.ensureVisible(models);
        await tester.enterText(models, 'fixture');
        tester.view.viewInsets = const FakeViewPadding(bottom: 200);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        final save = find.byKey(const Key('local-save'));
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(save).dy,
          lessThanOrEqualTo(size.height - 200),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
