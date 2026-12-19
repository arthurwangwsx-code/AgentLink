import 'package:flutter/material.dart';

import '../../../runtime/local_catalog.dart';
import '../../../state/chat_controller.dart';
import 'local_controls.dart';
import 'model_channels_page.dart';

Future<void> startAssistant(
  BuildContext context,
  ChatController chat,
  Assistant a,
  TextEditingController? input, {
  bool handoff = false,
  VoidCallback? clear,
}) async {
  final origin = chat.activeId;
  final target = await chat.catalog.resolve(a);
  if (!context.mounted || chat.activeId != origin) return;
  if (target == null) {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ModelChannelsPage(
          connection: chat.connection,
          chat: chat,
          input: input,
          clearInput: clear,
          assistantId: a.id,
        ),
      ),
    );
    return;
  }
  final draft = handoff ? await selectContext(context, chat) : '';
  if (!context.mounted || draft == null || origin != chat.activeId) return;
  chat.openLocal(
    target.$1,
    target.$2,
    a.localized(Localizations.localeOf(context).languageCode == 'zh'),
    currentDraft: input?.text,
    draft: draft,
    source: handoff ? origin : null,
  );
  if (input != null) {
    input.text = draft;
  } else {
    clear?.call();
  }
  Navigator.popUntil(context, (r) => r.isFirst);
}

class AssistantPage extends StatefulWidget {
  final ChatController chat;
  final TextEditingController? input;
  final VoidCallback? clear;
  final VoidCallback? remote;
  const AssistantPage(
    this.chat, {
    super.key,
    this.input,
    this.clear,
    this.remote,
  });
  @override
  State<AssistantPage> createState() => _Assistants();
}

