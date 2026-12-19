part of 'tool_hub.dart';

extension _Skills on _Hub {
  String hint(ToolRegistry r, String n) {
    final g = r.group(n);
    return tr(
      const {
            'clock': '查看手机当前日期和时间',
            'calculate': '输入两个数字和运算符',
            'web_search': '搜索公开网页并返回来源',
            'web_read': '读取指定 HTTPS 网页',
            'history_search': '搜索手机上的会话和归档，预览后分享',
            'workspace_call': '在指定的授权目录执行 SSH 工具',
            'files_transfer': '预览后跨工作区复制文本',
            'memory_search': '检索当前助手可用的记忆',
            'knowledge_search': '查找资料、文档和记忆中的相关片段',
            'delegate': '将独立任务交给另一个助手',
            'create_document': '整理成 Markdown 或 CSV 文件',
            'list_agents': '发现本机和远端助手',
          }[n] ??
          '${g.split(" · ").first} · ${r.label(n)}',
      r.catalog[n]!.$1,
    );
  }

  void appendPrompt(String text) {
    if (origin != chat.activeId || widget.composer == null) return;
    final input = widget.composer!;
    final value = '${input.text} $text '.trimLeft();
    input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    Navigator.pop(context);
  }

  Future<void> editSkill({Json? old, bool pick = false}) async {
    final owner = agent;
    var source =
        old?['markdown'] as String? ??
        '---\nname: project-review\ndescription: ${tr("项目结构审阅", "Project review")}\n---\n';
    if (pick) {
      final f = (await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['md'],
      )).firstOrNull;
      if (f == null || !mounted) return;
      if (await f.xFile.length() > 64000) throw const FormatException();
      source = utf8.decode(await f.xFile.readAsBytes());
    }
    if (!mounted) return;
    final markdown = await prompt('SKILL.md', initial: source);
    if (markdown == null) return;
    final data = SkillLibrary.parse(markdown);
    if (store
        .list('skill')
        .any(
          (e) =>
              e['agent'] == owner &&
              e['name'] == data['name'] &&
              e['id'] != old?['id'],
        )) {
      throw ModelFailure(tr('该名称已存在', 'Name already exists'));
    }
    await store.save({
      ...?old,
      ...data,
      'id': old?['id'] ?? HubStore.uid(),
      'kind': 'skill',
      'agent': owner,
      'markdown': markdown,
      'enabled': !pick && old == null,
      'version': (old?['version'] ?? 0) + 1,
      'auto': false,
    });
  }

  Future<void> nativeSkills(ExtensionProvider p, CatalogKind kind) async {
    final entries = await p.catalog(kind);
    if (!mounted ||
        chat.activeId != origin ||
        !identical(chat.connection.activeSession, p)) {
      return;
    }
    final e = await showModalBottomSheet<ExtensionEntry>(
      context: context,
      showDragHandle: true,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          if (entries.isEmpty)
            ListTile(title: Text(tr('当前主机没有可用条目', 'No entries reported'))),
          for (final e in entries)
            ListTile(
              title: Text(e.name),
              subtitle: Text(e.description),
              onTap: widget.composer != null && e.selectable
                  ? () => Navigator.pop(c, e)
                  : null,
            ),
        ],
      ),
    );
    if (mounted && e != null && identical(chat.connection.activeSession, p)) {
      appendPrompt(e.token);
    }
  }

  Widget skills() {
    final provider = chat.local ? null : chat.connection.activeSession;
    final scope = chat.toolScope;
    final entries =
        store.list('skill').where((s) => s['agent'] == agent).toList()..sort(
          (a, b) =>
              (b['star'] == true ? 1 : 0).compareTo(a['star'] == true ? 1 : 0),
        );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (provider is ExtensionProvider)
          for (final k in (provider as ExtensionProvider).catalogs)
            ListTile(
              leading: const Icon(Icons.computer),
              title: Text(
                '${chat.controlsSnapshot.agent.label} · ${tr({'skills': '技能', 'plugins': '插件', 'apps': '连接器', 'mcp': 'MCP'}[k.name] ?? k.name, k.name)}',
              ),
              onTap: () =>
                  guard(() => nativeSkills(provider as ExtensionProvider, k)),
            ),
        Text(
          tr('手机技能', 'Phone skills'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        selector(),
        Text(
          tr(
            '技能提供执行指引，不授予权限。导入后先检查正文再启用。',
            'Skills provide guidance without granting permissions. Review imports before enabling.',
          ),
        ),
        Wrap(
          children: [
            TextButton.icon(
              onPressed: () => guard(() => editSkill()),
              icon: const Icon(Icons.add),
              label: Text(tr('创建技能', 'Create skill')),
            ),
            TextButton.icon(
              onPressed: () => guard(() => editSkill(pick: true)),
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('SKILL.md'),
            ),
          ],
        ),
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: tr('搜索技能', 'Find skills'),
          ),
          onChanged: (v) => redraw(() => skillQuery = v.toLowerCase()),
        ),
        for (final s in entries)
          if ('${s["name"]} ${s["description"]}'.toLowerCase().contains(
            skillQuery,
          ))
            skillTile(s, scope),
      ],
    );
  }

  Widget skillTile(Json s, ToolScope? scope) {
    Future<void> change(Json fields) => guard(() async {
      if (!identical(store.get(s['id']), s)) return;
      await store.save({...s, ...fields, 'version': s['version'] + 1});
    });
    final available =
        s['enabled'] == true &&
        (s['project'] == null || s['project'] == scope?.id);
    return ExpansionTile(
      key: ValueKey(s['id']),
      title: Text(s['name']),
      subtitle: Text('v${s["version"]} · ${s["description"]}'),
      leading: IconButton(
        icon: Icon(s['star'] == true ? Icons.star : Icons.star_outline),
        onPressed: () => change({'star': s['star'] != true}),
      ),
      children: [
        SelectableText(s['body']),
        SwitchListTile(
          title: Text(tr('启用技能', 'Enabled')),
          value: s['enabled'] == true,
          onChanged: (v) => change({'enabled': v}),
        ),
        SwitchListTile(
          title: Text(tr('按任务自动加载', 'Auto-load when relevant')),
          value: s['auto'] == true,
          onChanged: available ? (v) => change({'auto': v}) : null,
        ),
        if (scope != null || s['project'] != null)
          SwitchListTile(
            title: Text(tr('限定当前工作区', 'Only this workspace')),
            value: s['project'] != null,
            onChanged: (v) => change({'project': v ? scope?.id : null}),
          ),
        Wrap(
          children: [
            if (available &&
                widget.composer != null &&
                chat.activeConversation?.assistantId == agent)
              TextButton(
                onPressed: () => appendPrompt(SkillLibrary.token(s)),
                child: Text(tr('用于对话', 'Use in chat')),
              ),
            TextButton(
              onPressed: () => guard(() => editSkill(old: s)),
              child: Text(tr('编辑', 'Edit')),
            ),
            TextButton(
              onPressed: () async {
                final text = await prompt(
                  tr('参考资料（纯文本）', 'Reference text'),
                  initial: s['resources']?['reference'] ?? '',
                );
                if (text != null) {
                  await change({
                    'resources': {'reference': text},
                    'enabled': false,
                  });
                }
              },
              child: Text(tr('参考资料', 'Resources')),
            ),
            TextButton(
              onPressed: () async {
                if (await ask(tr('删除技能？', 'Delete skill?'), s['name'])) {
                  store.remove(s['id']);
                }
              },
              child: Text(tr('删除', 'Delete')),
            ),
          ],
        ),
      ],
    );
  }
}
