import 'package:flutter/material.dart';

import '../../domain/agent_profile.dart';
import '../../domain/chat_models.dart';
import '../../domain/host_profile.dart';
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
  final ValueChanged<String> onSelectConversation;
  final ValueChanged<HostProfile> onSelectHost;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenWorkspaces;
  final VoidCallback? onOpenRemoteSessions;
  final VoidCallback? onAddNewHost;

  const ChatDrawer({
    super.key,
    required this.connection,
    required this.chat,
    required this.onClose,
    required this.onNewChat,
    required this.onSelectConversation,
    required this.onSelectHost,
    required this.onOpenSettings,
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
    await showModalBottomSheet<void>(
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
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () {
                widget.chat.moveConversationToFolder(record.id, null);
                Navigator.pop(ctx);
              },
            ),
            for (final folder in widget.chat.folders)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(folder.name),
                trailing: record.folderId == folder.id
                    ? const Icon(Icons.check_rounded)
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
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.renameChatAction),
              onTap: () {
                Navigator.pop(ctx);
                _renameChat(context, record);
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outlined),
              title: Text(l10n.moveToFolderAction),
              onTap: () {
                Navigator.pop(ctx);
                _moveToFolder(context, record);
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: Text(l10n.exportConversationAction),
              onTap: () {
                Navigator.pop(ctx);
                showLocalExportSheet(context, conversation: record);
              },
            ),
            ListTile(
              leading: const Icon(Icons.checklist_rounded),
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
              leading: const Icon(Icons.archive_outlined),
              title: Text(l10n.archiveAction),
              onTap: () {
                Navigator.pop(ctx);
                _archiveWithUndo(context, record);
              },
            ),
            ListTile(
              leading: Icon(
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
        !widget.connection.busy &&
        widget.connection.selectedAgent != null &&
        widget.connection.verifiedHost != null;

    final filteredChats = widget.chat.filteredConversations(
      query: _query,
      filter: _filter,
      folderId: _selectedFolderId,
      hostKey: _selectedHostKey,
    );

    final allSavedHosts = widget.connection.savedHosts.values.toList();
    final filteredHosts = allSavedHosts.where((h) {
      if (_query.isEmpty) return true;
      return '${h.displayLabel} ${h.host} ${h.user}'
          .toLowerCase()
          .contains(_query);
    }).toList();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: colors.primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _multiSelect
                        ? l10n.selectedCountLabel(_selectedIds.length)
                        : l10n.hostsAndChats,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_multiSelect) ...[
                  IconButton(
                    tooltip: l10n.archiveAction,
                    icon: const Icon(Icons.archive_outlined, size: 20),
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
                    icon: Icon(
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
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => setState(() {
                      _multiSelect = false;
                      _selectedIds.clear();
                    }),
                  ),
                ] else ...[
                  IconButton(
                    key: const Key('openFullSearch'),
                    tooltip: l10n.searchChatsAndMessagesHint,
                    icon: const Icon(Icons.manage_search_rounded, size: 20),
                    onPressed: () {
                      widget.onClose();
                      Navigator.of(context).push(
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
                    IconButton.filledTonal(
                      tooltip: l10n.newChat,
                      onPressed: () {
                        widget.onClose();
                        widget.onNewChat();
                      },
                      icon: const Icon(Icons.edit_square, size: 18),
                    )
                  else
                    IconButton(
                      tooltip: l10n.addHostAction,
                      onPressed: () {
                        widget.onClose();
                        widget.onOpenSettings();
                      },
                      icon: const Icon(Icons.add_rounded),
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: TextField(
              key: const Key('drawerSearch'),
              controller: _search,
              onChanged: (text) =>
                  setState(() => _query = text.trim().toLowerCase()),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                hintText: l10n.searchChatsHint,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
          ),
          // Multi-host filter bar when 2+ hosts are configured
          if (allSavedHosts.length >= 2) ...[
            SizedBox(
              height: 34,
              child: ListView(
                key: const Key('drawerHostFilterBar'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: const Key('drawerHostFilter_all'),
                      visualDensity: VisualDensity.compact,
                      selected: _selectedHostKey == null,
                      label: Text(l10n.allHostsFilter),
                      onSelected: (_) =>
                          setState(() => _selectedHostKey = null),
                    ),
                  ),
                  for (final host in allSavedHosts)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: Key('drawerHostFilter_${host.hostKey}'),
                        visualDensity: VisualDensity.compact,
                        selected: _selectedHostKey == host.hostKey,
                        avatar: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _hostStatusColor(
                              colors,
                              widget.connection.hostLinkState(host.hostKey),
                            ),
                          ),
                        ),
                        label: Text(host.displayLabel),
                        onSelected: (_) => setState(() {
                          _selectedHostKey = _selectedHostKey == host.hostKey
                              ? null
                              : host.hostKey;
                        }),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ],
          // Status & folder filter bar
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in ConversationFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      selected: _filter == f && _selectedFolderId == null,
                      label: Text(_filterLabel(l10n, f)),
                      onSelected: (_) => setState(() {
                        _filter = f;
                        _selectedFolderId = null;
                      }),
                    ),
                  ),
                for (final folder in widget.chat.folders)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      selected: _selectedFolderId == folder.id,
                      avatar: const Icon(Icons.folder_outlined, size: 14),
                      label: Text(folder.name),
                      onSelected: (_) => setState(() {
                        _selectedFolderId =
                            _selectedFolderId == folder.id ? null : folder.id;
                      }),
                    ),
                  ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.create_new_folder_outlined, size: 14),
                  label: Text(l10n.newFolderAction),
                  onPressed: () => _createFolder(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                if (filteredChats.isNotEmpty) ...[
                  _SectionLabel(label: l10n.recentChatsHeader),
                  for (final item in filteredChats)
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
                      protocolLabel:
                          item.agentTitle?.trim().isNotEmpty == true
                          ? item.agentTitle!
                          : protocolDisplayName(l10n, item.protocol),
                      subtitle: item.cwd ?? l10n.viewLocalConversation,
                      deleteTooltip: l10n.deleteLocalChatTooltip,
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
                      onDelete: () => _confirmDeleteChat(context, item),
                    ),
                ] else if (filteredHosts.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 32,
                      horizontal: 16,
                    ),
                    child: Text(
                      l10n.noChatsYet,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                if (filteredHosts.isNotEmpty) ...[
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
                        icon: const Icon(Icons.add_rounded, size: 18),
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
                          Icon(
                            Icons.dns_outlined,
                            size: 20,
                            color: widget.connection.verifiedHost?.hostKey ==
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
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('drawerHostSwitcher'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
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
                    icon: const Icon(Icons.swap_horiz_rounded, size: 17),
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
                  IconButton.filledTonal(
                    key: const Key('drawerWorkspacesButton'),
                    tooltip: l10n.workspacesTitle,
                    onPressed: () {
                      widget.onClose();
                      widget.onOpenWorkspaces!();
                    },
                    icon: const Icon(Icons.folder_outlined, size: 18),
                  ),
                ],
                if (widget.connection.isSshVerified &&
                    widget.onOpenRemoteSessions != null) ...[
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    key: const Key('drawerRemoteSessionsButton'),
                    tooltip: l10n.remoteSessionsTitle,
                    onPressed: () {
                      widget.onClose();
                      widget.onOpenRemoteSessions!();
                    },
                    icon: const Icon(Icons.devices_other_rounded, size: 18),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: ListTile(
              key: const Key('openSettings'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              tileColor: colors.surfaceContainerLow,
              leading: Icon(Icons.tune_rounded, color: colors.primary),
              title: Text(
                l10n.settingsTitle,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                widget.connection.verifiedHost != null
                    ? l10n.currentHostLabel(
                        widget.connection.verifiedHost!.displayLabel,
                      )
                    : l10n.addHostAction,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                widget.onClose();
                widget.onOpenSettings();
              },
            ),
          ),
        ],
      ),
    );
  }

  Color _hostStatusColor(ColorScheme colors, HostLinkState state) =>
      switch (state) {
        HostLinkState.connected => const Color(0xFF4ADE80),
        HostLinkState.connecting || HostLinkState.reconnecting =>
          Colors.amber.shade600,
        HostLinkState.error => colors.error,
        HostLinkState.offline => colors.outline,
      };

  String _filterLabel(AppLocalizations l10n, ConversationFilter f) =>
      switch (f) {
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
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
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
  final String deleteTooltip;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onDelete;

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
    required this.deleteTooltip,
    required this.onTap,
    required this.onLongPress,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      selected: selected,
      selectedTileColor: colors.primaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: multiSelect
          ? Checkbox(value: checked, onChanged: (_) => onTap())
          : isRunning
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  record.isPinned
                      ? Icons.push_pin_rounded
                      : _iconForProtocol(record.protocol),
                  size: 18,
                  color: selected || record.isPinned
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                if (hasPendingApproval || hasUnread)
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasPendingApproval
                            ? Colors.amber.shade700
                            : colors.primary,
                      ),
                    ),
                  ),
              ],
            ),
      title: Text(
        record.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      subtitle: Row(
        children: [
          if (hostLabel != null && hostLabel!.isNotEmpty)
            Container(
              key: Key('convHostBadge_${record.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              margin: const EdgeInsets.only(right: 5),
              decoration: BoxDecoration(
                color: hostOnline
                    ? colors.primaryContainer.withValues(alpha: 0.65)
                    : colors.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5.5,
                    height: 5.5,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: hostOnline
                          ? const Color(0xFF4ADE80)
                          : colors.outline,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 84),
                    child: Text(
                      hostLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: hostOnline
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              protocolLabel,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(fontSize: 10),
            ),
          ),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      trailing: multiSelect
          ? null
          : IconButton(
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              tooltip: deleteTooltip,
              onPressed: onDelete,
            ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }

  IconData _iconForProtocol(BackendProtocol protocol) => switch (protocol) {
    BackendProtocol.acp => Icons.auto_awesome_outlined,
    BackendProtocol.codexJsonl => Icons.terminal_rounded,
    BackendProtocol.claudeStreamJson => Icons.psychology_outlined,
  };
}
