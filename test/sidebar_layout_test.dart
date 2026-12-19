import 'package:agent_chat_flutter/ui/theme/app_theme.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/ui/drawer/chat_drawer.dart';
import 'package:agent_chat_flutter/ui/shell/edge_drawer_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agent_chat_flutter/state/workspace_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('sidebar long titles, isolation and actions dark=$dark', (
      tester,
    ) async {
      final conn = ConnectionController();
      final chat = ChatController(connection: conn);
      SharedPreferences.setMockInitialValues({});
      final ws = WorkspaceController(connection: conn);
      addTearDown(ws.dispose);
      addTearDown(conn.dispose);
      addTearDown(chat.dispose);
      const a = HostProfile('a.invalid', 22, 'test', 'pin');
      const b = HostProfile('b.invalid', 22, 'test', 'pin');
      conn.savedHosts.addAll({a.hostKey: a, b.hostKey: b});
      final project = await ws.addOrSelectWorkspace(
        hostKey: a.hostKey,
        remotePath: '/example',
        displayName: 'AppDemo',
      );
      const title = '规划应用离开后会话恢复，验证多主机切换与 Agent 隔离及重新连接后的历史消息同步';
      chat.conversations['a'] = ConversationRecord(
        id: 'a',
        route: 'a',
        workspaceId: project.id,
        hostKey: a.hostKey,
        title: title,
        agentTitle: 'Codex 2',
        isPinned: true,
      );
      chat.conversations['b'] = ConversationRecord(
        id: 'b',
        route: 'b',
        hostKey: b.hostKey,
        title: 'Antigravity',
        agentTitle: 'Agent',
      );
      chat.activeId = 'a';
      final key = GlobalKey<EdgeDrawerScaffoldState>();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(dark ? 'zh' : 'en'),
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (ctx) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                size: Size(dark ? 320 : 402, 700),
                textScaler: TextScaler.linear(dark ? 1.4 : 1),
              ),
              child: EdgeDrawerScaffold(
                key: key,
                drawer: ChatDrawer(
                  chat: chat,
                  workspaces: ws,
                  connection: conn,
                  onClose: () {},
                  onSelectConversation: (_) {},
                  onNewChat: () {},
                  onOpenSettings: () {},
                  onOpenWorkspaces: () {},
                  onOpenQuota: () {},
                  onSelectHost: (_) => fail('filter changed host'),
                ),
                child: const Scaffold(),
              ),
            ),
          ),
        ),
      );
      key.currentState!.openDrawer();
      await tester.pumpAndSettle();
      debugPrint('SIDEBAR dark=$dark');
      await tester.pump(const Duration(milliseconds: 1300));
      final row = find.byKey(const ValueKey('conversationTitle_a'));
      expect(tester.widget<Text>(row).maxLines, 2);
      expect(tester.getSize(row).width, greaterThanOrEqualTo(dark ? 255 : 329));
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      await tester.tap(find.byKey(const Key('drawerMore')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('openFullSearch')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const Key('openFullSearch'))))
          .pop();
      await tester.pumpAndSettle();
      await tester.longPress(row);
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        title,
      );
      Navigator.of(tester.element(find.byType(SelectableText))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('AppDemo').first);
      await tester.pumpAndSettle();
      expect(find.text('Antigravity'), findsNothing);
      expect(chat.activeId, 'a');
      await tester.tap(find.text(dark ? '无工作区' : 'No workspace').last);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawerHostFilterBar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('drawerHostFilter_${b.hostKey}')));
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(find.text('Antigravity'), findsOneWidget);
      expect(chat.activeId, 'a');
      expect(conn.verifiedHost, isNull);
      final search = find.byKey(const Key('drawerSearch'));
      await tester.tap(search);
      await tester.pumpAndSettle();
      await tester.enterText(search, 'Antigravity');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('conversationTitle_b')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