class _Assistants extends State<AssistantPage> {
  LocalCatalog get catalog => widget.chat.catalog;
  String t(String zh, String en) => localText(context, zh, en);
  List<Assistant> agents = [];
  String preferred = 'general';
  final subtitles = <String, String>{};
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final pref = await catalog.preferred();
    final list = await catalog.visible();
    for (final a in list) {
      final m = await catalog.resolve(a);
      if (!mounted) return;
      subtitles[a.id] = [
        if (a.binding == null) t('跟随全局', 'Global'),
        m == null ? t('待配置', 'Setup required') : '${m.$1.name} · ${m.$2}',
      ].join(' · ');
    }
    if (mounted) {
      setState(() {
        agents = list;
        preferred = pref.length == 3 ? pref.last : 'general';
      });
    }
  }

  Future<void> edit([Assistant? old, bool copy = false]) async {
    final choices = await catalog.choices();
    if (!mounted) return;
    var name = old?.name ?? '',
        mode = old?.mode ?? 'standard',
        prompt = old?.prompt ?? '';
    if (copy) name += ' 2';
    var binding = old?.binding;
    final templates = {
      t('空白', 'Blank'): '',
      t('通用', 'General'): LocalCatalog.defaults.first.prompt,
      t('编程', 'Coding'): LocalCatalog.defaults[1].prompt,
      t('运维', 'Operations'): LocalCatalog.defaults[2].prompt,
      t('写作', 'Writing'): 'Help write and edit for the intended audience.',
      t('翻译', 'Translation'):
          'Translate accurately, preserving tone and formatting.',
    };
    String? template, error;
    final id = old == null || copy
        ? 'a${DateTime.now().microsecondsSinceEpoch}'
        : old.id;
    final item = await Navigator.push<Assistant>(
      context,
      MaterialPageRoute(
        builder: (c) => StatefulBuilder(
          builder: (c, update) => Scaffold(
            appBar: AppBar(
              actions: [
                TextButton(
                  key: const Key('assistant-save'),
                  onPressed: () {
                    if (name.trim().isEmpty ||
                        agents.any(
                          (a) =>
                              a.id != id &&
                              a
                                      .localized(
                                        Localizations.localeOf(c)
                                                .languageCode ==
                                            'zh',
                                      )
                                      .name ==
                                  name.trim(),
                        )) {
                      update(() => error = t('请输入唯一名称', 'Enter a unique name'));
                      return;
                    }
                    Navigator.pop(
                      c,
                      Assistant(
                        id,
                        name.trim(),
                        prompt,
                        binding: binding,
                        mode: mode,
                        pinned: !copy && old?.pinned == true,
                      ),
                    );
                  },
                  child: Text(t('保存', 'Save')),
                ),
              ],
              title: Text(
                old == null || copy
                    ? t('创建 Agent', 'Create Agent')
                    : t('编辑 Agent', 'Edit Agent'),
              ),
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  TextFormField(
                    key: const Key('assistant-name'),
                    initialValue: name,
                    decoration: InputDecoration(
                      labelText: t('名称', 'Name'),
                      errorText: error,
                    ),
                    onChanged: (v) => name = v,
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    decoration: InputDecoration(
                      labelText: t(
                        '提示词模板 · 仅替换系统指令',
                        'Template · replaces instructions only',
                      ),
                    ),
                    items: [
                      for (final k in templates.keys)
                        DropdownMenuItem(value: k, child: Text(k)),
                    ],
                    onChanged: (k) => update(() {
                      template = k;
                      prompt = templates[k]!;
                    }),
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    key: ValueKey(template),
                    initialValue: prompt,
                    minLines: 4,
                    maxLines: 10,
                    decoration: InputDecoration(
                      labelText: t('系统指令', 'Instructions'),
                    ),
                    onChanged: (v) => prompt = v,
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<(String, String)>(
                    isExpanded: true,
                    initialValue: binding ?? ('', ''),
                    decoration: InputDecoration(
                      labelText: t('新对话模型', 'Model for new chats'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: ('', ''),
                        child: Text(t('跟随全局模型', 'Use global model')),
                      ),
                      if (binding != null &&
                          !choices.any((v) => (v.$1.id, v.$2) == binding))
                        DropdownMenuItem(
                          value: binding,
                          child: Text(t('模型不可用', 'Unavailable')),
                        ),
                      for (final v in choices)
                        DropdownMenuItem(
                          value: (v.$1.id, v.$2),
                          child: Text('${v.$1.name} · ${v.$2}'),
                        ),
                    ],
                    onChanged: (v) => binding = v?.$1 == '' ? null : v,
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    initialValue: mode,
                    decoration: InputDecoration(
                      labelText: t(
                        '默认模式 · SSH 仍须单独授权',
                        'Mode · SSH requires separate approval',
                      ),
                    ),
                    items: [
                      for (final e in {
                        'standard': t('标准', 'Standard'),
                        'auto': t('自主执行', 'Autonomous'),
                        'plan': t('计划', 'Plan'),
                        'plain': t('纯聊天', 'Chat only'),
                      }.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => mode = v!,
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (item != null) {
      await catalog.updateAssistant(item);
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('Agent 管理', 'Manage Agents'))),
    body: SafeArea(
      child: ListView(
        children: [
          ListTile(
            key: const Key('assistant-create'),
            leading: const Icon(Icons.person_add_alt),
            title: Text(t('创建 Agent', 'Create Agent')),
            onTap: edit,
          ),
          for (final a in agents)
            ListTile(
              leading: Icon(
                a.pinned ? Icons.push_pin : Icons.auto_awesome_outlined,
              ),
              title: Text(
                a
                        .localized(
                          Localizations.localeOf(context).languageCode == 'zh',
                        )
                        .name +
                    (preferred == a.id ? t(' · 默认', ' · Default') : ''),
              ),
              subtitle: Text(subtitles[a.id] ?? ''),
              onTap: () => startAssistant(
                context,
                widget.chat,
                a,
                widget.input,
                clear: widget.clear,
              ),
              trailing: PopupMenuButton<String>(
                itemBuilder: (_) => [
                  for (final e in {
                    if (!LocalCatalog.defaults.contains(a))
                      'edit': t('编辑', 'Edit'),
                    'copy': t('复制', 'Copy'),
                    'default': t('设为默认', 'Set default'),
                    if (!LocalCatalog.defaults.contains(a)) ...{
                      'pin': a.pinned ? t('取消置顶', 'Unpin') : t('置顶', 'Pin'),
                      'delete': t('删除', 'Delete'),
                    },
                  }.entries)
                    PopupMenuItem(value: e.key, child: Text(e.value)),
                ],
                onSelected: (v) async {
                  if (v == 'edit' || v == 'copy') return edit(a, v == 'copy');
                  if (v == 'default') {
                    final p = await catalog.preferred();
                    await catalog.prefer(
                      p.length == 3 ? p.first : '',
                      p.length == 3 ? p[1] : '',
                      a.id,
                    );
                  }
                  if (v == 'pin') await catalog.updateAssistant(a.pin());
                  if (v == 'delete' &&
                      context.mounted &&
                      await confirmLocal(
                        context,
                        t(
                          '历史将保留，继续使用时需选择其他助手。',
                          'History stays. Choose another agent to continue.',
                        ),
                      )) {
                    await catalog.updateAssistant(a, remove: true);
                  }
                  await load();
                },
              ),
            ),
          const Divider(),
          if (widget.remote != null)
            ListTile(
              leading: const Icon(Icons.computer),
              title: Text(t('管理远程 Agent', 'Manage remote Agents')),
              subtitle: Text(
                '${widget.chat.connection.candidates.length} Agent',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.remote,
            ),
        ],
      ),
    ),
  );
}
