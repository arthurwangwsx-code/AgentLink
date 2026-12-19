import 'package:flutter/material.dart';

import '../../backends/native_history.dart';
import '../../domain/agent_profile.dart';
import '../../domain/host_profile.dart';
import '../../state/chat_controller.dart';
import '../../runtime/model_provider.dart';
import '../../runtime/hub_store.dart';
import '../settings/pages/local_controls.dart';

class HistoryPicker extends StatefulWidget {
  final ChatController chat;
  final String? owner;
  final String initial;
  final ValueChanged<String>? open;
  const HistoryPicker(
    this.chat, {
    super.key,
    this.owner,
    this.open,
    this.initial = '',
  });
  @override
  State<HistoryPicker> createState() => _HistoryPickerState();
}

class _HistoryPickerState extends State<HistoryPicker> {
  ChatController get chat => widget.chat;
  late String q = widget.initial;
  String? host, agent;
  bool archived = true, loading = false;
  int days = 0;
  final selected = <String, String>{};
  List<Json> remote = [];
  String status = '';
  final sources = <String, (HostProfile, AgentProfile, RemoteEntry)>{};
  Future<void> loadBody(String key) async {
    final (h, a, e) = sources[key]!;
    if (!await confirmLocal(
          context,
          '${t("加载正文并保存到本机归档？不会接管远程任务。", "Save transcript in this app without taking over the task?")}\n${h.displayLabel} · ${a.title}\n${e.title}\n${e.cwd}',
        ) ||
        !mounted ||
        loading) {
      return;
    }
    setState(() => loading = true);
    try {
      final id = await chat.loadTranscript(
        h,
        a,
        e,
        valid: () => mounted && sources[key]?.$3.id == e.id,
      );
      if (!mounted) return;
      final c = chat.conversations[id];
      remote.removeWhere((e) => e['id'] == key);
      sources.remove(key);
      status =
          '${t("已保存到本机，可离线搜索", "Saved for offline search")} · ${c?.entries.length}';
      archived = true;
    } catch (_) {
      status = t(
        '无法保存，请检查历史读取支持、当前会话和存储状态。',
        'Check transcript support, active session and storage.',
      );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String t(String z, String e) => localText(context, z, e);
  Future<void> supplement() async {
    final conn = chat.connection;
    final targets = [
      for (final h in chat.hubHosts)
        for (final a in conn.candidatesForHost(h.hostKey))
          if (NativeHistory.providers.containsKey(a.protocol)) (h, a),
    ];
    if (targets.isEmpty) {
      setState(
        () => status = t('暂无支持历史目录的已验证主机', 'No verified history providers'),
      );
      return;
    }
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(t('仅查询远端会话目录', 'Session titles and paths only')),
          ),
          for (final (i, item) in targets.indexed)
            ListTile(
              title: Text(item.$1.displayLabel),
              subtitle: Text(item.$2.title),
              onTap: () => Navigator.pop(c, i),
            ),
        ],
      ),
    );
    if (index == null || !mounted) return;
    final (h, a) = targets[index];
    setState(() {
      loading = true;
      remote = [];
      sources.clear();
      status = '';
    });
    try {
      final provider = NativeHistory.providers[a.protocol]!;
      bool valid() =>
          mounted && conn.resolveHost(h.hostKey)?.poolKey == h.poolKey;
      if (!valid() ||
          !await conn.ensureHostConnected(h.hostKey, focus: false) ||
          !valid()) {
        throw const FormatException();
      }
      final credential = conn.credentialForMatchingPool(h);
      if (credential == null) throw const FormatException();
      String? cursor;
      final seen = <String>{};
      for (int i = 0; i < 5 && valid(); i++) {
        final page = await provider.list(
          conn.transports.resolve(h.transport),
          h,
          credential,
          conn.configuredAgent(h, a),
          cursor,
        );
        if (!valid()) throw const FormatException();
        for (final e in page.entries) {
          if (seen.add(e.id)) {
            final key = 'remote-${chat.historyScope(h, a)}-${e.id}';
            if (!e.dedicated && provider is TranscriptReader) {
              sources[key] = (h, a, e);
            }
            remote.add({
              'id': key,
              'title': e.title,
              'host': h.displayLabel,
              'hostKey': h.hostKey,
              'agent': a.title,
              'excerpt': e.cwd,
            });
          }
        }
        cursor = page.cursor;
        if (cursor == null) break;
      }
      if (mounted) {
        status =
            '${h.displayLabel} · ${remote.length} ${t("条目录，未读取正文", "titles only")}${cursor == null ? "" : " · …"}';
      }
    } catch (_) {
      if (mounted) {
        remote = [];
        status = t(
          '目录不可用，请检查连接和账号',
          'Directory unavailable. Check connection and account.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget filter(
    String label,
    Map<String, String> options,
    String? value,
    ValueChanged<String?> update,
  ) => DropdownButton<String>(
    value: options.containsKey(value) ? value : null,
    hint: Text(label),
    items: [
      DropdownMenuItem(value: null, child: Text(label)),
      for (final e in options.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: (s) => setState(() => update(s)),
  );
  @override
  Widget build(BuildContext context) {
    final list = chat.searchableConversations;
    final hits = [
      ...chat.historyHits(
        q,
        host: host,
        agent: agent,
        archived: archived,
        since: days == 0
            ? null
            : DateTime.now()
                  .subtract(Duration(days: days))
                  .millisecondsSinceEpoch,
      ),
      for (final e in remote)
        if (days == 0 &&
            (host == null || host == e['hostKey']) &&
            (agent == null || agent == e['agent']) &&
            '${e["title"]} ${e["excerpt"]}'.toLowerCase().contains(
              q.toLowerCase(),
            ))
          e,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(t('对话历史', 'Chat history'))),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextFormField(
                initialValue: q,
                onChanged: (v) => setState(() => q = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: t(
                    '搜索标题、消息、附件、工具',
                    'Search chats, attachments and tools',
                  ),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 10,
                children: [
                  filter(
                    t('全部主机', 'Hosts'),
                    {for (final h in chat.hubHosts) h.hostKey: h.displayLabel},
                    host,
                    (v) => host = v,
                  ),
                  filter(
                    'Agent',
                    {
                      for (final c in list)
                        if (c.assistantId != null || c.agentTitle != null)
                          c.assistantId ?? c.agentTitle!:
                              c.agentTitle ?? c.assistantId!,
                    },
                    agent,
                    (v) => agent = v,
                  ),
                  filter(
                    t('全部时间', 'Any time'),
                    {'7': '7d', '30': '30d', '90': '90d'},
                    days.toString(),
                    (v) => days = int.tryParse(v ?? '') ?? 0,
                  ),
                  FilterChip(
                    label: Text(t('含归档', 'Archived')),
                    selected: archived,
                    onSelected: (v) => setState(() => archived = v),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: loading ? null : supplement,
              icon: const Icon(Icons.cloud_outlined),
              label: Text(
                loading
                    ? '…'
                    : t('补搜电脑上的会话目录', 'Search computer session titles'),
              ),
            ),
            if (status.isNotEmpty) Text(status),
            Expanded(
              child: ListView.builder(
                itemCount: hits.length,
                itemBuilder: (c, i) {
                  final e = hits[i], key = '${e["id"]}:${e["index"]}';
                  final text = '${e["title"]}\n${e["excerpt"]}';
                  void toggle() => setState(() {
                    if (selected.remove(key) == null && selected.length < 10) {
                      selected[key] = text;
                    }
                  });
                  return ListTile(
                    trailing: sources.containsKey(e['id'])
                        ? IconButton(
                            icon: const Icon(
                              Icons.download_for_offline_outlined,
                            ),
                            tooltip: t('加载正文到本机', 'Save transcript offline'),
                            onPressed: loading ? null : () => loadBody(e['id']),
                          )
                        : null,
                    leading: Checkbox(
                      value: selected.containsKey(key),
                      onChanged: (_) => toggle(),
                    ),
                    title: Text(
                      e['title'],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${e["host"] ?? ""} · ${e["agent"] ?? ""}\n${e["excerpt"]}',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap:
                        widget.open == null ||
                            !chat.conversations.containsKey(e['id'])
                        ? toggle
                        : () {
                            if (e['index'] != null) {
                              chat.searchTarget = (
                                e['id'] as String,
                                e['index'] as int,
                              );
                            }
                            widget.open!(e['id']);
                          },
                  );
                },
              ),
            ),
            if (selected.isNotEmpty)
              Wrap(
                children: [
                  if (widget.open != null)
                    TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (c) => AlertDialog(
                          scrollable: true,
                          content: SelectableText(selected.values.join('\n\n')),
                          actions: [
                            CloseButton(onPressed: () => Navigator.pop(c)),
                          ],
                        ),
                      ),
                      child: Text(t('预览所选片段', 'Preview selected excerpts')),
                    ),
                  if (widget.owner != null)
                    TextButton(
                      onPressed: () async {
                        final text = selected.values.join('\n\n');
                        if (!await confirmLocal(context, text)) return;
                        await chat.hub.save({
                          'agent': widget.owner,
                          'id': HubStore.uid(),
                          'kind': 'memory',
                          'title': text.split('\n').first,
                          'text': text,
                          'source': 'History',
                          'version': 1,
                        });
                        if (context.mounted) Navigator.pop(context);
                      },
                      child: Text(t('保存为记忆', 'Save memory')),
                    ),
                  if (widget.open == null)
                    FilledButton(
                      onPressed: () async {
                        final text = selected.values.join('\n\n');
                        if (await confirmLocal(context, text) &&
                            context.mounted) {
                          Navigator.pop(context, text);
                        }
                      },
                      child: Text(t('引用到草稿', 'Add to draft')),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
