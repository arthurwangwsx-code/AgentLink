import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../domain/host_workspace_models.dart';
import '../../state/chat_controller.dart';
import '../../state/workspace_controller.dart';
import '../files/catalog.dart';
import 'context_picker.dart';
import 'workspace_browser_page.dart';
import 'workspaces_page.dart';

Future<void> chooseWorkspace(
  BuildContext context,
  WorkspaceController ws,
  ChatController chat,
  TextEditingController input,
) async {
  final conv = chat.activeConversation;
  final key = conv?.hostKey;
  if (key == null || conv == null) return;
  final pool = chat.connection.resolveHost(key)?.poolKey;
  bool valid() =>
      context.mounted &&
      chat.activeId == conv.id &&
      pool != null &&
      chat.connection.resolveHost(key)?.poolKey == pool;
  var query = '';
  final choice = await adaptiveSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: FractionallySizedBox(
          heightFactor: .76,
          child: ListView(
            children: [
              ListTile(
                title: Text(tr(c, '工作区', 'Workspace')),
                subtitle: Text('${conv.cwd}'),
                trailing: IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => Navigator.pop(c, 'manage'),
                ),
              ),
              if (conv.entries.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    tr(
                      c,
                      '切换执行目录将新建聊天，原对话保持不变',
                      'Changing directory starts a new chat.',
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: tr(c, '搜索工作区', 'Search workspaces'),
                  ),
                  onChanged: (v) => update(() => query = v.toLowerCase()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: Text(
                  tr(c, '无工作区 · Agent 默认目录', 'No workspace · Agent default'),
                ),
                subtitle: Text(conv.defaultCwd ?? conv.cwd ?? ''),
                selected: conv.executionWorkspaceId == null,
                onTap: () => Navigator.pop(c, ''),
              ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: Text(tr(c, '从远程目录创建', 'Create from remote folder')),
                onTap: () => Navigator.pop(c, 'create'),
              ),
              for (final w in ws.workspacesForHost(key))
                if ('${w.effectiveTitle} ${w.remotePath}'
                    .toLowerCase()
                    .contains(query))
                  ListTile(
                    leading: Icon(
                      w.isPinned ? Icons.push_pin : Icons.folder_outlined,
                    ),
                    title: Text(w.effectiveTitle),
                    subtitle: Text(w.remotePath),
                    selected: conv.executionWorkspaceId == w.id,
                    onTap: () => Navigator.pop(c, w.id),
                  ),
            ],
          ),
        ),
      ),
    ),
  );
  if (!context.mounted || !valid() || choice == null) return;
  WorkspaceRecord? target;
  if (choice == 'manage') {
    target = await Navigator.push<WorkspaceRecord>(
      context,
      MaterialPageRoute(
        builder: (_) => WorkspacesPage(workspaces: ws, hostKey: key),
      ),
    );
    if (target == null) return;
  } else if (choice == 'create') {
    final items = await pickRemote(
      context,
      ws,
      key,
      conv.cwd ?? '/',
      PickMode.workspace,
    );
    if (!valid() || items.isEmpty) return;
    target = await ws.addOrSelectWorkspace(
      hostKey: key,
      remotePath: items.first.path,
    );
  } else if (choice != '') {
    target = ws.find(key, choice);
    if (target == null) return;
  }
  if (!context.mounted || !valid() || target?.id == conv.executionWorkspaceId) {
    return;
  }
  final result = chat.startWorkspace(target, input.text);
  if (result == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            context,
            '请先连接当前主机和 Agent',
            'Connect the current host and agent first',
          ),
        ),
      ),
    );
    return;
  }
  input.text = result;
}
