import 'dart:convert';

import 'package:flutter/material.dart';

import '../chat/render/code_block.dart';
import '../files/catalog.dart';
import '../files/file_preferences.dart';
import '../../remote/preview_file_reader.dart';

class ReaderTools extends StatefulWidget {
  const ReaderTools({
    super.key,
    required this.file,
    required this.source,
    this.rendered,
  });
  final PreviewFile file;
  final Widget source;
  final Widget Function(String)? rendered;
  @override
  State<ReaderTools> createState() => _ReaderToolsState();
}

class _ReaderToolsState extends State<ReaderTools> {
  late bool raw = widget.rendered != null && filePrefs.flag('source');
  String? query;

  late final ext = widget.file.path.split('.').last.toLowerCase();
  late final text = widget.file.text;
  late final lines = text.split('\n');
  late final sections = splitMarkdown(lines);
  late final anchors = [for (final _ in sections) GlobalKey()];
  @override
  void initState() {
    super.initState();
    filePrefs.addListener(refresh);
  }

  void refresh() => setState(() {});
  @override
  void dispose() {
    filePrefs.removeListener(refresh);
    super.dispose();
  }

  Widget? rich(BuildContext c) {
    if (widget.rendered != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, s) in sections.indexed)
              Padding(
                key: anchors[i],
                padding: EdgeInsets.only(top: i == 0 ? 0 : 16),
                child: widget.rendered!(s.body),
              ),
          ],
        ),
      );
    }
    if (text.length > 65536) return null;
    if (ext == 'csv' || ext == 'tsv') {
      final rows = const LineSplitter()
          .convert(text)
          .take(201)
          .map((s) => s.split(ext == 'csv' ? ',' : '\t'))
          .toList();
      if (rows.isEmpty ||
          rows.first.length > 30 ||
          rows.any((r) => r.length != rows.first.length) ||
          text.contains('"') ||
          rows.length > 200) {
        return null;
      }
      return SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: Theme.of(c).dividerColor),
            children: [
              for (final row in rows)
                TableRow(
                  children: [
                    for (final value in row)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: SelectableText(value),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    if (!Kind.code.extensions.split(' ').contains(ext)) return null;
    var code = text;
    if (ext == 'json') {
      try {
        code = const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
      } on FormatException {
        return null;
      }
    }
    return SingleChildScrollView(
      child: SyntaxCodeBlockCard(
        language: ext,
        code: code,
        copyLabel: tr(c, '复制', 'Copy'),
        copiedLabel: tr(c, '已复制', 'Copied'),
        wrapLabel: tr(c, '换行', 'Wrap'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = rich(context);
    final matches = query == null
        ? <int>[]
        : [
            for (var i = 0; i < lines.length; i++)
              if (lines[i].toLowerCase().contains(query!.toLowerCase())) i,
          ];
    return Column(
      children: [
        Row(
          children: [
            if (query != null) ...[
              Expanded(
                child: TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => query = v),
                ),
              ),
              Text('${matches.length}'),
              CloseButton(onPressed: () => setState(() => query = null)),
            ] else ...[
              if (view != null)
                TextButton(
                  onPressed: () => setState(() => raw = !raw),
                  child: Text(
                    raw
                        ? tr(context, '预览', 'Preview')
                        : tr(context, '源码', 'Source'),
                  ),
                ),
              const Spacer(),
              if (!raw &&
                  widget.rendered != null &&
                  sections.any((s) => s.title != null))
                PopupMenuButton<int>(
                  tooltip: tr(context, '目录', 'Contents'),
                  icon: const Icon(Icons.toc),
                  itemBuilder: (_) => [
                    for (final (i, s) in sections.indexed)
                      if (s.title != null)
                        PopupMenuItem(
                          value: i,
                          child: Text(
                            s.title!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onSelected: (i) {
                    final target = anchors[i].currentContext;
                    if (target != null) {
                      Scrollable.ensureVisible(
                        target,
                        duration: const Duration(milliseconds: 240),
                      );
                    }
                  },
                ),
              PopupMenuButton<int>(
                tooltip: tr(context, '字号', 'Font size'),
                itemBuilder: (_) => [
                  for (final n in [85, 100, 115, 130, 150])
                    CheckedPopupMenuItem(
                      value: n,
                      checked: filePrefs.get('font') == n,
                      child: Text('$n%'),
                    ),
                ],
                onSelected: (n) => filePrefs.set('font', n),
                icon: const Icon(Icons.text_fields),
              ),
              IconButton(
                onPressed: () => setState(() => query = ''),
                icon: const Icon(Icons.search),
              ),
            ],
          ],
        ),
        Expanded(
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(
                MediaQuery.textScalerOf(context).scale(14) /
                    14 *
                    filePrefs.get('font') /
                    100,
              ),
            ),
            child: query != null
                ? ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (_, i) => ListTile(
                      leading: Text('${matches[i] + 1}'),
                      title: SelectableText(lines[matches[i]]),
                    ),
                  )
                : raw || view == null
                ? widget.source
                : view,
          ),
        ),
      ],
    );
  }
}

List<({String? title, String body})> splitMarkdown(List<String> lines) {
  final result = <({String? title, String body})>[];
  final fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');
  final heading = RegExp(r'^ {0,3}#{1,6}\s+(.+)');
  String? marker, title;
  var start = 0;
  for (final (i, line) in lines.indexed) {
    final token = fence.firstMatch(line)?.group(1);
    if (marker != null) {
      if (token != null && token.startsWith(marker) && line.trim() == token) {
        marker = null;
      }
      continue;
    }
    if (token != null) {
      marker = token;
      continue;
    }
    final label = heading.firstMatch(line)?.group(1);
    if (label == null) continue;
    // Avoid creating an unbounded number of markdown renderers for generated files.
    if (result.length >= 200) {
      return [(title: null, body: lines.join('\n'))];
    }
    if (i > start) {
      result.add((title: title, body: lines.sublist(start, i).join('\n')));
    }
    title = label;
    start = i;
  }
  result.add((title: title, body: lines.sublist(start).join('\n')));
  return result;
}
