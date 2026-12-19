part of 'tool_hub.dart';

extension _Materials on _Hub {
  Future<void> createItem(String kind) async {
    final owner = agent;
    final title = await prompt(tr('标题', 'Title'));
    if (title == null || title.trim().isEmpty || !mounted) return;
    final text = await prompt(title);
    if (text == null || text.trim().isEmpty || !mounted) return;
    final use = await ask(
      tr('允许自动使用？', 'Allow automatic use?'),
      tr(
        '允许当前助手发送相关片段给其模型。取消则仅保存，使用前询问。',
        'Send relevant excerpts to this agent’s model. Cancel to save with preview required.',
      ),
    );
    await store.save({
      'id': HubStore.uid(),
      'kind': kind,
      'title': title,
      'text': text,
      'source': 'Manual',
      'version': 1,
      'automatic': use,
      'agent': owner,
    });
  }

  Widget flows(ToolRegistry r) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      selector(),
      FilledButton.tonalIcon(
        onPressed: () => guard(() => editor(r)),
        icon: const Icon(Icons.add),
        label: Text(tr('创建组合流程', 'Create workflow')),
      ),
      if (!store.list('tool').any((e) => e['type'] == 'flow'))
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr(
              '例如，先阅读网页，再将上一步输出保存成文档。每一步都会检查权限。',
              'Try reading a page and saving the output as a document. Each step checks access.',
            ),
          ),
        ),
      for (final row in store.list('tool'))
        if (row['type'] == 'flow') tile(r, row['id']),
    ],
  );
  Widget actions(Json item) {
    final scope = chat.toolScope;
    Future<void> change(Json fields) async {
      if (!identical(item, store.get(item['id']))) return;
      await store.save({
        ...item,
        ...fields,
        'version': (item['version'] ?? 1) + 1,
      });
    }

    return Column(
      children: [
        SwitchListTile(
          title: Text(tr('参与检索', 'Include in search')),
          value: item['disabled'] != true,
          onChanged: (v) => guard(() => change({'disabled': !v})),
        ),
        SwitchListTile(
          title: Text(tr('允许当前助手自动引用', 'Allow automatic recall')),
          subtitle: Text(
            tr('匹配片段会随对话发给模型', 'Matching excerpts go to the model'),
          ),
          value: item['automatic'] == true,
          onChanged: (v) => guard(() => change({'automatic': v})),
        ),
        if (item['kind'] == 'memory')
          SwitchListTile(
            title: Text(tr('固定到每轮上下文', 'Pin to context')),
            value: item['pinned'] == true,
            onChanged: item['automatic'] == true
                ? (v) => guard(() => change({'pinned': v}))
                : null,
          ),
        if (scope != null || item['project'] != null)
          SwitchListTile(
            title: Text(tr('限定工作区', 'Limit to workspace')),
            subtitle: Text(item['project'] ?? scope!.cwd),
            value: item['project'] != null,
            onChanged: (v) => guard(
              () => change({'project': v ? scope!.id : null, 'grants': []}),
            ),
          ),
        if (item['project'] == null)
          for (final a in agents)
            if (a.id != agent)
              CheckboxListTile(
                title: Text('${tr("可申请引用", "May request")} · ${a.name}'),
                value: (item['grants'] as List? ?? []).contains(a.id),
                onChanged: (v) => guard(() async {
                  final grants = Set<String>.from(item['grants'] ?? []);
                  if (v == true) {
                    grants.add(a.id);
                  } else {
                    grants.remove(a.id);
                  }
                  await change({'grants': grants.toList()});
                }),
              ),
      ],
    );
  }

  Widget libraryHeader() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: tr('搜索资料、记忆、文档', 'Search library'),
        ),
        onChanged: (s) => updateLibrary(s),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final k in ['knowledge', 'memory'])
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: Text(
                k == 'knowledge' ? tr('新建知识', 'Note') : tr('添加记忆', 'Memory'),
              ),
              onPressed: () => guard(() => createItem(k)),
            ),
        ],
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.history),
        title: Text(tr('搜索全部对话', 'Search all conversations')),
        subtitle: Text(
          tr('选择历史片段，保存记忆或引用', 'Save memories or select excerpts'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => guard(() async {
          final text = await Navigator.push<String>(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  HistoryPicker(chat, owner: agent, initial: libraryQuery),
            ),
          );
          if (text != null && mounted) {
            if (widget.composer != null) {
              insertDraft(text);
            } else {
              await showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  scrollable: true,
                  content: SelectableText(text),
                ),
              );
            }
          }
        }),
      ),
    ],
  );
}
