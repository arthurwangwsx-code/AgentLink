import 'package:flutter/services.dart';
import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('$platform opaque mode and unavailable native actions', (
      tester,
    ) async {
      for (final name in ['adaptive_ui/menu', 'adaptive_ui/symbols']) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(name),
          (call) async => throw MissingPluginException(),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: const UiTokens(nativeGlass: true, style: SurfaceStyle.solid)
              .theme(Brightness.light, seed: 0xff2277bb)
              .copyWith(platform: platform),
          home: const Scaffold(
            body: AdaptiveSurface(child: AdaptiveGlyph(UiGlyph.more, size: 20)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsOneWidget);
      var calls = 0;
      await adaptiveQuickMenu(
        tester.element(find.byType(AdaptiveGlyph)),
        {'Action': () => fail('unexpected selection')},
        'Cancel',
        () => calls++,
      );
      expect(calls, 1);
    });
  }
}
