import 'package:agent_chat_flutter/ui/terminal/terminal_deck.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  testWidgets('deck sends control keys and inserts user snippets', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final output = <String>[];
    final terminal = Terminal()..onOutput = output.add;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalDeck(
            terminal: terminal,
            host: 'demo',
            send: (s) async {
              output.add(s);
            },
            brightness: (_) {},
            zoom: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('^C'));
    expect(output.single, '\x03');
    await tester.tap(find.text('Snippets'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'pwd');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pwd'));
    expect(output.last, 'pwd');
  });
}
