import 'package:flutter/services.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/terminal_controller.dart';
import 'package:agent_chat_flutter/ui/terminal/terminal_page.dart';
import 'package:agent_chat_flutter/ui/terminal/terminal_touch.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xterm/xterm.dart';

void main() {
  testWidgets('Codex navigation, selection and draft stay separate', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final conn = ConnectionController();
    final ctrl = WorkspaceTerminalController(connection: conn);
    addTearDown(conn.dispose);
    addTearDown(ctrl.dispose);
    final tab = (await ctrl.ensureTab(
      scopeKey: 'fixture',
      cwd: '/',
      hostKey: 'fixture',
    ))!;
    tab.status = TerminalTabStatus.connected;
    final output = <String>[];
    tab.terminal
      ..onOutput = output.add
      ..write('Folder access\r\n1. Trust and continue\r\n2. Back');
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TerminalPage(
          controller: ctrl,
          scopeKey: 'fixture',
          cwd: '/',
          hostKey: 'fixture',
        ),
      ),
    );
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump();
    }

    await settle();
    final screen = find.byType(TerminalView);
    final word = tester.getTopLeft(screen) + const Offset(18, 7);
    await tester.longPressAt(word);
    await settle();
    expect(find.text('复制'), findsOneWidget);
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    try {
      await tester.tap(find.text('复制'));
      await settle();
      expect(copied, 'Folder');
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    }
    await tester.longPressAt(word);
    await settle();
    await tester.tap(find.text('输入'));
    await settle();
    final draft = find.byKey(const Key('terminalDraft'));
    expect(tester.widget<TextField>(draft).controller!.text, 'Folder');
    await tester.enterText(draft, 'git');
    await settle();
    await tester.tap(find.text('git status'));
    await settle();
    expect(output, isEmpty);
    await tester.tap(find.text('插入'));
    await settle();
    expect(output, ['git status']);
    output.clear();
    await tester.tap(find.byTooltip('方向操作'));
    await settle();
    await tester.drag(find.byType(ArrowSurface), const Offset(0, 60));
    await settle();
    expect(output, isNotEmpty);
    expect(output, everyElement('\x1b[B'));
    await tester.tap(find.text('Enter'));
    await settle();
    expect(output.last, '\r');
    output.clear();
    await tester.tap(find.byTooltip('方向操作'));
    await settle();
    tab.terminal.write('\x1b[?1000h\x1b[?1006h');
    await tester.tapAt(word);
    await settle();
    expect(output, isEmpty);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle();
    await tester.tap(find.text('远程鼠标'));
    await settle();
    await tester.tapAt(word);
    await settle();
    expect(output.length, 2);
    expect(output.first, startsWith('\x1b['));
    output.clear();
    await tester.drag(find.byType(RemoteMouseSurface), const Offset(0, -85));
    await settle();
    expect(output, isNotEmpty);
    expect(output, everyElement(startsWith('\x1b[<65;')));
    await tester.pumpWidget(const SizedBox());
  });
  test('layout, feedback and safety preferences survive reopening', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = TouchSettings(null);
    await prefs.load();
    expect(prefs.doubleEnter, isFalse);
    prefs
      ..layout = '极简'
      ..strength = '关闭'
      ..hideStatus = false
      ..step = 36
      ..save();
    final next = TouchSettings(null);
    await next.load();
    expect(
      [next.layout, next.strength, next.hideStatus, next.step],
      ['极简', '关闭', false, 36],
    );
    prefs.dispose();
    next.dispose();
  });
}
