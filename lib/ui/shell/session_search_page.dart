import 'package:flutter/material.dart';

import 'history_picker.dart';
import '../../runtime/recall.dart';

import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../theme/app_theme.dart';

/// Full-text search across active and archived conversations (titles + bodies)
/// with one-tap Restore & Open for archived entries.
class SessionSearchPage extends StatefulWidget {
  final ChatController chat;
  final ValueChanged<String> onOpenConversation;

  const SessionSearchPage({
    super.key,
    required this.chat,
    required this.onOpenConversation,
  });

  @override
  State<SessionSearchPage> createState() => _SessionSearchPageState();
}

class _SessionSearchPageState extends State<SessionSearchPage> {
  final _query = TextEditingController();
  bool _includeArchived = true;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String _matchSnippet(ConversationRecord conv, String query) {
    final lower = query.trim().toLowerCase();
    if (lower.isEmpty) {
      return conv.entries.isEmpty
          ? (conv.cwd ?? conv.hostKey ?? '')
          : conv.entries.last.body.replaceAll('\n', ' ');
    }
    for (final msg in conv.entries.reversed) {
      final body = Recall.messageText(msg);
      final idx = body.toLowerCase().indexOf(lower);
      if (idx >= 0) {
        final start = (idx - 24).clamp(0, body.length);
        final end = (idx + lower.length + 60).clamp(0, body.length);
        return body.substring(start, end).replaceAll('\n', ' ');
      }
    }
    return conv.cwd ?? conv.hostKey ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.chat,
      builder: (context, _) {
        final results = widget.chat.filteredConversations(
          query: _query.text,
          includeArchived: _includeArchived,
        );
        return Scaffold(
          appBar: AppBar(
            title: TextField(
              key: const Key('sessionSearchInput'),
              controller: _query,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: l10n.searchChatsAndMessagesHint,
                border: InputBorder.none,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.manage_search),
                tooltip: l10n.searchChatsAndMessagesHint,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (c) => HistoryPicker(
                      widget.chat,
                      initial: _query.text,
                      open: (id) {
                        Navigator.pop(c);
                        if (widget.chat.conversations[id]?.isArchived == true) {
                          widget.chat.unarchiveConversation(id, open: true);
                        }
                        widget.onOpenConversation(id);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ),
              ),
              if (_query.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    _query.clear();
                    setState(() {});
                  },
                ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    FilterChip(
                      selected: _includeArchived,
                      label: Text(l10n.showArchivedLabel),
                      onSelected: (v) => setState(() => _includeArchived = v),
                    ),
                    const Spacer(),
                    Text(
                      '${results.length}',
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: results.isEmpty
                    ? Center(
                        child: Text(
                          l10n.noMatchingChats,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        itemCount: results.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final conv = results[index];
                          final snippet = _matchSnippet(conv, _query.text);
                          return ListTile(
                            leading: Icon(
                              conv.isArchived
                                  ? Icons.archive_outlined
                                  : conv.isPinned
                                  ? Icons.push_pin_rounded
                                  : Icons.chat_bubble_outline_rounded,
                              size: 20,
                              color: conv.isArchived
                                  ? colors.onSurfaceVariant
                                  : colors.primary,
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    conv.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  protocolDisplayName(l10n, conv.protocol),
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              snippet,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: conv.isArchived
                                ? TextButton(
                                    onPressed: () {
                                      widget.chat.unarchiveConversation(
                                        conv.id,
                                        open: true,
                                      );
                                      widget.onOpenConversation(conv.id);
                                      Navigator.of(context).pop();
                                    },
                                    child: Text(l10n.restoreAction),
                                  )
                                : null,
                            onTap: () {
                              final hit = Recall.history([
                                conv,
                              ], _query.text).firstOrNull;
                              if (_query.text.isNotEmpty &&
                                  hit?['index'] != null) {
                                widget.chat.searchTarget = (
                                  conv.id,
                                  hit!['index'] as int,
                                );
                              }
                              if (conv.isArchived) {
                                widget.chat.unarchiveConversation(
                                  conv.id,
                                  open: true,
                                );
                              }
                              widget.onOpenConversation(conv.id);
                              Navigator.of(context).pop();
                            },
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
