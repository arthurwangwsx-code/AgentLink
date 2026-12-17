import 'package:flutter/material.dart';

import '../../domain/agent_profile.dart';
import '../../domain/chat_models.dart';
import '../../domain/host_profile.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../theme/app_theme.dart';

class ChatDrawer extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback onClose;
  final VoidCallback onNewChat;
  final ValueChanged<String> onSelectConversation;
  final ValueChanged<HostProfile> onSelectHost;
  final VoidCallback onOpenSettings;

  const ChatDrawer({
    super.key,
    required this.connection,
    required this.chat,
    required this.onClose,
    required this.onNewChat,
    required this.onSelectConversation,
    required this.onSelectHost,
    required this.onOpenSettings,
  });

  @override
  State<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends State<ChatDrawer> {
  final _search = TextEditingController();
  String _query = '';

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
        !widget.chat.running &&
        !widget.connection.busy &&
        widget.connection.selectedAgent != null &&
        widget.connection.verifiedHost != null;

    final filteredChats = widget.chat.sortedConversations.where((c) {
      if (_query.isEmpty) return true;
      final haystack = '${c.title} ${c.agentTitle ?? ''} ${c.hostKey ?? ''}'
          .toLowerCase();
      return haystack.contains(_query);
    }).toList();

    final filteredHosts = widget.connection.savedHosts.values.where((h) {
      if (_query.isEmpty) return true;
      return '${h.host} ${h.user}'.toLowerCase().contains(_query);
    }).toList();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: colors.primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.hostsAndChats,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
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
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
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
                      protocolLabel: protocolDisplayName(l10n, item.protocol),
                      subtitle: item.hostKey ?? l10n.viewLocalConversation,
                      deleteTooltip: l10n.deleteLocalChatTooltip,
                      onTap: () {
                        widget.onClose();
                        widget.onSelectConversation(item.id);
                      },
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
                  _SectionLabel(label: l10n.drawerHostsHeader),
                  for (final host in filteredHosts)
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        Icons.dns_outlined,
                        size: 20,
                        color: widget.connection.verifiedHost?.hostKey ==
                                host.hostKey
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      title: Text(
                        host.host,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        '${host.user}:${host.port}',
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
            padding: const EdgeInsets.all(10),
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
                    ? l10n.currentHostLabel(widget.connection.verifiedHost!.host)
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
  final String protocolLabel;
  final String subtitle;
  final String deleteTooltip;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ConversationTile({
    required this.record,
    required this.selected,
    required this.protocolLabel,
    required this.subtitle,
    required this.deleteTooltip,
    required this.onTap,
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
      leading: Icon(
        _iconForProtocol(record.protocol),
        size: 18,
        color: selected ? colors.primary : colors.onSurfaceVariant,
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              protocolLabel,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 10,
              ),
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
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        tooltip: deleteTooltip,
        onPressed: onDelete,
      ),
      onTap: onTap,
    );
  }

  IconData _iconForProtocol(BackendProtocol protocol) => switch (protocol) {
    BackendProtocol.acp => Icons.auto_awesome_outlined,
    BackendProtocol.codexJsonl => Icons.terminal_rounded,
    BackendProtocol.claudeStreamJson => Icons.psychology_outlined,
  };
}
