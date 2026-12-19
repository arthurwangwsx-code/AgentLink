import 'package:flutter/material.dart';

import '../../domain/run_protocol.dart';

import '../../state/chat_controller.dart';
import '../../runtime/hub_network.dart';
import '../../runtime/hub_store.dart';
import '../settings/pages/local_controls.dart';

Future<void> showContextWindow(
  BuildContext context,
  ChatController chat,
  TextEditingController input,
  VoidCallback? usage,
) async {
  final c = chat.activeConversation;
  if (c == null) return;
  final info = chat.controlsSnapshot.context;
  final current = c.latestUsage;
  final meter = UsageMeter();
  for (final m in c.entries) {
    if (m.turnUsage != null) meter.add(m.turnUsage!);
  }
  String t(String z, String e) => localText(context, z, e);
  await chat.hub.ready();
  if (!context.mounted || chat.activeId != c.id) return;
  final last = chat.hub.list('run').where((r) => r['chat'] == c.id).firstOrNull;
  final channels = chat.local ? await chat.catalog.channels() : null;
  final window =
      info.window ??
      channels?.where((e) => e.id == c.channelId).firstOrNull?.contextWindow;
  if (!context.mounted || chat.activeId != c.id) return;
  final f = ContextSnapshot(info.used, window, info.estimated).fraction;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(
          t('上下文窗口', 'Context window'),
          style: Theme.of(sheet).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (f != null) ...[
          LinearProgressIndicator(value: f),
          const SizedBox(height: 8),
          Text(
            '${t("剩余", "Remaining")} ${((1 - f) * 100).round()}% · ${info.used} / $window tokens ${info.estimated ? t("估算", "estimate") : ""}',
          ),
        ] else
          Text(
            '${t("后端未报告完整用量", "Incomplete usage")} · ${info.used ?? "—"} / ${window ?? "—"}',
          ),
        if (f != null && f >= .7)
          Text(
            f >= .85
                ? t('建议压缩或交接至新对话', 'Compact or hand off to a new chat')
                : t('留意剩余空间', 'Monitor remaining space'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (current != null) ...[
          if (current.breakdown.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(t('上下文组成（估算）', 'Estimated breakdown')),
              children: [
                for (final e in current.breakdown.entries)
                  ListTile(
                    dense: true,
                    title: Text(
                      t(
                        const {
                              'messages': '对话',
                              'instructions': '系统指令',
                              'tools': '工具定义',
                              'references': '技能与资料',
                              'results': '工具交互',
                              'attachments': '附件',
                            }[e.key] ??
                            e.key,
                        e.key,
                      ),
                    ),
                    trailing: Text('${e.value}'),
                  ),
              ],
            ),
          if (current.totalTokens > 0)
            Text(
              '${t("本轮输入 / 输出", "Turn input / output")}  ${current.inputTokens} / ${current.outputTokens}',
            ),
          Text(
            '${t("缓存读 / 写", "Cache read / write")}  ${current.hasCache ? current.cachedTokens : "—"} / ${current.cacheWrite ?? "—"} · ${current.hitRate}',
          ),
          if (meter.requests > 0)
            Text(
              '${t("已统计轮次", "Reported turns")} ${meter.requests} · ${meter.input + meter.output} tokens · ${t("缓存命中", "Cache hit")} ${meter.snapshot().hitRate}',
            ),
        ],
        Text(t('用量取自最近一次请求，不含当前草稿。', 'Last request, excluding the draft.')),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c.agentTitle ?? 'Agent'),
          subtitle: Text(
            '${c.entries.length} ${t("条消息", "messages")} · ${c.entries.expand((m) => m.toolCalls).length} ${t("次调用", "calls")} · ${input.text.runes.length} ${t("草稿字符", "draft characters")}',
          ),
        ),
        if (chat.local && c.compact)
          Text(
            t(
              '已启用压缩：保留最近交流与较早目标摘录',
              'Compact mode keeps recent turns and earlier goals',
            ),
          ),
        if (last?['sources'] != null)
          for (final title in last!['sources'])
            ListTile(
              leading: const Icon(Icons.bookmark_outline),
              title: Text(title),
            ),
        for (final a in chat.pendingAttachments)
          ListTile(
            title: Text(a.name),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                if (chat.activeId == c.id) chat.removeAttachment(a.id);
                Navigator.pop(sheet);
              },
            ),
          ),
        if (usage != null)
          TextButton(
            onPressed: () {
              Navigator.pop(sheet);
              if (chat.activeId == c.id) usage();
            },
            child: Text(t('用量详情与压缩', 'Usage and compaction')),
          ),
        if (chat.local && !chat.running)
          TextButton(
            onPressed: () async {
              final assistant = (await chat.catalog.visible())
                  .where((a) => a.id == c.assistantId)
                  .firstOrNull;
              final channel = channels
                  ?.where((v) => v.id == c.channelId)
                  .firstOrNull;
              if (assistant == null ||
                  channel == null ||
                  c.modelId == null ||
                  !sheet.mounted) {
                return;
              }
              final summary = c.entries
                  .where((e) => e.isUser)
                  .toList()
                  .reversed
                  .take(8)
                  .toList()
                  .reversed
                  .map((m) => HubNetwork.excerpt(m.body, 200))
                  .join('\n');
              if (summary.isNotEmpty && !await confirmLocal(sheet, summary)) {
                return;
              }
              if (!sheet.mounted || chat.activeId != c.id || chat.running) {
                return;
              }
              Navigator.pop(sheet);
              input.text = chat.openLocal(
                channel,
                c.modelId!,
                assistant,
                draft: summary,
                source: c.id,
                currentDraft: input.text,
              );
            },
            child: Text(
              t('预览目标摘录并新建会话', 'New chat with reviewed goal excerpts'),
            ),
          ),
      ],
    ),
  );
}

Future<void> saveFromMessage(
  BuildContext context,
  ChatController chat,
  String text,
) async {
  final id = chat.activeId;
  final agents = await chat.catalog.visible();
  if (!context.mounted || chat.activeId != id) return;
  String t(String z, String e) => localText(context, z, e);
  var agent =
          agents
              .where((a) => a.id == chat.activeConversation?.assistantId)
              .firstOrNull
              ?.id ??
          'general',
      memory = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        scrollable: true,
        title: Text(t('保存到资料', 'Save to library')),
        content: Column(
          children: [
            DropdownButton<String>(
              value: agent,
              isExpanded: true,
              items: [
                for (final a in agents)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (v) => set(() => agent = v!),
            ),
            SwitchListTile(
              value: memory,
              title: Text(memory ? t('记忆', 'Memory') : t('知识', 'Knowledge')),
              onChanged: (v) => set(() => memory = v),
            ),
            SelectableText(text),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('保存', 'Save')),
          ),
        ],
      ),
    ),
  );
  if (ok != true || chat.activeId != id) return;
  try {
    await chat.hub.save({
      'kind': memory ? 'memory' : 'knowledge',
      'id': HubStore.uid(),
      'agent': agent,
      'title': HubNetwork.excerpt(text.trim().split('\n').first, 60),
      'text': text,
      'source': 'Chat',
      'automatic': false,
      'version': 1,
    });
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('保存失败', 'Save failed'))));
    }
    return;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(t('已保存，自动引用默认关闭', 'Saved with automatic recall off')),
      ),
    );
  }
}
