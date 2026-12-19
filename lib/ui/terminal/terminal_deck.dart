import 'package:adaptive_ui/adaptive_ui.dart';

import 'dart:convert';
import 'dart:math';

import '../../remote/shell_history.dart';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:xterm/xterm.dart';

class TerminalDeck extends StatefulWidget {
  const TerminalDeck({
    super.key,
    required this.terminal,
    this.feedback,
    required this.host,
    this.loadHistory,
    required this.send,
    required this.brightness,
    required this.zoom,
  });
  final Terminal terminal;
  final VoidCallback? feedback;
  final String host;
  final Future<List<String>> Function(HistorySource)? loadHistory;
  final Future<void> Function(String) send;
  final ValueChanged<Brightness?> brightness;
  final ValueChanged<double> zoom;
  @override
  State<TerminalDeck> createState() => _DeckState();
}

class _DeckState extends State<TerminalDeck> {
  int page = 0;
  String query = '';
  static const storage = FlutterSecureStorage();
  List<String> snippets = [];
  bool ready = false;
  List<String> order = [];
  Future<void> customize(List<String> labels) async {
    final draft = labels.toList();
    final result = await adaptiveSheet<List<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, refresh) => SafeArea(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, <String>[]),
                    child: Text(zh ? '恢复默认' : 'Reset'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, draft),
                    child: Text(zh ? '保存' : 'Save'),
                  ),
                ],
              ),
              Expanded(
                child: ReorderableListView(
                  onReorderItem: (from, to) => refresh(() {
                    draft.insert(to, draft.removeAt(from));
                  }),
                  children: [
                    for (final label in draft)
                      ListTile(
                        key: ValueKey(label),
                        title: Text(label),
                        trailing: const PlatformIcon(Icons.drag_handle),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      await storage.write(key: 'layout_$storageKey', value: jsonEncode(result));
      if (mounted) setState(() => order = result);
    } catch (_) {
      failure();
    }
  }

  final history = <String>[];
  String get storageKey =>
      'deck1_${base64Url.encode(utf8.encode(widget.host))}';
  bool get zh => Localizations.localeOf(context).languageCode == 'zh';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final layout = await storage.read(key: 'layout_$storageKey');
      order = (jsonDecode(layout ?? '[]') as List).cast<String>();
      final raw = await storage.read(key: storageKey);
      if (mounted) {
        setState(() {
          snippets = (jsonDecode(raw ?? '[]') as List).cast<String>();
          ready = true;
        });
      }
    } catch (_) {
      failure();
    }
  }

  void failure() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(zh ? '无法访问安全存储' : 'Secure storage unavailable')),
      );
    }
  }

  Future<void> save(List<String> values) async {
    try {
      await storage.write(key: storageKey, value: jsonEncode(values));
      if (mounted) setState(() => snippets = values);
    } catch (_) {
      failure();
    }
  }

  Future<void> fetch(HistorySource source) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('~/${source.path}'),
        content: Text(
          zh ? '读取最近 64 KiB。历史可能含隐私信息，仅在当前面板显示。' : 'Read the last 64 KiB for this panel only. May include private commands.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(zh ? '读取' : 'Read'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final result = await widget.loadHistory!(source);
      if (!mounted) return;
      setState(() {
        history
          ..clear()
          ..addAll(result);
      });
      if (result.isEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No history')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('History unavailable')));
      }
    }
  }

  Future<void> compose() async {
    String value = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(zh ? '编辑命令' : 'Compose command'),
        content: Autocomplete<String>(
          optionsBuilder: (q) => {
            ...history,
            ...snippets,
          }.where((s) => q.text.isNotEmpty && s.startsWith(q.text)).take(5),
          onSelected: (s) => value = s,
          fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
            controller: controller,
            focusNode: focus,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (s) => value = s,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, value),
            child: Text(zh ? '插入' : 'Insert'),
          ),
        ],
      ),
    );
    if (result == null || !mounted || result.trim().isEmpty) return;
    setState(() {
      history.remove(result);
      history.insert(0, result);
      if (history.length > 100) history.removeLast();
    });
    await widget.send(result);
  }

  Future<void> edit() async {
    var value = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(zh ? '新建片段' : 'New snippet'),
        content: TextField(
          autofocus: true,
          maxLines: 5,
          maxLength: 2048,
          autocorrect: false,
          onChanged: (s) => value = s,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, value),
            child: Text(zh ? '保存' : 'Save'),
          ),
        ],
      ),
    );
    if (!mounted || result == null || result.trim().isEmpty) return;
    await save([result, ...snippets.where((s) => s != result)]);
  }

  Widget keys() {
    const special = {
      '⇧Tab': TerminalKey.tab,
      'Esc': TerminalKey.escape,
      'Tab': TerminalKey.tab,
      'Home': TerminalKey.home,
      'End': TerminalKey.end,
      'PgUp': TerminalKey.pageUp,
      'PgDn': TerminalKey.pageDown,
      'Ins': TerminalKey.insert,
      'Del': TerminalKey.delete,
      '←': TerminalKey.arrowLeft,
      '↑': TerminalKey.arrowUp,
      '↓': TerminalKey.arrowDown,
      '→': TerminalKey.arrowRight,
    };
    final labels = [
      ...special.keys,
      '^C',
      '^D',
      '^Z',
      '^B',
      '^W',
      '^L',
      '^R',
      '/',
      r'\',
      '|',
      '~',
      '-',
      '=',
      ':',
      ';',
      r'$',
      '*',
      '<',
      '>',
      '(',
      ')',
      '{',
      '}',
      '[',
      ']',
      for (int i = 1; i <= 12; i++) 'F$i',
    ];
    final sorted = {...order.where(labels.contains), ...labels}.toList();
    return LayoutBuilder(
      builder: (context, box) {
        final rows = max(1, (box.maxHeight + 4) ~/ 48);
        final extent = max(44.0, (box.maxHeight + 4) / rows - 4);
        return GridView.count(
          padding: EdgeInsets.zero,
          mainAxisExtent: extent,
          crossAxisCount: max(4, box.maxWidth ~/ 48),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: [
            IconButton(
              tooltip: zh ? '自定义排序' : 'Customize',
              key: const Key('terminalCustomize'),
              onPressed: ready ? () => customize(sorted) : null,
              icon: const PlatformIcon(Icons.tune),
            ),
            for (final label in sorted)
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: .09),
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                ),
                onPressed: () {
                  widget.feedback?.call();
                  final key =
                      special[label] ??
                      (RegExp(r'^F\d+$').hasMatch(label)
                          ? TerminalKey.values.byName(label.toLowerCase())
                          : null);
                  if (key != null) {
                    widget.terminal.keyInput(key, shift: label == '⇧Tab');
                  } else {
                    widget.terminal.textInput(
                      label.startsWith('^')
                          ? String.fromCharCode(label.codeUnitAt(1) - 64)
                          : label,
                    );
                  }
                },
                child: Text(label),
              ),
          ],
        );
      },
    );
  }

  Widget commands() {
    final items = page == 1 ? snippets : history;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: ValueKey(page),
                decoration: InputDecoration(
                  prefixIcon: const PlatformIcon(Icons.search),
                  hintText: zh ? '搜索' : 'Search',
                ),
                onChanged: (v) => setState(() => query = v),
              ),
            ),
            if (page == 1)
              IconButton(
                key: const Key('snippetAdd'),
                tooltip: zh ? '添加片段' : 'Add snippet',
                onPressed: ready ? edit : null,
                icon: const PlatformIcon(Icons.add),
              ),
            if (page == 2 && widget.loadHistory != null)
              PopupMenuButton<HistorySource>(
                icon: const PlatformIcon(Icons.history),
                onSelected: fetch,
                itemBuilder: (_) => [
                  for (final source in HistorySource.values)
                    PopupMenuItem(value: source, child: Text(source.name)),
                ],
              ),
            if (page == 2)
              IconButton(
                tooltip: zh ? '编辑命令' : 'Compose command',
                onPressed: compose,
                icon: const PlatformIcon(Icons.edit_note),
              ),
            if (page == 2)
              IconButton(
                onPressed: () => setState(history.clear),
                icon: const PlatformIcon(Icons.clear_all),
              ),
          ],
        ),
        Expanded(
          child: ListView(
            children: [
              if (items.isEmpty && page == 2)
                ListTile(
                  title: Text(
                    zh
                        ? '本次面板内编辑的命令与选择过的片段'
                        : 'Commands and snippets in this panel only',
                  ),
                ),
              for (final s in items.where(
                (s) => s.toLowerCase().contains(query.toLowerCase()),
              ))
                ListTile(
                  title: Text(s, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () {
                    setState(() {
                      history.remove(s);
                      history.insert(0, s);
                    });
                    widget.send(s);
                  },
                  trailing: page == 1
                      ? IconButton(
                          icon: const PlatformIcon(Icons.remove_circle_outline),
                          onPressed: () => save([...snippets]..remove(s)),
                        )
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = zh
        ? ['按键', '片段', '最近', '外观']
        : ['Keys', 'Snippets', 'Recent', 'Style'];
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          Expanded(
            child: switch (page) {
              0 => keys(),
              3 => SingleChildScrollView(
                child: Wrap(
                  children: [
                    for (final mode in [
                      null,
                      Brightness.light,
                      Brightness.dark,
                    ])
                      TextButton(
                        onPressed: () => widget.brightness(mode),
                        child: Text(mode?.name ?? 'Auto'),
                      ),
                    for (final delta in [-1.0, 1.0])
                      IconButton(
                        onPressed: () => widget.zoom(delta),
                        icon: Icon(
                          delta < 0 ? Icons.text_decrease : Icons.text_increase,
                        ),
                      ),
                  ],
                ),
              ),
              _ => commands(),
            },
          ),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: TextButton(
                    onPressed: () => setState(() {
                      page = i;
                      query = '';
                    }),
                    child: Text(
                      labels[i],
                      style: TextStyle(
                        fontWeight: i == page
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
