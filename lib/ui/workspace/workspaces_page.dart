import 'package:adaptive_ui/adaptive_ui.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/host_workspace_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/workspace_controller.dart';
import 'remote_dir_picker.dart';
import 'workspace_browser_page.dart';

class WorkspacesPage extends StatefulWidget {
  final WorkspaceController workspaces;
  final String? hostKey;
  final ValueChanged<String>? onMentionFile;
  final ValueChanged<WorkspaceRecord>? onSelectWorkspace;

  const WorkspacesPage({
    super.key,
    required this.workspaces,
    this.hostKey,
    this.onMentionFile,
    this.onSelectWorkspace,
  });

  @override
  State<WorkspacesPage> createState() => _WorkspacesPageState();
}

class _WorkspacesPageState extends State<WorkspacesPage> {
  final _search = TextEditingController();
  String _query = '';
  late final String _hostKey;
  @override
  void initState() {
    super.initState();
    _hostKey =
        widget.hostKey ??
        widget.workspaces.connection.verifiedHost?.hostKey ??
        '__unbound__';
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _addWorkspace(BuildContext context, String hostKey) async {
    final picked = await showRemoteDirPicker(
      context,
      workspaces: widget.workspaces,
      hostKey: _hostKey,
      initialPath: widget.workspaces.activeRemoteCwd,
    );
    if (picked == null || picked.trim().isEmpty) return;
    final record = await widget.workspaces.addOrSelectWorkspace(
      hostKey: hostKey,
      remotePath: picked,
    );
    widget.onSelectWorkspace?.call(record);
    if (context.mounted) Navigator.pop(context, record);
  }

  Future<void> _renameWorkspace(
    BuildContext context,
    WorkspaceRecord record,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: record.effectiveTitle);
    final nextName = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.renameWorkspaceAction),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: record.remotePath),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: Text(l10n.confirmAction),
          ),
        ],
      ),
    );
    controller.dispose();
    if (nextName != null) {
      await widget.workspaces.renameWorkspace(record.id, nextName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.workspaces,
        widget.workspaces.connection,
      ]),
      builder: (context, _) {
        final host = widget.workspaces.connection.resolveHost(_hostKey);
        final all = host == null
            ? const <WorkspaceRecord>[]
            : widget.workspaces.workspacesForHost(host.hostKey);
        final activeId = host == null
            ? null
            : widget.workspaces.activeWorkspaceForHost(host.hostKey)?.id;
        final filtered = _query.isEmpty
            ? all
            : all
                  .where(
                    (w) => '${w.effectiveTitle} ${w.remotePath}'
                        .toLowerCase()
                        .contains(_query),
                  )
                  .toList();

        return Scaffold(
          appBar: AppBar(
            title: Text(
              '${host?.displayLabel ?? '—'} · ${l10n.workspacesTitle}',
            ),
            actions: [
              if (host != null)
                IconButton(
                  key: const Key('addWorkspaceButton'),
                  tooltip: l10n.addWorkspaceAction,
                  onPressed: () => _addWorkspace(context, host.hostKey),
                  icon: const PlatformIcon(Icons.create_new_folder_outlined),
                ),
            ],
          ),
          body: host == null
              ? AdaptiveEmptyState(
                  icon: Icons.dns_outlined,
                  title: l10n.connectHostFirstForWorkspaces,
                )
              : Column(
                  children: [
                    if (all.length >= 5)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: TextField(
                          controller: _search,
                          onChanged: (v) =>
                              setState(() => _query = v.trim().toLowerCase()),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const PlatformIcon(
                              Icons.search_rounded,
                            ),
                            hintText: l10n.searchWorkspacesHint,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: filtered.isEmpty
                          ? AdaptiveEmptyState(
                              icon: Icons.folder_open_rounded,
                              title: l10n.noWorkspacesYet,
                              action: FilledButton.icon(
                                onPressed: () =>
                                    _addWorkspace(context, host.hostKey),
                                icon: const PlatformIcon(Icons.add_rounded),
                                label: Text(l10n.addWorkspaceAction),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(12),
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 6),
                              itemBuilder: (context, index) {
                                final item = filtered[index];
                                final selected = item.id == activeId;
                                return Card(
                                  elevation: 0,
                                  color: selected
                                      ? colors.primaryContainer.withValues(
                                          alpha: 0.35,
                                        )
                                      : colors.surfaceContainerLow,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side:
                                        Theme.of(context).platform ==
                                            TargetPlatform.iOS
                                        ? BorderSide.none
                                        : BorderSide(
                                            color: selected
                                                ? colors.primary.withValues(
                                                    alpha: 0.45,
                                                  )
                                                : colors.outlineVariant
                                                      .withValues(alpha: 0.4),
                                          ),
                                  ),
                                  child: ListTile(
                                    leading: PlatformIcon(
                                      item.isPinned
                                          ? Icons.push_pin_rounded
                                          : Icons.folder_outlined,
                                      color: selected
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                                    title: Text(
                                      item.effectiveTitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      item.remotePath,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                      ),
                                    ),
                                    trailing: PopupMenuButton<String>(
                                      icon: const PlatformIcon(
                                        Icons.more_horiz,
                                        size: 19,
                                      ),
                                      onSelected: (action) async {
                                        switch (action) {
                                          case 'browse':
                                            await Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    WorkspaceBrowserPage(
                                                      workspaces:
                                                          widget.workspaces,
                                                      rootPath: item.remotePath,
                                                      hostKey: _hostKey,
                                                      title:
                                                          item.effectiveTitle,
                                                      onMentionFile:
                                                          widget.onMentionFile,
                                                    ),
                                              ),
                                            );
                                          case 'pin':
                                            await widget.workspaces.togglePin(
                                              item.id,
                                            );
                                          case 'rename':
                                            await _renameWorkspace(
                                              context,
                                              item,
                                            );
                                          case 'remove':
                                            await widget.workspaces
                                                .removeWorkspace(item.id);
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        PopupMenuItem(
                                          value: 'browse',
                                          child: Text(l10n.browseFilesAction),
                                        ),
                                        PopupMenuItem(
                                          value: 'pin',
                                          child: Text(
                                            item.isPinned
                                                ? l10n.unpinAction
                                                : l10n.pinAction,
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'rename',
                                          child: Text(
                                            l10n.renameWorkspaceAction,
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'remove',
                                          child: Text(l10n.removeAction),
                                        ),
                                      ],
                                    ),
                                    onTap: () async {
                                      await widget.workspaces.selectWorkspace(
                                        host.hostKey,
                                        item.id,
                                      );
                                      widget.onSelectWorkspace?.call(item);
                                      if (context.mounted) {
                                        Navigator.of(context).pop(item);
                                      }
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
