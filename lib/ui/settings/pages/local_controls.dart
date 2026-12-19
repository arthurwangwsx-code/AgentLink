import 'package:adaptive_ui/surfaces.dart';

import '../../../storage/redactor.dart';

import 'package:flutter/material.dart';

import '../../../state/chat_controller.dart';
import '../../../domain/host_profile.dart';
import '../../../runtime/local_catalog.dart';
import '../../../runtime/tool_registry.dart';
import '../../../transport/http_ws/gateway_transport.dart';

String localText(BuildContext c, String zh, String en) =>
    Localizations.localeOf(c).languageCode == 'zh' ? zh : en;
Future<bool> confirmLocal(BuildContext context, String text) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(MaterialLocalizations.of(c).okButtonLabel),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> selectContext(BuildContext context, ChatController chat) async {
  final messages = chat.entries.where((m) => m.body.isNotEmpty).toList();
  final chosen = <int>{};
  return adaptiveSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => SizedBox(
        height: MediaQuery.sizeOf(c).height * .72,
        child: Column(
          children: [
            Text(localText(c, '选择消息 · 仅生成草稿', 'Select messages · Draft only')),
            Expanded(
              child: ListView.builder(
                itemCount: messages.length,
                itemBuilder: (_, i) => CheckboxListTile(
                  value: chosen.contains(i),
                  title: Text(
                    messages[i].body,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onChanged: (v) => update(() {
                    if (v == true) {
                      chosen.add(i);
                    } else {
                      chosen.remove(i);
                    }
                  }),
                ),
              ),
            ),
            SafeArea(
              child: FilledButton(
                onPressed: chosen.isEmpty
                    ? null
                    : () => Navigator.pop(
                        c,
                        [
                          for (final i in chosen.toList()..sort())
                            '${messages[i].isUser ? "User" : "Assistant"}: ${SecretRedactor.redact(messages[i].body)}',
                        ].join('\n\n'),
                      ),
                child: Text(localText(c, '生成草稿', 'Create draft')),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> chooseLocalModel(
  BuildContext context,
  ChatController chat,
  ModelChannelProfile channel,
  Assistant assistant,
  TextEditingController? input,
  VoidCallback? clear,
) async {
  final origin = chat.activeId;
  final current = chat.activeConversation;
  String tr(String zh, String en) => localText(context, zh, en);
  final pref = await chat.catalog.preferred();
  if (!context.mounted) return;
  bool preferred = false;
  final result = await adaptiveSheet<(String, String)>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) {
      String model =
          pref.length == 3 &&
              pref.first == channel.id &&
              channel.modelIds.contains(pref[1])
          ? pref[1]
          : channel.modelIds.first;
      return StatefulBuilder(
        builder: (c, update) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text(
                '${assistant.name} · ${channel.name}',
                style: Theme.of(c).textTheme.titleLarge,
              ),
              Text(channel.baseUrl),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('设为全局默认模型', 'Global default model')),
                value: preferred,
                onChanged: (v) => update(() => preferred = v == true),
              ),
              const SizedBox(height: 12),
              DropdownButton<String>(
                isExpanded: true,
                value: model,
                items: [
                  for (final m in channel.modelIds.toSet())
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: (v) => update(() => model = v!),
              ),
              Text(
                tr(
                  '消息、附件和获准的工具结果将发送至此地址。',
                  'Messages, attachments and approved tool results go to this endpoint.',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, (model, 'new')),
                icon: const Icon(Icons.add_comment_outlined),
                label: Text(tr('新对话', 'New chat')),
              ),
              if (chat.entries.isNotEmpty && input != null)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, (model, 'draft')),
                  child: Text(tr('选择消息交给此助手', 'Hand off selected messages')),
                ),
              if (chat.local &&
                  !chat.running &&
                  current?.assistantId == assistant.id)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, (model, 'switch')),
                  child: Text(tr('切换当前会话的模型', 'Switch model in this chat')),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (result == null || !context.mounted || origin != chat.activeId) return;
  if (preferred) {
    await chat.catalog.prefer(
      channel.id,
      result.$1,
      pref.length == 3 ? pref.last : "general",
    );
  }
  if (!context.mounted || origin != chat.activeId) return;
  if (result.$2 == 'switch') {
    if (!await confirmLocal(
      context,
      tr(
        '后续请求将把本会话上下文发送到 ${channel.baseUrl}，并解除 SSH 授权。',
        'Send chat context to ${channel.baseUrl} on future turns and detach SSH?',
      ),
    )) {
      return;
    }
    if (chat.running || origin != chat.activeId) return;
    chat.configureLocal(mode: 'standard', channel: channel, model: result.$1);
  } else {
    final draft = result.$2 == 'draft'
        ? await selectContext(context, chat)
        : '';
    if (!context.mounted || draft == null || chat.activeId != origin) return;
    chat.openLocal(
      channel,
      result.$1,
      assistant,
      currentDraft: input?.text,
      draft: draft,
      source: draft.isEmpty ? null : origin,
    );
    if (input != null) {
      input.text = draft;
    } else {
      clear?.call();
    }
  }
  if (context.mounted) Navigator.of(context).popUntil((route) => route.isFirst);
}

Future<void> localTools(
  BuildContext context,
  ChatController chat, {
  HostProfile? initial,
}) async {
  final origin = chat.activeId;
  final conv = chat.activeConversation!;
  var mode = conv.modeId ?? 'standard';
  var selected = initial ?? chat.toolScope?.host;
  var modify = initial == null && (chat.toolScope?.modify ?? false);
  var cwd = initial?.defaultCwd ?? chat.toolScope?.cwd ?? '';
  var compact = conv.compact;
  if (initial != null) mode = 'standard';
  final hosts = chat.connection.savedHosts.values
      .where(
        (h) => h.fingerprint.isNotEmpty && h.transport == TransportKind.ssh,
      )
      .toList();
  if (!hosts.any((h) => h.hostKey == selected?.hostKey)) selected = null;
  String tr(String zh, String en) => localText(context, zh, en);
  await adaptiveSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (c, update) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.viewInsetsOf(c).bottom,
          ),
          children: [
            Text(
              tr('工具与权限', 'Tools & permissions'),
              style: Theme.of(c).textTheme.titleLarge,
            ),
            if (chat.running)
              FilledButton(
                onPressed: () {
                  if (chat.activeId == origin) {
                    chat.configureLocal(mode: 'plain');
                  }
                  Navigator.pop(c);
                },
                child: Text(tr('停止并撤销 SSH', 'Stop and revoke SSH')),
              )
            else ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: compact,
                title: Text(tr('精简上下文', 'Compact context')),
                subtitle: Text(
                  tr(
                    '保留最近两轮和较早问题的摘录，原历史不变',
                    'Keep two recent turns and excerpts of earlier questions',
                  ),
                ),
                onChanged: (v) => update(() => compact = v),
              ),
              const SizedBox(height: 14),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'plain', label: Text(tr('问答', 'Chat'))),
                  ButtonSegment(
                    value: 'standard',
                    label: Text(tr('标准', 'Tools')),
                  ),
                  ButtonSegment(value: 'auto', label: Text(tr('自主', 'Auto'))),
                  ButtonSegment(value: 'plan', label: Text(tr('规划', 'Plan'))),
                ],
                selected: {mode},
                onSelectionChanged: (s) => update(() => mode = s.first),
              ),
              if (mode != 'plain') ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calculate_outlined),
                  title: Text(
                    tr('管理本次会话的主机与权限', 'Host and access for this chat'),
                  ),
                ),
                DropdownButton<String>(
                  isExpanded: true,
                  key: const Key('local-host'),
                  value: selected?.hostKey ?? '',
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(tr('不使用 SSH', 'No SSH')),
                    ),
                    for (final h in hosts)
                      DropdownMenuItem(
                        value: h.hostKey,
                        child: Text('${h.displayLabel} · ${h.user}@${h.host}'),
                      ),
                  ],
                  onChanged: (v) => update(() {
                    selected = hosts.where((h) => h.hostKey == v).firstOrNull;
                    cwd = selected?.defaultCwd ?? '';
                    modify = false;
                  }),
                ),
                if (hosts.isEmpty)
                  Text(
                    tr(
                      '请先在设置中添加并验证 SSH 主机。',
                      'Add and verify a host in Settings first.',
                    ),
                  ),
                if (selected != null) ...[
                  TextFormField(
                    key: ValueKey(selected!.hostKey),
                    initialValue: cwd,
                    decoration: InputDecoration(
                      labelText: tr('工作区绝对路径', 'Absolute workspace path'),
                    ),
                    onChanged: (s) => update(() => cwd = s.trim()),
                  ),
                  if (mode == 'standard' || mode == 'auto')
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('允许申请写入和执行命令', 'Allow write and command requests'),
                      ),
                      key: const Key('local-modify'),
                      value: modify,
                      onChanged: (v) => update(() => modify = v),
                    ),
                  Text(
                    tr(
                      '授权后可自动读取目录及文本并发送给 ${conv.hostLabel}。每次写入或命令均需批准。命令拥有 SSH 账户权限，不受工作目录限制。',
                      'Reads and file listings go to ${conv.hostLabel}. Writes and commands require individual approval. Commands have full SSH account access.',
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed:
                    mode != 'plain' &&
                        selected != null &&
                        (!cwd.startsWith('/') ||
                            cwd == '/' ||
                            cwd.contains('..') ||
                            cwd.contains('\n'))
                    ? null
                    : () {
                        if (chat.activeId == origin && !chat.running) {
                          conv.compact = compact;
                          chat.configureLocal(
                            mode: mode,
                            scope: selected == null
                                ? null
                                : ToolScope(
                                    selected!,
                                    cwd,
                                    modify,
                                    additional:
                                        chat.toolScope?.additional
                                            .where(
                                              (s) =>
                                                  s.host.hostKey !=
                                                  selected!.hostKey,
                                            )
                                            .toList() ??
                                        const [],
                                  ),
                          );
                        }
                        Navigator.pop(c);
                      },
                key: const Key('local-apply'),
                child: Text(tr('应用到当前会话', 'Apply to this chat')),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

Future<void> quickModel(
  BuildContext context,
  ChatController chat,
  VoidCallback manage,
) async {
  final origin = chat.activeId;
  final choices = await chat.catalog.choices();
  if (!context.mounted || origin != chat.activeId) return;
  if (choices.isEmpty) {
    manage();
    return;
  }
  final current = chat.activeConversation;
  final selection = await adaptiveSheet<int>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text(localText(c, '管理模型渠道', 'Manage channels')),
            onTap: () => Navigator.pop(c, -1),
          ),
          for (final (index, choice) in choices.indexed)
            ListTile(
              title: Text(choice.$2),
              subtitle: Text(choice.$1.name),
              selected:
                  choice.$1.id == current?.channelId &&
                  choice.$2 == current?.modelId,
              onTap: chat.running ? null : () => Navigator.pop(c, index),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted || selection == null || origin != chat.activeId) return;
  if (selection < 0) {
    manage();
    return;
  }
  final (channel, model) = choices[selection];
  if (channel.id == current?.channelId && model == current?.modelId) return;
  if (!await confirmLocal(
    context,
    localText(
      context,
      '将当前会话上下文发送到 ${channel.baseUrl} 的 $model？切换后需重新授权 SSH。',
      'Send this conversation to $model at ${channel.baseUrl}? SSH authorization will be cleared.',
    ),
  )) {
    return;
  }
  if (!context.mounted || chat.running || origin != chat.activeId) return;
  chat.configureLocal(
    mode: current?.modeId ?? 'standard',
    channel: channel,
    model: model,
  );
}
