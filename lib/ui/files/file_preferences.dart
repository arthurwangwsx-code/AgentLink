import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final filePrefs = FilePreferences();

class FilePreferences extends ChangeNotifier {
  static const defaults = <String, int>{
    'folders': 1,
    'size': 1,
    'date': 1,
    'ext': 1,
    'thumb': 1,
    'recent': 100,
    'font': 100,
    'lines': 1,
  };
  final values = <String, int>{};
  bool loaded = false;
  late final Future<void> ready = load();
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where(
      (k) => k.startsWith('browser.v2.'),
    )) {
      values.putIfAbsent(key.substring(11), () => prefs.getInt(key) ?? 0);
    }
    loaded = true;
    notifyListeners();
  }

  int get(String k) => values[k] ?? defaults[k] ?? 0;
  bool flag(String k) => get(k) != 0;
  Future<void> set(String k, int v) async {
    values[k] = v;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('browser.v2.$k', v);
  }

  Future<void> reset() async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    for (final k in values.keys.toList()) {
      await prefs.remove('browser.v2.$k');
    }
    values.clear();
    notifyListeners();
  }
}

Future<void> openFileSettings(BuildContext c) => Navigator.of(
  c,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => const FileSettings()));

class FileSettings extends StatelessWidget {
  const FileSettings({super.key});
  @override
  Widget build(BuildContext c) {
    unawaited(filePrefs.ready);
    String t(String a, String b) =>
        Localizations.localeOf(c).languageCode == 'zh' ? a : b;
    return Scaffold(
      appBar: AppBar(title: Text(t('文件管理器', 'File manager'))),
      body: ListenableBuilder(
        listenable: filePrefs,
        builder: (c, _) {
          Widget toggle(String k, String zh, String en) =>
              SwitchListTile.adaptive(
                title: Text(t(zh, en)),
                value: filePrefs.flag(k),
                onChanged: (v) => filePrefs.set(k, v ? 1 : 0),
              );
          Widget options(String k, String label, Map<int, String> choices) =>
              ListTile(
                title: Text(label),
                trailing: DropdownButton<int>(
                  value: filePrefs.get(k),
                  items: [
                    for (final a in choices.entries)
                      DropdownMenuItem(value: a.key, child: Text(a.value)),
                  ],
                  onChanged: (v) => filePrefs.set(k, v!),
                ),
              );
          Widget group(String name, List<Widget> rows) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
                child: Text(name, style: Theme.of(c).textTheme.titleSmall),
              ),
              Card(elevation: 0, child: Column(children: rows)),
            ],
          );
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              group(t('浏览', 'Browsing'), [
                options('view', t('布局', 'Layout'), {
                  0: t('列表', 'List'),
                  1: t('网格', 'Grid'),
                  2: t('紧凑', 'Compact'),
                }),
                options('sort', t('排序', 'Sort'), {
                  0: t('名称', 'Name'),
                  1: t('时间', 'Date'),
                  2: t('大小', 'Size'),
                  3: t('类型', 'Type'),
                }),
                toggle('desc', '降序', 'Descending'),
                toggle('folders', '文件夹优先', 'Folders first'),
                toggle('ext', '显示扩展名', 'Show extensions'),
                toggle('size', '显示大小', 'Show size'),
                toggle('date', '显示时间', 'Show dates'),
                toggle('thumb', '网格缩略图', 'Grid thumbnails'),
                toggle('hidden', '显示隐藏文件', 'Show hidden files'),
                toggle('recursive', '搜索子目录', 'Search subfolders'),
              ]),
              group(t('阅读', 'Reading'), [
                toggle('sheet', '浮层快速预览', 'Quick sheet preview'),
                toggle('source', 'Markdown 默认显示源码', 'Open Markdown as source'),
                toggle('lines', '显示行号', 'Line numbers'),
                options('font', t('字号', 'Font size'), {
                  for (final n in [85, 100, 115, 130, 150]) n: '$n%',
                }),
              ]),
              group(t('历史记录', 'History'), [
                options('recent', t('最近使用', 'Recents'), {
                  0: t('关闭', 'Off'),
                  50: '50',
                  100: '100',
                  200: '200',
                }),
              ]),
              TextButton(
                onPressed: filePrefs.reset,
                child: Text(t('恢复文件管理器默认设置', 'Reset file preferences')),
              ),
            ],
          );
        },
      ),
    );
  }
}
