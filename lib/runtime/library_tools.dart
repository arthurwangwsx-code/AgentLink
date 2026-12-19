part of 'tool_registry.dart';

extension LibraryTools on ToolRegistry {
  String? get projectId => scope?.id;
  Future<String> recall(String name, Json args, Approve ask) async {
    final db = hub!;
    final query = args['query'] as String? ?? '';
    final kind = name.startsWith('memory_')
        ? 'memory'
        : name.startsWith('document_')
        ? 'artifact'
        : null;
    if (name.endsWith('_search') || name == 'knowledge_list') {
      final items = Recall.find(
        db,
        agent,
        query,
        kind: kind,
        project: projectId,
      ).take(6).toList();
      final previews = [for (final e in items) Recall.preview(e, query)];
      if (items.any((e) => e['agent'] != agent || e['automatic'] != true)) {
        if (!await ask('资料 → 当前模型 · Send excerpts', jsonEncode(previews))) {
          return 'Denied';
        }
        check();
        if (items.any((e) => !identical(db.get(e['id']), e))) {
          throw const ModelFailure('Changed');
        }
      }
      return jsonEncode(previews);
    }
    final old = db.get(args['id']);
    if (old == null ||
        old['agent'] != agent ||
        !Recall.kinds.contains(old['kind']) ||
        kind != null && old['kind'] != kind ||
        old['disabled'] == true ||
        old['project'] != null && old['project'] != projectId) {
      throw const FormatException();
    }
    final read = name.endsWith('_read') || name.endsWith('_get');
    final details = read
        ? Recall.excerpt(old['text'], '', 10000)
        : '${old["title"]}\n${old["text"]}\n→ ${args["text"] ?? "删除 / Delete"}';
    if (!(read && old['automatic'] == true) && !await ask(name, details)) {
      return 'Denied';
    }
    check();
    if (!identical(db.get(old['id']), old) || !enabled(name)) {
      throw const ModelFailure('Changed');
    }
    if (read) return details;
    if (name == 'memory_delete') {
      db.remove(old['id']);
      return 'Deleted';
    }
    await db.save({
      ...old,
      'text': args['text'],
      'automatic': false,
      'version': (old['version'] ?? 1) + 1,
    });
    return 'Updated';
  }
}
