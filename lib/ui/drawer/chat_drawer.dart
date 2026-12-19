import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:adaptive_ui/symbols.dart';
import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../domain/chat_models.dart';
import '../../state/workspace_controller.dart';
import '../../domain/host_workspace_models.dart';
import '../workspace/workspace_filter.dart';
import '../../domain/host_profile.dart';
import '../../domain/persistent_session.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../chat/share/local_export_sheet.dart';
import '../shell/host_switcher_sheet.dart';
import '../shell/session_search_page.dart';
import '../theme/app_theme.dart';

class ChatDrawer extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback onClose;
  final VoidCallback onNewChat;
  final WorkspaceController? workspaces;
  final ValueChanged<WorkspaceRecord?>? onNewWorkspaceChat;
  final ValueChanged<String> onSelectConversation;
  final ValueChanged<HostProfile> onSelectHost;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenQuota;
  final VoidCallback? onOpenWorkspaces;
  final VoidCallback? onOpenRemoteSessions;
  final VoidCallback? onAddNewHost;

  const ChatDrawer({
    super.key,
    required this.connection,
    required this.chat,
    required this.onClose,
    required this.onNewChat,
    this.workspaces,
    this.onNewWorkspaceChat,
    required this.onSelectConversation,
    required this.onSelectHost,
    required this.onOpenSettings,
    this.onOpenQuota,
    this.onOpenWorkspaces,
    this.onOpenRemoteSessions,
    this.onAddNewHost,
  });

  @override
  State<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends State<ChatDrawer> {
  final _search = TextEditingController();
  String _query = '';
  ConversationFilter _filter = ConversationFilter.all;
  String? _selectedFolderId;
  String? _workspace;
  String? _selectedHostKey;
  bool _multiSelect = false;
  final Set<String> _selectedIds = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _confirmDeleteChat(
    BuildContext context,
    ConversationRecord record,
  ) async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.deleteLocalChatTitle),
        content: Text(l10n.deleteLocalChatBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.deleteAction),
          ),
        ],
      ),
    );
    if (yes == true) {
      widget.chat.deleteConversation(record.id);
    }
  }

  void _archiveWithUndo(BuildContext context, ConversationRecord record) {
    final l10n = AppLocalizations.of(context);
    widget.chat.archiveConversation(record.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(l10n.archivedUndoNotice),
          action: SnackBarAction(
            label: l10n.undoAction,
            onPressed: () => widget.chat.unarchiveConversation(record.id),
          ),
        ),
      );
  }

  Future<void> _renameChat(
    BuildContext context,
    ConversationRecord record,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: record.title);
    final next = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.renameChatAction),
        content: TextField(controller: controller, autofocus: true),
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
    if (next != null && next.isNotEmpty) {
      widget.chat.renameConversation(record.id, next);
    }
  }

  Future<void> _createFolder(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.newFolderAction),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.folderNameHint),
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
    if (name != null && name.isNotEmpty) {
      await widget.chat.createFolder(name);
    }
  }

  Future<void> _moveToFolder(
    BuildContext context,
    ConversationRecord record,
  ) async {
    final l10n = AppLocalizations.of(context);
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: Text(l10n.noFolderOption),
              trailing: record.folderId == null
                  ? const PlatformIcon(Icons.check_rounded)
                  : null,
              onTap: () {
                widget.chat.moveConversationToFolder(record.id, null);
                Navigator.pop(ctx);
              },
            ),
            for (final folder in widget.chat.folders)
              ListTile(
                leading: const PlatformIcon(Icons.folder_outlined),
                title: Text(folder.name),
                trailing: record.folderId == folder.id
                    ? const PlatformIcon(Icons.check_rounded)
                    : null,
                onTap: () {
                  widget.chat.moveConversationToFolder(record.id, folder.id);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChatActions(
    BuildContext context,
    ConversationRecord record,
  ) async {
    final l10n = AppLocalizations.of(context);
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    record.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    [
                      widget.chat.hostLabelFor(record),
                      record.agentTitle ??
                          protocolDisplayName(l10n, record.protocol),
                      if (record.cwd != '/') record.cwd,
                    ].whereType<String>().join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                record.isPinned
                    ? Icons.push_pin_outlined
                    : Icons.push_pin_rounded,
              ),
              title: Text(record.isPinned ? l10n.unpinAction : l10n.pinAction),
              onTap: () {
                Navigator.pop(ctx);
                widget.chat.togglePinConversation(record.id);
              },
            ),
            ListTile(
              leading: const PlatformIcon(Icons.edit_outlined),
              title: Text(l10n.renameChatAction),
              onTap: () {
                Navigator.pop(ctx);
                _renameChat(context, record);
              },
            ),
            if (widget.workspaces != null && !record.isLocal)
              ListTile(
                leading: const PlatformIcon(Icons.workspaces_outline),
                title: Text(
                  Localizations.localeOf(context).languageCode == 'zh'
                      ? '移动到工作区（仅归类）'
                      : 'Move to workspace (classification only)',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  moveWorkspace(
                    context,
                    widget.chat,
                    widget.workspaces!,
                    record,
                  );
                },
              ),
            ListTile(
              leading: const PlatformIcon(Icons.drive_file_move_outlined),
              title: Text(l10n.moveToFolderAction),
              onTap: () {
                Navigator.pop(ctx);
                _moveToFolder(context, record);
              },
            ),
            ListTile(
              leading: const PlatformIcon(Icons.ios_share_rounded),
              title: Text(l10n.exportConversationAction),
              onTap: () {
                Navigator.pop(ctx);
                showLocalExportSheet(context, conversation: record);
              },
            ),
            ListTile(
              leading: const PlatformIcon(Icons.checklist_rounded),
              title: Text(l10n.selectMultipleAction),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _multiSelect = true;
                  _selectedIds.add(record.id);
                });
              },
            ),
            ListTile(
              leading: const PlatformIcon(Icons.archive_outlined),
              title: Text(l10n.archiveAction),
              onTap: () {
                Navigator.pop(ctx);
                _archiveWithUndo(context, record);
              },
            ),
            ListTile(
              leading: PlatformIcon(
                Icons.delete_outline_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                l10n.deleteAction,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDeleteChat(context, record);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmForgetHost(
    BuildContext context,
    HostProfile host,
  ) async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.forgetHostTitle),
        content: Text(l10n.forgetHostBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.forgetAction),
          ),
        ],
      ),
    );
    if (yes == true) {
      await widget.connection.forgetHost(host);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final canNewChat =
        widget.chat.local ||
        !widget.connection.busy &&
            widget.connection.selectedAgent != null &&
            widget.connection.verifiedHost != null;

    final filteredChats = widget.chat
        .filteredConversations(
          query: _query,
          filter: _filter,
          folderId: _selectedFolderId,
          hostKey: _selectedHostKey,
        )
        .where(
          (c) =>
              _workspace == null ||
              (_workspace == ''
                  ? c.workspaceId == null
                  : c.workspaceId == _workspace),
        )
        .toList();

    final allSavedHosts = widget.connection.savedHosts.values.toList();
    final filteredHosts = allSavedHosts.where((h) {
      if (_query.isEmpty) return true;
      return '${h.displayLabel} ${h.host} ${h.user}'.toLowerCase().contains(
        _query,
      );
    }).toList();

    final firstRecent = filteredChats.where((c) => !c.isPinned).firstOrNull;
    final zh = l10n.localeName.startsWith('zh');
    final host = widget.connection.verifiedHost;
    final folder = widget.chat.folders
        .where((f) => f.id == _selectedFolderId)
        .firstOrNull;
    final target = widget.chat.quotaTargetFor(widget.chat.activeConversation);
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    Widget selector(String label) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          const SizedBox(width: 4),
          const PlatformIcon(Icons.keyboard_arrow_down_rounded, size: 18),
        ],
      ),
    );
    return SafeArea(
      child: Column(
        children: [
          if (!compact || _multiSelect)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _multiSelect
                          ? l10n.selectedCountLabel(_selectedIds.length)
                          : zh
                          ? '会话'
                          : l10n.chatsTab,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (_multiSelect) ...[
                    IconButton(
                      tooltip: l10n.archiveAction,
                      icon: const PlatformIcon(
                        Icons.archive_outlined,
                        size: 20,
                      ),
                      onPressed: _selectedIds.isEmpty
                          ? null
                          : () {
                              widget.chat.batchArchive(_selectedIds);
                              setState(() {
                                _multiSelect = false;
                                _selectedIds.clear();
                              });
                            },
                    ),
                    IconButton(
                      tooltip: l10n.deleteAction,
                      icon: PlatformIcon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: colors.error,
                      ),
                      onPressed: _selectedIds.isEmpty
                          ? null
                          : () {
                              widget.chat.batchDelete(_selectedIds);
                              setState(() {
                                _multiSelect = false;
                                _selectedIds.clear();
                              });
                            },
                    ),
                    IconButton(
                      tooltip: l10n.cancelAction,
                      icon: const PlatformIcon(Icons.close_rounded, size: 20),
                      onPressed: () => setState(() {
                        _multiSelect = false;
                        _selectedIds.clear();
                      }),
                    ),
                  ] else ...[
                    PopupMenuButton<String>(
                      key: const Key('drawerMore'),
                      icon: ListenableBuilder(
                        listenable: widget.chat.quota,
                        builder: (context, _) => Badge(
                          isLabelVisible:
                              widget.onOpenQuota != null &&
                              target != null &&
                              (widget.chat.quota
                                      .snapshot(target)
                                      ?.windows
                                      .any((w) => w.isLow(DateTime.now())) ??
                                  false),
                          child: const PlatformIcon(Icons.more_horiz),
                        ),
                      ),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          key: const Key('openFullSearch'),
                          value: 'search',
                          child: Text(l10n.searchChatsAndMessagesHint),
                        ),
                        if (widget.onOpenQuota != null)
                          PopupMenuItem(
                            value: 'quota',
                            child: Text(l10n.quotaDashboardTitle),
                          ),
                      ],
                      onSelected: (value) {
                        final nav = Navigator.of(context);
                        widget.onClose();
                        if (value == 'quota') {
                          widget.onOpenQuota?.call();
                          return;
                        }
                        nav.push(
                          MaterialPageRoute<void>(
                            builder: (_) => SessionSearchPage(
                              chat: widget.chat,
                              onOpenConversation: widget.onSelectConversation,
                            ),
                          ),
                        );
                      },
                    ),
                    if (canNewChat)
                      IconButton(
                        tooltip: l10n.newChat,
                        onPressed: () {
                          widget.onClose();
                          if (_workspace == null ||
                              widget.onNewWorkspaceChat == null) {
                            widget.onNewChat();
                          } else {
                            final w = widget.workspaces!.all
                                .where((w) => w.id == _workspace)
                                .firstOrNull;
                            widget.onNewWorkspaceChat!(w);
                          }
                        },
                        icon: const PlatformIcon(
                          Icons.edit_square,
                          size: UiMetrics.action,
                        ),
                      )
                    else
                      IconButton(
                        tooltip: l10n.addHostAction,
                        onPressed: () {
                          widget.onClose();
                          widget.onOpenSettings();
                        },
                        icon: const PlatformIcon(Icons.add_rounded),
                      ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: LayoutBuilder(
              builder: (context, box) {
                final shortHint =
                    box.maxWidth <
                    MediaQuery.textScalerOf(context).scale(16) *
                            (zh ? 11 : 15) +
                        72;
                return TextField(
                  key: const Key('drawerSearch'),
                  controller: _search,
                  onChanged: (text) =>
                      setState(() => _query = text.trim().toLowerCase()),
                  decoration: InputDecoration(
                    prefixIcon: const PlatformIcon(
                      Icons.search_rounded,
                      size: 20,
                    ),
                    hintText: shortHint
                        ? MaterialLocalizations.of(context).searchFieldLabel
                        : zh
                        ? '搜索会话、消息或主机'
                        : 'Search chats, messages or hosts',
                    hintMaxLines: 1,
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: MaterialLocalizations.of(context)
                                .deleteButtonTooltip,
                            icon: const PlatformIcon(Icons.close, size: 18),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: colors.onSurface.withValues(alpha: 0.065),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (allSavedHosts.length >= 2 || _selectedHostKey != null)
                      Flexible(
                        child: PopupMenuButton<String>(
                          key: const Key('drawerHostFilterBar'),
                          initialValue: _selectedHostKey ?? '',
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              key: const Key('drawerHostFilter_all'),
                              value: '',
                              child: Text(l10n.allHostsFilter),
                            ),
                            for (final h in allSavedHosts)
                              PopupMenuItem(
                                key: Key('drawerHostFilter_${h.hostKey}'),
                                value: h.hostKey,
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 8,
                                      color: _hostStatusColor(
                                        colors,
                                        widget.connection.hostLinkState(
                                          h.hostKey,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(h.displayLabel)),
                                  ],
                                ),
                              ),
                          ],
                          onSelected: (key) => setState(() {
                            _workspace = null;
                            _selectedHostKey = key.isEmpty ? null : key;
                            if (key.isNotEmpty &&
                                _filter == ConversationFilter.localAI) {
                              _filter = ConversationFilter.all;
                            }
                          }),
                          child: selector(
                            widget
                                    .connection
                                    .savedHosts[_selectedHostKey]
                                    ?.displayLabel ??
                                l10n.allHostsFilter,
                          ),
                        ),
                      ),
                    Flexible(
                      child: PopupMenuButton<String>(
                        key: const Key('drawerConversationFilter'),
                        initialValue: folder == null
                            ? _filter.name
                            : 'folder:${folder.id}',
                        itemBuilder: (_) => [
                          for (final f in ConversationFilter.values)
                            PopupMenuItem(
                              value: f.name,
                              child: Text(_filterLabel(l10n, f)),
                            ),
                          const PopupMenuDivider(),
                          for (final f in widget.chat.folders)
                            PopupMenuItem(
                              value: 'folder:${f.id}',
                              child: Text(f.name),
                            ),
                          PopupMenuItem(
                            value: 'create',
                            child: Text(l10n.newFolderAction),
                          ),
                        ],
                        onSelected: (key) {
                          if (key == 'create') {
                            _createFolder(context);
                            return;
                          }
                          setState(() {
                            _selectedFolderId = key.startsWith('folder:')
                                ? key.substring(7)
                                : null;
                            _filter = _selectedFolderId == null
                                ? ConversationFilter.values.byName(key)
                                : ConversationFilter.all;
                            if (_filter == ConversationFilter.localAI) {
                              _workspace = null;
                              _selectedHostKey = null;
                            }
                          });
                        },
                        child: selector(
                          folder?.name ??
                              (_filter == ConversationFilter.all
                                  ? (zh ? '全部会话' : 'All chats')
                                  : _filterLabel(l10n, _filter)),
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.workspaces != null)
                  WorkspaceFilter(
                    workspaces: widget.workspaces!,
                    hostKey: _selectedHostKey,
                    chat: widget.chat,
                    selection: _workspace,
                    onSelect: (id) => setState(() => _workspace = id),
                    manage: widget.onOpenWorkspaces,
                    start: (w) {
                      widget.onClose();
                      widget.onNewWorkspaceChat?.call(w);
                    },
                  ),
                if (filteredChats.isNotEmpty) ...[
                  for (final item in filteredChats) ...[
                    if (item == filteredChats.first ||
                        (!item.isPinned && item == firstRecent))
                      _SectionLabel(
                        label: item.isPinned
                            ? l10n.filterPinned
                            : l10n.recentChatsHeader,
                      ),
                    _ConversationTile(
                      record: item,
                      selected: item.id == widget.chat.activeId,
                      multiSelect: _multiSelect,
                      checked: _selectedIds.contains(item.id),
                      isRunning: widget.chat.isConversationRunning(item.id),
                      hasPendingApproval: widget.chat.hasPendingApproval(
                        item.id,
                      ),
                      hasUnread: widget.chat.hasUnreadReply(item.id),
                      hostLabel: widget.chat.hostLabelFor(item),
                      hostOnline:
                          item.hostKey != null &&
                          widget.connection.isHostConnected(item.hostKey!),
                      protocolLabel: item.agentTitle?.trim().isNotEmpty == true
                          ? item.agentTitle!
                          : protocolDisplayName(l10n, item.protocol),
                      subtitle: switch (widget.chat.persistentStateFor(
                        item.id,
                      )) {
                        RemoteExecutionState.waitingInput =>
                          l10n.persistentStateInput,
                        RemoteExecutionState.waitingApproval =>
                          l10n.persistentStateApproval,
                        RemoteExecutionState.running => l10n.filterRunning,
                        _ => '',
                      },
                      onTap: () {
                        if (_multiSelect) {
                          setState(() {
                            if (!_selectedIds.remove(item.id)) {
                              _selectedIds.add(item.id);
                            }
                          });
                          return;
                        }
                        widget.onClose();
                        widget.onSelectConversation(item.id);
                      },
                      onLongPress: () => _showChatActions(context, item),
                    ),
                  ],
                ] else if (filteredHosts.isEmpty || _query.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 32,
                      horizontal: 16,
                    ),
                    child: Text(
                      l10n.noChatsYet,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                ],
                if (filteredHosts.isNotEmpty && _query.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _SectionLabel(
                          label:
                              '${l10n.drawerHostsHeader} (${filteredHosts.length})',
                        ),
                      ),
                      IconButton(
                        key: const Key('drawerAddHostButton'),
                        visualDensity: VisualDensity.compact,
                        tooltip: l10n.addNewHostTitle,
                        icon: const PlatformIcon(Icons.add_rounded, size: 18),
                        onPressed: () {
                          widget.onClose();
                          (widget.onAddNewHost ?? widget.onOpenSettings)();
                        },
                      ),
                    ],
                  ),
                  for (final host in filteredHosts)
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          PlatformIcon(
                            Icons.dns_outlined,
                            size: 20,
                            color:
                                widget.connection.verifiedHost?.hostKey ==
                                    host.hostKey
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _hostStatusColor(
                                  colors,
                                  widget.connection.hostLinkState(host.hostKey),
                                ),
                                border: Border.all(
                                  color: colors.surface,
                                  width: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      title: Text(
                        host.displayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight:
                              widget.connection.verifiedHost?.hostKey ==
                                  host.hostKey
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        '${host.user}@${host.host}:${host.port}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.link_off_outlined, size: 18),
                        tooltip: l10n.forgetHostTooltip,
                        onPressed: () => _confirmForgetHost(context, host),
                      ),
                      onTap: () {
                        widget.onClose();
                        widget.onSelectHost(host);
                      },
                    ),
                ],
              ],
            ),
          ),
          if (!compact) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      key: const Key('drawerHostSwitcher'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.centerLeft,
                      ),
                      onPressed: () {
                        showHostSwitcherSheet(
                          context,
                          connection: widget.connection,
                          onOpenHostConfig: (h) {
                            widget.onClose();
                            widget.onSelectHost(h);
                          },
                          onAddNewHost: () {
                            widget.onClose();
                            (widget.onAddNewHost ?? widget.onOpenSettings)();
                          },
                        );
                      },
                      icon: host == null
                          ? const PlatformIcon(
                              Icons.swap_horiz_rounded,
                              size: UiMetrics.action,
                            )
                          : Icon(
                              Icons.circle,
                              size: 8,
                              color: _hostStatusColor(
                                colors,
                                widget.connection.hostLinkState(host.hostKey),
                              ),
                            ),
                      label: Text(
                        widget.connection.verifiedHost?.displayLabel ??
                            l10n.switchHostTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (widget.onOpenWorkspaces != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      key: const Key('drawerWorkspacesButton'),
                      tooltip: l10n.workspacesTitle,
                      onPressed: () {
                        widget.onClose();
                        widget.onOpenWorkspaces!();
                      },
                      icon: const PlatformIcon(
                        Icons.folder_outlined,
                        size: UiMetrics.action,
                      ),
                    ),
                  ],
                  if (widget.connection.isSshVerified &&
                      widget.onOpenRemoteSessions != null) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      key: const Key('drawerRemoteSessionsButton'),
                      tooltip: l10n.remoteSessionsTitle,
                      onPressed: () {
                        widget.onClose();
                        widget.onOpenRemoteSessions!();
                      },
                      icon: const PlatformIcon(
                        Icons.devices_other_rounded,
                        size: UiMetrics.action,
                      ),
                    ),
                  ],
                  IconButton(
                    key: const Key('openSettings'),
                    tooltip: l10n.settingsTitle,
                    icon: const PlatformIcon(
                      Icons.settings_outlined,
                      size: UiMetrics.action,
                    ),
                    onPressed: () {
                      widget.onClose();
                      widget.onOpenSettings();
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Color _hostStatusColor(ColorScheme colors, HostLinkState state) =>
      switch (state) {
        HostLinkState.connected => colors.success,
        HostLinkState.connecting ||
        HostLinkState.reconnecting => colors.caution,
        HostLinkState.error => colors.error,
        HostLinkState.offline => colors.outline,
      };

  String _filterLabel(AppLocalizations l10n, ConversationFilter f) =>
      switch (f) {
        ConversationFilter.localAI =>
          l10n.localeName.startsWith('zh') ? '本地 AI' : 'Local AI',
        ConversationFilter.remote =>
          l10n.localeName.startsWith('zh') ? '远程' : 'Remote',
        ConversationFilter.all => l10n.filterAll,
        ConversationFilter.running => l10n.filterRunning,
        ConversationFilter.needsApproval => l10n.filterNeedsApproval,
        ConversationFilter.pinned => l10n.filterPinned,
      };
}

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  final ConversationRecord record;
  final bool selected;
  final bool multiSelect;
  final bool checked;
  final bool isRunning;
  final bool hasPendingApproval;
  final bool hasUnread;
  final String? hostLabel;
  final bool hostOnline;
  final String protocolLabel;
  final String subtitle;

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ConversationTile({
    required this.record,
    required this.selected,
    required this.multiSelect,
    required this.checked,
    required this.isRunning,
    required this.hasPendingApproval,
    required this.hasUnread,
    required this.hostLabel,
    required this.hostOnline,
    required this.protocolLabel,
    required this.subtitle,

    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final state = hasPendingApproval
        ? l10n.persistentStateApproval
        : subtitle.isNotEmpty
        ? subtitle
        : isRunning
        ? l10n.filterRunning
        : '';
    final meta = [
      if (hostLabel?.isNotEmpty == true) hostLabel!,
      protocolLabel,
    ].join(' · ');
    return Semantics(
      selected: selected,
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            child: Row(
              children: [
                if (multiSelect)
                  Checkbox(value: checked, onChanged: (_) => onTap()),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.title,
                        key: ValueKey('conversationTitle_${record.id}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontSize: 16,
                          height: 1.32,
                          fontWeight: selected || hasUnread
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (hasUnread) ...[
                            Icon(Icons.circle, size: 7, color: colors.primary),
                            const SizedBox(width: 6),
                          ],
                          if (!record.isLocal && hostLabel != null) ...[
                            Icon(
                              hostOnline ? Icons.circle : Icons.circle_outlined,
                              size: 8,
                              color: hostOnline
                                  ? colors.success
                                  : colors.outline,
                            ),
                            const SizedBox(width: 5),
                          ],
                          Expanded(
                            child: Text(
                              meta,
                              key: Key('convHostBadge_${record.id}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                          if (isRunning && !hasPendingApproval)
                            Semantics(
                              label: state,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child:
                                    Theme.of(context).platform ==
                                        TargetPlatform.iOS
                                    ? const CupertinoActivityIndicator(
                                        radius: 11,
                                      )
                                    : const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                              ),
                            )
                          else if (state.isNotEmpty)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 110),
                              child: Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Text(
                                  state,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: hasPendingApproval
                                            ? colors.tertiary
                                            : colors.primary,
                                      ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
