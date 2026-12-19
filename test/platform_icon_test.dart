import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each platform symbol maps to a unique fallback', () {
    expect(UiGlyph.byIcon.length, UiGlyph.values.length);
  });
  testWidgets(
    'same symbol shares native request and retains accessible fallback',
    (tester) async {
      var requests = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('adaptive_ui/symbols'),
        (call) async {
          requests++;
          expect(call.arguments.first, 'doc.on.doc');
          return null;
        },
      );
      Future<void> render(TargetPlatform platform) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: const Row(
              children: [
                PlatformIcon(
                  Icons.copy_all_rounded,
                  size: 17,
                  semanticLabel: 'Copy',
                ),
                PlatformIcon(Icons.copy_all_rounded, size: 17),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.copy_all_rounded), findsNWidgets(2));
        expect(find.bySemanticsLabel('Copy'), findsOneWidget);
      }

      await render(TargetPlatform.android);
      expect(requests, 0);
      await render(TargetPlatform.iOS);
      await tester.pumpWidget(const SizedBox());
      await render(TargetPlatform.iOS);
      expect(requests, 1);
    },
  );
}
