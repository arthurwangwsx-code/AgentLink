import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/terminal_controller.dart';
import 'package:agent_chat_flutter/ui/terminal/terminal_page.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'narrow cross-host strip scrolls independently and long press does not create',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(320, 690));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final conn = ConnectionController();
      final ctrl = WorkspaceTerminalController(connection: conn);
      addTearDown(conn.dispose);
      addTearDown(ctrl.dispose);
      for (var i = 0; i < 10; i++) {
        final t = await ctrl.createTab(
          scopeKey: 's$i',
          hostKey: 'h${i % 3}',
          cwd: '/',
        );
        t!
          ..status = TerminalTabStatus.connected
          ..title = 'test$i';
      }
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TerminalPage(
            controller: ctrl,
            scopeKey: 's0',
            hostKey: 'h0',
            cwd: '/',
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump();
      }

      await settle();
      final add = find.byKey(const Key('terminalAddTab'));
      final position = tester.getCenter(add);
      await tester.drag(
        find.byKey(const Key('terminalSessionsButton')),
        const Offset(-1600, 0),
      );
      await settle();
      expect(tester.getCenter(add), position);
      await tester.tap(find.textContaining('test9'));
      await settle();
      await tester.longPress(add);
      await settle();
      expect(find.text('已有会话'), findsOneWidget);
      expect(ctrl.allTabs.length, 10);
      await tester.tapAt(const Offset(10, 20));
      await settle();
      await tester.longPress(find.byKey(const Key('terminalSettings')));
      await settle();
      expect(find.text('全部设置'), findsOneWidget);
      await tester.tap(find.text('全部设置'));
      await settle();
      await settle();
      expect(find.text('加号操作'), findsOneWidget);
      await tester.tap(find.text('当前主机新建'));
      await settle();
      await tester.tap(find.text('选择主机').last);
      await settle();
      expect(
        (await SharedPreferences.getInstance()).getString('terminal.nav.plus'),
        'pick',
      );
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await settle();
      await tester.tap(add);
      await settle();
      expect(find.text('已有会话'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
