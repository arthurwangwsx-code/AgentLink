import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/ui/chat/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'long asynchronous history follows latest and search jumps to either match',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final connection = ConnectionController();
      final chat = ChatController(connection: connection);
      final input = TextEditingController();
      addTearDown(input.dispose);
      addTearDown(chat.dispose);
      addTearDown(connection.dispose);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ListenableBuilder(
            listenable: chat,
            builder: (_, _) => ChatPage(
              chat: chat,
              connection: connection,
              inputController: input,
              onOpenDrawer: () {},
              onOpenSettings: () {},
              onNewChat: () {},
              onConnectOrSetup: () {},
            ),
          ),
        ),
      );

      chat.conversations['one'] = ConversationRecord(
        id: 'one',
        title: 'one',
        route: 'fixture',
        entries: [
          for (var index = 0; index < 1000; index++)
            ChatMessage(true, switch (index) {
              75 => 'needle first',
              853 => 'needle second',
              999 => 'tail marker',
              _ =>
                'history $index ${List.filled(index % 7, 'variable message size').join(' ')}',
            }),
        ],
      );
      chat.activeId = 'one';
      chat.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('tail marker'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chatMore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('inChatSearchAction')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('inChatSearchInput')),
        'needle',
      );
      await tester.pumpAndSettle();
      expect(find.text('needle first'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('inChatSearchBar')),
          matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('needle second'), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('scrollToBottom')));
      await tester.pumpAndSettle();
      expect(find.text('tail marker'), findsOneWidget);

      chat.conversations['two'] = ConversationRecord(
        id: 'two',
        title: 'two',
        route: 'fixture',
        entries: [ChatMessage(true, 'new conversation')],
      );
      chat.activeId = 'two';
      chat.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('new conversation'), findsOneWidget);
      expect(find.byKey(const Key('inChatSearchBar')), findsNothing);
      expect(find.byKey(const Key('scrollToBottom')), findsNothing);
    },
  );
}
