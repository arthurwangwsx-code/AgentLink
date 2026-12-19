import 'package:agent_chat_flutter/ui/chat/sharing_consent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final zh in [true, false]) {
    testWidgets('explicit permission applies only to a single turn, zh=$zh', (
      tester,
    ) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          locale: Locale(zh ? 'zh' : 'en'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(),
        ),
      );
      await tester.pumpAndSettle();
      for (final allow in [false, true, false]) {
        final result = confirmSharing(
          key.currentState!.overlay!.context,
          'demo.invalid',
          allow,
        );
        await tester.pumpAndSettle();
        expect(find.text('demo.invalid'), findsOneWidget);
        final button = find.text(
          allow ? (zh ? '仅允许本轮' : 'Allow this turn') : (zh ? '取消' : 'Cancel'),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(await result, allow);
      }
    });
  }
}
