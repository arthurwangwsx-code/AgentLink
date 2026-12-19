import 'dart:convert';

import 'file_preferences.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/host_workspace_models.dart';

typedef Entry = RemoteFileEntry;
String tr(BuildContext c, String zh, String en) =>
    Localizations.localeOf(c).languageCode == 'zh' ? zh : en;
String size(int n) => n < 1024
    ? '$n B'
    : n < 1048576
    ? '${(n / 1024).toStringAsFixed(1)} KB'
    : '${(n / 1048576).toStringAsFixed(1)} MB';

enum Kind {
  folder(Icons.folder_rounded, Colors.blue, '文件夹', 'Folders', ''),
  image(
    Icons.image,
    Colors.teal,
    '图片',
    'Images',
    'jpg jpeg png gif bmp webp heic heif',
  ),
  markdown(Icons.article, Colors.indigo, '文档', 'Markdown', 'md markdown'),
  code(
    Icons.code,
    Colors.deepPurple,
    '代码',
    'Code',
    'dart js jsx ts tsx py swift kt java c cpp h rs go sh css html xml svg rb yaml json',
  ),
  pdf(Icons.picture_as_pdf, Colors.red, 'PDF', 'PDF', 'pdf'),
  office(
    Icons.description,
    Colors.blue,
    '办公',
    'Office',
    'doc docx ppt pptx xls xlsx rtf',
  ),
  media(
    Icons.play_circle,
    Colors.pink,
    '影音',
    'Media',
    'mov mp4 m4v mp3 aac wav m4a',
  ),
  archive(Icons.folder_zip, Colors.orange, '压缩包', 'Archives', 'zip tar gz tgz'),
  text(Icons.notes, Colors.blueGrey, '文本', 'Text', 'txt log ini conf csv tsv'),
  other(Icons.insert_drive_file_outlined, Colors.grey, '其他', 'Other', '');

  const Kind(this.icon, this.color, this.zh, this.en, this.extensions);
  final IconData icon;
  final Color color;
  final String zh, en, extensions;
  static Kind of(Entry e) => e.isDirectory
      ? folder
      : values.firstWhere(
          (k) =>
              k.extensions.isNotEmpty &&
              k.extensions.split(' ').contains(e.extension.toLowerCase()),
          orElse: () => other,
        );
}

class Catalog extends ChangeNotifier {
  Catalog(this.id);
  final String id;
  final favorites = <String, Entry>{}, recent = <String, Entry>{};
  late final Future<SharedPreferences> prefs = SharedPreferences.getInstance();
  bool closed = false;
  Future<void> load() async {
    await filePrefs.ready;
    final p = await prefs;
    if (closed) return;
    for (final (key, map) in [('stars', favorites), ('recent', recent)]) {
      for (final raw in p.getStringList('files.$id.$key') ?? <String>[]) {
        try {
          final a = jsonDecode(raw);
          map[a[0]] = Entry(
            path: a[0],
            name: a[1],
            isDirectory: a[2],
            sizeBytes: a[3],
            modifiedAtMs: a[4],
          );
        } catch (_) {}
      }
    }
    filePrefs.addListener(trimHistory);
    trimHistory();
    notifyListeners();
  }

  void trimHistory() {
    final limit = filePrefs.get('recent');
    if (recent.length <= limit) return;
    while (recent.length > limit) {
      recent.remove(recent.keys.first);
    }
    save(false);
  }

  void save(bool stars) {
    final map = stars ? favorites : recent;
    final rows = map.values
        .map(
          (e) => jsonEncode([
            e.path,
            e.name,
            e.isDirectory,
            e.sizeBytes,
            e.modifiedAtMs,
          ]),
        )
        .toList();
    prefs.then(
      (p) => p.setStringList("files.$id.${stars ? 'stars' : 'recent'}", rows),
    );
    notifyListeners();
  }

  void visit(Entry e) {
    recent.remove(e.path);
    recent[e.path] = e;
    while (recent.length > filePrefs.get('recent')) {
      recent.remove(recent.keys.first);
    }
    save(false);
  }

  void toggle(Entry e) {
    if (favorites.remove(e.path) == null) favorites[e.path] = e;
    save(true);
  }

  @override
  void dispose() {
    filePrefs.removeListener(trimHistory);
    closed = true;
    super.dispose();
  }
}
