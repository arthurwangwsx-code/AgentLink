import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'history is a separate full-screen route and settings offers SSH verification',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        AgentChatApp(localeController: LocaleController(initialLocale: const Locale('en'))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('historyOpen')));
      await tester.pumpAndSettle();
      expect(find.text('Hosts & chats'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.byKey(const Key('openSettings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sshVerify')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('sshTest'))).onPressed,
        isNull,
      );
    },
  );

  testWidgets('left-edge swipe opens Codex chat drawer smoothly', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      AgentChatApp(localeController: LocaleController(initialLocale: const Locale('en'))),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('drawerSearch')), findsNothing);
    await tester.dragFrom(const Offset(12, 300), const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawerSearch')), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawerScrim')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawerSearch')), findsNothing);
  });

  testWidgets('language switcher toggles between English and Chinese and persists', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final localeController = LocaleController(initialLocale: const Locale('en'));
    await tester.pumpWidget(AgentChatApp(localeController: localeController));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('connect')));
    await tester.pumpAndSettle();
    expect(find.text('Connections & Settings'), findsOneWidget);

    final selector = find.byKey(const Key('languageSelector'));
    await tester.ensureVisible(selector);
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();

    expect(find.text('连接与设置'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('appLocale'), 'zh');
  });
}
