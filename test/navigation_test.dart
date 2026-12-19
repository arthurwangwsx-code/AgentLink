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
        AgentChatApp(
          localeController: LocaleController(initialLocale: const Locale('en')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('historyOpen')));
      await tester.pumpAndSettle();
      expect(find.text('Chats'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.byKey(const Key('openSettings')));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settingsEntry_hostConnection')));
      await tester.pumpAndSettle();
      expect(find.text('Hosts'), findsOneWidget);
      await tester.tap(find.byTooltip('New host'));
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
      AgentChatApp(
        localeController: LocaleController(initialLocale: const Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('drawerSearch')), findsNothing);
    await tester.dragFrom(const Offset(12, 300), const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawerSearch')), findsOneWidget);

    final scrim = tester.getRect(find.byKey(const Key('drawerScrim')));
    await tester.tapAt(scrim.centerRight - const Offset(8, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawerSearch')), findsNothing);
  });

  testWidgets(
    'language secondary page toggles between English and Chinese and persists',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final localeController = LocaleController(
        initialLocale: const Locale('en'),
      );
      await tester.pumpWidget(AgentChatApp(localeController: localeController));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chatMore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settingsHeaderAction')));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);

      final generalEntry = find.byKey(const Key('settingsEntry_general'));
      await tester.scrollUntilVisible(generalEntry, 200);
      await tester.ensureVisible(generalEntry);
      await tester.pumpAndSettle();
      await tester.tap(generalEntry);
      await tester.pumpAndSettle();

      final langEntry = find.byKey(const Key('general_entry_language'));
      await tester.ensureVisible(langEntry);
      await tester.pumpAndSettle();
      await tester.tap(langEntry);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('langOption_zh')));
      await tester.pumpAndSettle();

      expect(find.text('语言设置'), findsWidgets);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('appLocale'), 'zh');
    },
  );
}
