import 'package:agent_chat_flutter/ui/terminal/terminal_keys.dart';
import 'package:agent_chat_flutter/state/session_terminal.dart';

import 'dart:async';

import 'package:agent_chat_flutter/ui/terminal/input/command_context.dart';
import 'package:agent_chat_flutter/ui/terminal/input/terminal_input.dart';
import 'package:agent_chat_flutter/ui/terminal/input/input_options.dart';
import 'package:agent_chat_flutter/ui/terminal/terminal_page.dart';
import 'package:agent_chat_flutter/state/terminal_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:xterm/xterm.dart";

void exercise() {
  test('realistic long zsh prompt and OSC shell boundaries', () {
    final t = SessionTerminal()
      ..write('\x1b]133;B\x07~/project/universal/agent-chat-flutter % ');
    final c = CommandContext()..type(t, 'git');
    t.write('git');
    expect(c.echo(t), 'git');
    t.write('\x1b]133;C\x07\r\nfake % ');
    c.reset();
    c.type(t, 'git');
    t.write('git');
    expect(c.echo(t), null);
  });

  testWidgets(
    'IME commit, delete, duplicate actions, consecutive presses and stale clients',
    (t) async {
      final bytes = <String>[];
      final b = TerminalImeBridge(
        bytes.add,
        (k) => bytes.add(k.name),
        (_) {},
        () {},
      );
      void edit(String s, [bool pending = false]) => b.updateEditingValue(
        TextEditingValue(
          text: '  $s',
          composing: pending
              ? TextRange(start: 2, end: s.length + 2)
              : TextRange.empty,
        ),
      );
      edit('ni', true);
      edit('n', true);
      edit('你');
      b.performAction(TextInputAction.done);
      expect(bytes, ['你']);
      await t.pump();
      b.updateEditingValue(const TextEditingValue(text: ' '));
      b.updateEditingValue(const TextEditingValue(text: ' '));
      edit('\n');
      b.performAction(TextInputAction.newline);
      b.performAction(TextInputAction.done);
      b.close();
      edit('stale');
      expect(bytes, ['你', 'backspace', 'backspace', 'enter', 'enter']);
    },
  );
  test('host preferences and byte mapping', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final a = InputOptions(p, 'a'), b = InputOptions(p, 'b');
    await p.setBool('${a.prefix}custom', true);
    for (final e in {'CR': '\r', 'LF': '\n', 'CRLF': '\r\n'}.entries) {
      await p.setString('${a.scope}enter', e.key);
      expect(a.encode(TerminalKey.enter), e.value);
    }
    for (final e in {'BS': '\x08', 'DEL': '\x7f'}.entries) {
      await p.setString('${a.scope}back', e.key);
      expect(a.encode(TerminalKey.backspace), e.value);
    }
    expect(b.encode(TerminalKey.backspace), null);
    expect(a.encode(TerminalKey.delete), null);
  });
  test('matching echo only, alt buffer, safe paths and local P95', () {
    final term = SessionTerminal()
      ..write('\x1b]7;file://demo/tmp/project\x07user % ');
    expect(term.directory, '/tmp/project');
    final c = CommandContext()..type(term, 'git');
    expect(c.echo(term), null);
    term.write('git');
    expect(c.echo(term), 'git');
    term.write('\x1b[D');
    expect(c.echo(term), null);
    term.write('\x1b[?1049h\$ ');
    c.type(term, 'git');
    term.write('git');
    expect(c.echo(term), null);
    expect(escapeName("a b'c"), r"a\ b\'c");
    expect(
      suggestions('git', ['git token=secret', 'git log\nid']),
      isNot(contains('git log\nid')),
    );
    final samples = List.generate(1000, (i) => 'git log -$i');
    final times = <int>[];
    for (var i = 0; i < 100; i++) {
      final clock = Stopwatch()..start();
      expect(suggestions('git s', samples), contains('git status'));
      times.add(clock.elapsedMicroseconds);
    }
    times.sort();
    debugPrint('1000 entries P95 us = ${times[94]}');
    expect(times[94], lessThan(50000));
  });
  testWidgets('paths cancel stale and timed out results', (t) async {
    final lookup = PathLookup();
    final pending = Completer<List<String>>();
    var names = <String>[];
    lookup.query('/a', 'cd ', (_) => pending.future, (v) => names = v);
    await t.pump(const Duration(milliseconds: 160));
    lookup.cancel();
    pending.complete(['wrong']);
    await t.pump();
    expect(names, isEmpty);
    lookup.query(
      '/b',
      'cd ',
      (_) async => ['ok dir', '-bad', '..'],
      (v) => names = v,
    );
    await t.pump(const Duration(milliseconds: 160));
    await t.pump();
    expect(names, [r'cd ok\ dir']);
    lookup.query(
      '/c',
      'cd ',
      (_) => Completer<List<String>>().future,
      (v) => names = v,
    );
    await t.pump(const Duration(seconds: 1));
    expect(names, isEmpty);
  });
  testWidgets(
    'terminal IME end to end through Flutter client and prompt echo',
    (t) async {
      if (!t.testTextInput.isRegistered) {
        t.testTextInput.register();
        addTearDown(t.testTextInput.unregister);
      }
      SharedPreferences.setMockInitialValues({'touch.layout': '专业'});
      final conn = ConnectionController();
      final ctrl = WorkspaceTerminalController(connection: conn);
      addTearDown(conn.dispose);
      addTearDown(ctrl.dispose);
      final tab = (await ctrl.ensureTab(
        scopeKey: 'demo',
        cwd: '/',
        hostKey: 'demo',
      ))!;
      tab.status = TerminalTabStatus.connected;
      final out = <String>[];
      tab.terminal
        ..onOutput = out.add
        ..write('demo % ');
      await t.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TerminalPage(
            controller: ctrl,
            scopeKey: 'demo',
            cwd: '/',
            hostKey: 'demo',
          ),
        ),
      );
      Future<void> frame() async {
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        await t.pump();
      }

      await frame();
      await t.tap(find.byType(TerminalView));
      await frame();
      expect(t.testTextInput.hasAnyClients, true);
      t.testTextInput.updateEditingValue(const TextEditingValue(text: '  git'));
      await frame();
      expect(out, ['git']);
      expect(find.text('git status'), findsNothing);
      tab.terminal.write('git');
      await frame();
      expect(find.text('git status'), findsOneWidget);
      await t.tap(find.text('git status'));
      await frame();
      expect(out, ['git', ' status']);
      t.testTextInput.updateEditingValue(const TextEditingValue(text: ' '));
      await frame();
      expect(out.last, '\x7f');
      await t.testTextInput.receiveAction(TextInputAction.newline);
      await frame();
      expect(out.last, '\r');
      await t.tap(find.byTooltip('退格'));
      await frame();
      expect(out.last, '\x7f');
      tab.terminal.write('\r\nuser % ');
      t.testTextInput.updateEditingValue(const TextEditingValue(text: '  git'));
      await frame();
      tab.terminal.write('git');
      await frame();
      await t.tap(find.text('点击补齐，不执行'));
      await frame();
      tab.terminal.keyInput(TerminalKey.arrowDown);
      tab.terminal.keyInput(TerminalKey.enter);
      expect(out.last, ' diff');
      await frame();
      tab.terminal.keyInput(TerminalKey.enter);
      expect(out.last, '\r');
      await t.tap(find.byType(PopupMenuButton<String>));
      await frame();
      await frame();
      await t.tap(find.text('输入与补全'));
      await frame();
      await frame();
      await t.tap(find.text('增强输入法兼容'));
      await frame();
      expect(
        (await SharedPreferences.getInstance()).getString('ime.v1.all.bridge'),
        'off',
      );
      Navigator.of(t.element(find.byType(InputSettings))).pop();
      await frame();
      await frame();
      expect(
        t.widget<TerminalView>(find.byType(TerminalView)).hardwareKeyboardOnly,
        false,
      );
      expect(ctrl.activeTabForScope('demo'), same(tab));
      await t.pumpWidget(const SizedBox());
    },
  );
}

void main() {
  exercise();
  testWidgets('320pt toolbar, held delete stops on release', (t) async {
    final output = <String>[];
    final terminal = SessionTerminal()..onOutput = output.add;
    final modifiers = TerminalModifiers();
    addTearDown(modifiers.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: TerminalExtraKeysBar(
              terminal: terminal,
              modifiers: modifiers,
              onSendRaw: output.add,
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Enter'));
    expect(output.last, '\r');
    final g = await t.startGesture(
      t.getCenter(find.byIcon(Icons.backspace_outlined)),
    );
    await t.pump(const Duration(milliseconds: 850));
    await g.up();
    expect(output.length, greaterThan(2));
    final count = output.length;
    await t.pump(const Duration(milliseconds: 500));
    expect(output.length, count);
  });

  testWidgets('xterm 4 baseline: action-only newline and empty deletion', (
    t,
  ) async {
    final output = <String>[];
    final term = Terminal()..onOutput = output.add;
    await t.pumpWidget(MaterialApp(home: TerminalView(term, autofocus: true)));
    await t.pump();
    t.testTextInput.updateEditingValue(TextEditingValue.empty);
    await t.testTextInput.receiveAction(TextInputAction.newline);
    await t.pump();
    expect(output.join(), '');
  });
}
