import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/host_workspace_models.dart';
import 'workspace_browser_page.dart';

import '../../state/workspace_controller.dart';
import '../../state/chat_controller.dart';
import '../../domain/chat_models.dart';
import '../files/catalog.dart';

Future<void> moveWorkspace(
  BuildContext c,
  ChatController chat,
  WorkspaceController ws,
  ConversationRecord record,
) async {
  final id = await adaptiveSheet<String>(
    context: c,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              tr(
                ctx,
                '仅更改归类，执行目录保持不变',
                'Classification only. Execution directory stays unchanged.',
              ),
            ),
            subtitle: Text(record.cwd ?? ''),
          ),
          ListTile(
            title: Text(tr(ctx, '无工作区', 'No workspace')),
            onTap: () => Navigator.pop(ctx, ''),
          ),
          for (final w in ws.workspacesForHost(record.hostKey ?? ''))
            ListTile(
              title: Text(w.effectiveTitle),
              subtitle: Text(w.remotePath),
              selected: record.workspaceId == w.id,
              onTap: () => Navigator.pop(ctx, w.id),
            ),
        ],
      ),
    ),
  );
  if (id != null) chat.classify(record.id, ws.find(record.hostKey, id));
}

class WorkspaceFilter extends StatelessWidget {
  const WorkspaceFilter({
    super.key,
    required this.workspaces,
    required this.hostKey,
    required this.chat,
    required this.selection,
    required this.onSelect,
    this.manage,
    this.start,
  });
  final WorkspaceController workspaces;
  final ChatController chat;
  final String? hostKey, selection;
  final ValueChanged<String?> onSelect;
  final VoidCallback? manage;
  final ValueChanged<WorkspaceRecord>? start;
  Future<void> actions(BuildContext c, WorkspaceRecord w) async {
    final action = await adaptiveSheet<String>(
      context: c,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(w.effectiveTitle),
              subtitle: Text(w.remotePath),
            ),
            for (final (id, icon, title) in [
              ('copy', Icons.copy, tr(c, '拷贝路径', 'Copy path')),
              ('start', Icons.edit_square, tr(c, '新建对话', 'New chat')),
              ('open', Icons.folder_open, tr(c, '打开目录', 'Browse')),
              (
                'pin',
                Icons.push_pin,
                w.isPinned ? tr(c, '取消置顶', 'Unpin') : tr(c, '置顶', 'Pin'),
              ),
              ('edit', Icons.edit, tr(c, '重命名', 'Rename')),
              (
                'remove',
                Icons.remove_circle_outline,
                tr(c, '移除工作区', 'Remove workspace'),
              ),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(title),
                onTap: () => Navigator.pop(ctx, id),
              ),
          ],
        ),
      ),
    );
    if (!c.mounted ||
        action == null ||
        workspaces.find(w.hostKey, w.id) == null) {
      return;
    }
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: w.remotePath));
      case 'start':
        start?.call(w);
      case 'open':
        await Navigator.push(
          c,
          MaterialPageRoute<void>(
            builder: (_) => WorkspaceBrowserPage(
              workspaces: workspaces,
              hostKey: w.hostKey,
              rootPath: w.remotePath,
            ),
          ),
        );
      case 'pin':
        await workspaces.togglePin(w.id);
      case 'edit':
        var value = w.effectiveTitle;
        final next = await showDialog<String>(
          context: c,
          builder: (ctx) => AlertDialog(
            title: Text(tr(c, '重命名', 'Rename')),
            content: TextFormField(
              initialValue: value,
              autofocus: true,
              onChanged: (v) => value = v,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, value.trim()),
                child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
              ),
            ],
          ),
        );
        if (next != null && next.isNotEmpty) {
          await workspaces.renameWorkspace(w.id, next);
        }
      case 'remove':
        final confirmed = await showDialog<bool>(
          context: c,
          builder: (ctx) => AlertDialog(
            title: Text(w.effectiveTitle),
            content: Text(
              tr(
                c,
                '移除工作区？聊天和远程文件都会保留。',
                'Remove workspace? Chats and remote files will be kept.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          if (c.mounted && selection == w.id) onSelect(null);
          await workspaces.removeWorkspace(w.id);
        }
    }
  }

  @override
  Widget build(BuildContext c) =>
      ListenableBuilder(listenable: workspaces, builder: (c, _) => _body(c));
  Widget _body(BuildContext c) {
    final list =
        workspaces.all
            .where((w) => hostKey == null || w.hostKey == hostKey)
            .toList()
          ..sort(
            (a, b) => a.isPinned == b.isPinned
                ? b.lastUsedAtMs.compareTo(a.lastUsedAtMs)
                : a.isPinned
                ? -1
                : 1,
          );
    final counts = <String, int>{};
    for (final chat in chat.conversations.values) {
      if (hostKey == null || chat.hostKey == hostKey) {
        counts.update(chat.workspaceId ?? '', (v) => v + 1, ifAbsent: () => 1);
      }
    }
    Widget item(String? id, String title, IconData icon) => ListTile(
      dense: true,
      selected: selection == id,
      leading: Icon(icon, size: 18),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: id == null ? null : Text('${counts[id] ?? 0}'),
      onLongPress: id == null || id.isEmpty
          ? null
          : () => actions(c, list.firstWhere((w) => w.id == id)),
      onTap: () => onSelect(id),
    );
    return ExpansionTile(
      dense: true,
      title: Text(
        selection == null
            ? tr(c, '工作区', 'Workspaces')
            : list
                      .where((w) => w.id == selection)
                      .firstOrNull
                      ?.effectiveTitle ??
                  tr(c, '无工作区', 'No workspace'),
      ),
      leading: const Icon(Icons.workspaces_outline, size: 18),
      children: [
        item(null, tr(c, '全部工作区', 'All workspaces'), Icons.apps),
        for (final w in list.take(5))
          item(
            w.id,
            hostKey == null
                ? '${w.effectiveTitle} · ${chat.connection.hostDisplayLabel(w.hostKey) ?? "—"}'
                : w.effectiveTitle,
            w.isPinned ? Icons.push_pin : Icons.folder_outlined,
          ),
        item('', tr(c, '无工作区', 'No workspace'), Icons.folder_off_outlined),
        if (list.length > 5)
          ListTile(
            title: Text(tr(c, '查看全部工作区', 'All projects')),
            onTap: () async {
              final id = await adaptiveSheet<String>(
                context: c,
                builder: (ctx) => SafeArea(
                  child: ListView(
                    children: [
                      for (final w in list)
                        ListTile(
                          title: Text(w.effectiveTitle),
                          subtitle: Text(w.remotePath),
                          onTap: () => Navigator.pop(ctx, w.id),
                        ),
                    ],
                  ),
                ),
              );
              if (id != null && c.mounted) onSelect(id);
            },
          ),
        ListTile(
          leading: const Icon(Icons.settings_outlined),
          title: Text(tr(c, '管理工作区', 'Manage workspaces')),
          onTap: manage,
        ),
      ],
    );
  }
}
