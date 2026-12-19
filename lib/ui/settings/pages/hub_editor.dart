part of 'tool_hub.dart';

extension _Editing on _Hub {
  Future<String?> prompt(
    String title, {
    bool hidden = false,
    String initial = '',
  }) async {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          obscureText: hidden,
          maxLines: hidden ? 1 : null,
          onChanged: (v) => value = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, value),
            child: Text(MaterialLocalizations.of(c).okButtonLabel),
          ),
        ],
      ),
    );
  }

  Future<void> secret(String id, String label) async {
    final value = await prompt('$label · API Key', hidden: true);
    if (value == null) return;
    if (value.trim().isEmpty) {
      await store.credentials.delete('hub:$id');
      if (id == 'search') store.remove(id);
      return;
    }
    if (!await store.credentials.save(
      'hub:$id',
      AuthCredential.password(value.trim()),
    )) {
      throw const FormatException();
    }
    if (id == 'search') await store.save({'id': id, 'kind': 'setting'});
  }

  Future<void> editor(ToolRegistry r, [Json? v]) async {
    var title = v?['name'] ?? '',
        type = v?['type'] ?? 'flow',
        template = v?['template'] ?? '',
        method = v?['method'] ?? '';
    final steps = List<Json>.from(jsonDecode(jsonEncode(v?['steps'] ?? [])));
    final names = r.catalog.keys.where(
      (n) => n != 'tool_call' && store.get(n)?['type'] != 'flow',
    );
    final id = v?['id'] ?? 'user_${HubStore.uid()}';
    var token = '', error = '', saving = false;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (c) => StatefulBuilder(
          builder: (c, update) {
            Widget field(
              String name,
              String value,
              ValueChanged<String> changed, {
              bool hidden = false,
            }) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: TextFormField(
                initialValue: value,
                decoration: InputDecoration(
                  labelText: name,
                  border: const OutlineInputBorder(),
                ),
                obscureText: hidden,
                maxLines: hidden ? 1 : null,
                onChanged: changed,
              ),
            );
            Widget step(Json item, int i) {
              final n = item['name'];
              return Card(
                key: ObjectKey(item),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('${i + 1}. ${r.label(n)}')),
                          IconButton(
                            onPressed: i == 0
                                ? null
                                : () => update(
                                    () =>
                                        steps.insert(i - 1, steps.removeAt(i)),
                                  ),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            onPressed: () => update(() => steps.removeAt(i)),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      for (final k in item['args'].keys)
                        field(k, item['args'][k], (x) => item['args'][k] = x),
                      field(
                        tr('上步结果包含才执行（可选）', 'If previous contains (optional)'),
                        item['when'] ?? '',
                        (x) => item['when'] = x,
                      ),
                    ],
                  ),
                ),
              );
            }

            return Scaffold(
              appBar: AppBar(title: Text(tr('自定义工具', 'Custom tool'))),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    field(
                      tr('名称与用途', 'Name and purpose'),
                      title,
                      (s) => title = s,
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      items: [
                        for (final t in ['flow', 'ssh', 'http', 'mcp'])
                          DropdownMenuItem(
                            value: t,
                            child: Text(
                              t == 'flow'
                                  ? tr('组合流程', 'Workflow')
                                  : t.toUpperCase(),
                            ),
                          ),
                      ],
                      onChanged: v != null
                          ? null
                          : (t) => update(() {
                              type = t;
                              method = '';
                              template = '';
                              token = '';
                            }),
                    ),
                    const SizedBox(height: 16),
                    if (type == 'flow') ...[
                      Text(
                        tr(
                          '用 {{input}} 引用输入，{{previous}} 引用上步输出。最多 20 步。',
                          'Use {{input}} or {{previous}}. Up to 20 steps.',
                        ),
                      ),
                      for (int i = 0; i < steps.length; i++) step(steps[i], i),
                      if (steps.length < 20)
                        DropdownButton<String>(
                          hint: Text(tr('添加步骤', 'Add step')),
                          isExpanded: true,
                          items: [
                            for (final n in names)
                              DropdownMenuItem(
                                value: n,
                                child: Text(
                                  '${r.label(n)} · $n',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (n) => update(
                            () => steps.add({
                              'name': n,
                              'args': {for (final k in r.catalog[n]!.$2) k: ''},
                            }),
                          ),
                        ),
                    ] else if (type == 'ssh')
                      field(
                        tr(
                          '命令 · {{input}} 自动加引号',
                          'Command · {{input}} auto-quoted',
                        ),
                        template,
                        (x) => template = x,
                      )
                    else ...[
                      field('HTTPS URL', template, (x) => template = x),
                      if (type == 'http')
                        DropdownButton<String>(
                          value: method == 'POST' ? 'POST' : 'GET',
                          items: const [
                            DropdownMenuItem(
                              value: 'GET',
                              child: Text('GET · ?q=input'),
                            ),
                            DropdownMenuItem(
                              value: 'POST',
                              child: Text('POST · JSON'),
                            ),
                          ],
                          onChanged: (s) => update(() => method = s!),
                        )
                      else
                        field(
                          tr('MCP 工具名 · 留空列出工具', 'MCP name · blank to list'),
                          method,
                          (s) => method = s,
                        ),
                      field(
                        tr(
                          'Bearer Token · 留空不变，换地址清除',
                          'Bearer token · cleared on URL change',
                        ),
                        token,
                        (s) => token = s,
                        hidden: true,
                      ),
                    ],
                    Text(
                      error,
                      style: TextStyle(color: Theme.of(c).colorScheme.error),
                    ),
                    FilledButton(
                      onPressed: saving
                          ? null
                          : () async {
                              update(() => saving = true);
                              try {
                                if (title.trim().isEmpty ||
                                    type == 'flow' && steps.isEmpty ||
                                    type != 'flow' && template.trim().isEmpty) {
                                  throw const FormatException();
                                }
                                if (type == 'http' || type == 'mcp') {
                                  HubNetwork.endpoint(template);
                                  if (type == 'http' && method == '') {
                                    method = 'GET';
                                  }
                                }
                                if (!await ask(
                                  title,
                                  type == 'flow'
                                      ? jsonEncode(steps)
                                      : '$method $template',
                                )) {
                                  return;
                                }
                                final changed =
                                    v != null && v['template'] != template;
                                final key = changed
                                    ? 'user_${HubStore.uid()}'
                                    : id;
                                if (token.isNotEmpty &&
                                    !await store.credentials.save(
                                      'hub:$key',
                                      AuthCredential.password(token),
                                    )) {
                                  throw const FormatException();
                                }
                                await store.save({
                                  'id': key,
                                  'kind': 'tool',
                                  'type': type,
                                  'name': title,
                                  'template': template,
                                  'method': method,
                                  'steps': steps,
                                });
                                if (changed) {
                                  store.remove(id);
                                  await store.credentials.delete('hub:$id');
                                }
                                if (c.mounted) Navigator.pop(c);
                              } catch (_) {
                                error = tr(
                                  '请检查名称、步骤、地址及密钥',
                                  'Check name, steps, URL and token',
                                );
                              } finally {
                                if (c.mounted) update(() => saving = false);
                              }
                            },
                      child: Text(tr('保存', 'Save')),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
