import 'package:adaptive_ui/gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('independent platform and theme controls', (tester) async {
    await tester.pumpWidget(const Gallery());
    await tester.tap(find.text('iOS').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark').first);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(AppBar))).platform,
      TargetPlatform.android,
    );
    expect(
      Theme.of(tester.element(find.byType(AppBar))).brightness,
      Brightness.dark,
    );
  });
}
