import 'package:agent_chat_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'history is a separate full-screen route and settings offers SSH verification',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const AgentChatApp());
      await tester.tap(find.byKey(const Key('historyOpen')));
      await tester.pumpAndSettle();
      expect(find.text('Hosts & chats'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.tap(find.text('Set up SSH host'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sshVerify')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('sshTest'))).onPressed,
        isNull,
      );
    },
  );
}
