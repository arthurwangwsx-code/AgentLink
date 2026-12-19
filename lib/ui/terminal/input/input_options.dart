import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xterm/xterm.dart';

/// Optional page-local counters. No payloads, identifiers or persistence.
class InputCounters {
  bool enabled = false;
  int edits = 0, actions = 0, submissions = 0;
  void reset() {
    edits = 0;
    actions = 0;
    submissions = 0;
  }

  String get summary => [edits, actions, submissions].join(' / ');
}

class InputOptions {
  final SharedPreferences? store;
  final String host;
  final InputCounters? counters;
  InputOptions(this.store, this.host, [this.counters]);
  String get prefix => 'ime.v1.${base64Url.encode(utf8.encode(host))}.';
  static const global = 'ime.v1.all.';
  bool get custom => store?.getBool('${prefix}custom') ?? false;
  String get scope => custom ? prefix : global;
  String read(String name, [String fallback = 'auto']) =>
      store?.getString(scope + name) ??
      store?.getString(global + name) ??
      fallback;
  bool enabled(String name, [bool fallback = false]) =>
      read(name, fallback ? 'on' : 'off') == 'on';
  String? encode(TerminalKey key) {
    if (key == TerminalKey.backspace) {
      return const {'DEL': '\x7f', 'BS': '\x08'}[read('back')];
    }
    if (key == TerminalKey.enter) {
      return const {'CR': '\r', 'LF': '\n', 'CRLF': '\r\n'}[read('enter')];
    }
    return null;
  }
}

class InputSettings extends StatefulWidget {
  final InputOptions options;
  final VoidCallback changed;
  const InputSettings(this.options, this.changed, {super.key});
  @override
  State<InputSettings> createState() => _SettingsState();
}

class _SettingsState extends State<InputSettings> {
  int checks = 0;
  @override
  Widget build(BuildContext context) {
    final p = widget.options;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    String tr(String cn, String en) => zh ? cn : en;
    void refresh() {
      widget.changed();
      setState(() {});
    }

    Widget toggle(String key, String cn, String en, [bool fallback = false]) =>
        SwitchListTile(
          title: Text(tr(cn, en)),
          value: p.enabled(key, fallback),
          onChanged: (v) {
            p.store?.setString(p.scope + key, v ? 'on' : 'off');
            refresh();
          },
        );
    Widget choice(String key, String label, List<String> values) => ListTile(
      title: Text(label),
      subtitle: Wrap(
        spacing: 6,
        children: [
          for (final v in values)
            ChoiceChip(
              label: Text(v == 'auto' ? tr('自动', 'Auto') : v),
              selected: p.read(key, key == 'history' ? 'off' : 'auto') == v,
              onSelected: (_) {
                p.store?.setString(p.scope + key, v);
                refresh();
              },
            ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('输入与补全', 'Input & completion'))),
      body: ListView(
        children: [
          SwitchListTile(
            title: Text(tr('仅为当前主机设置', 'Customize this host')),
            subtitle: Text(tr('关闭时编辑全局默认值', 'When off, edit global defaults')),
            value: p.custom,
            onChanged: (v) {
              p.store?.setBool('${p.prefix}custom', v);
              refresh();
            },
          ),
          toggle('bridge', '增强输入法兼容', 'Enhanced keyboard input', true),
          choice('back', tr('退格', 'Backspace'), ['auto', 'DEL', 'BS']),
          choice('enter', tr('回车', 'Return'), ['auto', 'CR', 'LF', 'CRLF']),
          toggle('repeat', '长按连续退格', 'Repeat backspace', true),
          toggle('suggest', '实时命令建议', 'Live suggestions', true),
          toggle('bottom', '建议贴近键盘', 'Dock suggestions at keyboard'),
          toggle('hint', '显示补全提示', 'Show completion hint', true),
          toggle('snippets', '使用本机保存的主机片段', 'Include saved host snippets'),
          choice('history', tr('按需读取远端历史', 'Read remote history on demand'), [
            'off',
            'zsh',
            'bash',
            'fish',
          ]),
          toggle(
            'paths',
            '按 OSC 7 当前目录查询 SFTP 子目录',
            'Query SFTP folders using OSC 7',
          ),
          ListTile(
            title: Text(tr('离线自测 · $checks 次', 'Offline checks · $checks')),
            subtitle: Text(
              tr(
                '仅计数，不发送。若退格无效，请试用 BS。',
                'Counts only. Try BS if delete fails.',
              ),
            ),
          ),
          if (p.counters != null)
            SwitchListTile(
              title: Text(tr('临时输入诊断', 'Temporary IME diagnostics')),
              subtitle: Text(
                [
                  tr('编辑 / 动作 / 回车', 'Edits / actions / returns'),
                  p.counters!.summary,
                ].join('  '),
              ),
              value: p.counters!.enabled,
              onChanged: (v) => setState(() {
                p.counters!
                  ..reset()
                  ..enabled = v;
              }),
            ),
          TextField(
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() => checks++),
            onSubmitted: (_) => setState(() => checks++),
            decoration: InputDecoration(
              hintText: tr(
                '在此测试拼音、退格和回车',
                'Test typing, delete and return here',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          TextButton(
            onPressed: () {
              widget.changed();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(tr('已清除临时候选', 'Temporary suggestions cleared')),
                ),
              );
            },
            child: Text(tr('清除候选缓存', 'Clear suggestions')),
          ),
          TextButton(
            onPressed: () {
              final scope = p.scope;
              for (final k in p.store?.getKeys().toList() ?? <String>[]) {
                if (k.startsWith(scope)) p.store?.remove(k);
              }
              refresh();
            },
            child: Text(tr('恢复当前范围默认值', 'Reset this scope')),
          ),
        ],
      ),
    );
  }
}
