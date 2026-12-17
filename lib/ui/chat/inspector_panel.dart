import 'package:flutter/material.dart';

import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../chat/blocks/diff_viewer_page.dart';
import '../chat/model_effort_sheet.dart';
import '../theme/app_theme.dart';

/// Conversation Inspector panel — displayed as a right-edge slide-over sheet
/// on phones or as a persistent right column on expanded tablet layouts.
class ConversationInspector extends StatelessWidget {
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenGit;
  final VoidCallback? onOpenExport;
  final VoidCallback? onOpenHandoff;
  final VoidCallback? onOpenUsage;
  final VoidCallback? onClose;

  const ConversationInspector({
    super.key,
    required this.connection,
    required this.chat,
    this.onOpenTerminal,
    this.onOpenFiles,
    this.onOpenGit,
    this.onOpenExport,
    this.onOpenHandoff,
    this.onOpenUsage,
    this.onClose,
  });

  Future<void> _renameConversation(
    BuildContext context,
    ConversationRecord conv,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: conv.title);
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
      chat.renameConversation(conv.id, next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([connection, chat]),
      builder: (context, _) {
        final conv = chat.activeConversation;
        if (conv == null) {
          return SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.noActiveConversation,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          );
        }

        final diffs = conv.allDiffs;
        final totalTurns = conv.entries.where((e) => e.isUser).length;
        final totalSec = (conv.totalElapsedMs / 1000).toStringAsFixed(1);
        final cwd = conv.cwd ?? connection.selectedAgent?.cwd ?? '/';

        return SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.analytics_outlined,
                      size: 20,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.conversationDetailsTitle,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (onClose != null)
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: onClose,
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    // Title + rename
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _renameConversation(context, conv),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 4,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                conv.title,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Stats grid
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _StatChip(
                          label: l10n.turnsCountLabel,
                          value: '$totalTurns',
                        ),
                        _StatChip(
                          label: l10n.toolCallsCountLabel,
                          value: '${conv.totalToolCalls}',
                        ),
                        _StatChip(
                          label: l10n.changedFilesCountLabel,
                          value: '${diffs.length}',
                        ),
                        _StatChip(
                          label: l10n.elapsedTimeLabel,
                          value: '${totalSec}s',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Quick workspace actions
                    Row(
                      children: [
                        if (onOpenFiles != null)
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: onOpenFiles,
                              icon: const Icon(
                                Icons.folder_open_outlined,
                                size: 17,
                              ),
                              label: Text(l10n.workspaceFilesShort),
                            ),
                          ),
                        if (onOpenFiles != null && onOpenTerminal != null)
                          const SizedBox(width: 8),
                        if (onOpenTerminal != null)
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: onOpenTerminal,
                              icon: const Icon(Icons.terminal_rounded, size: 17),
                              label: Text(l10n.terminalTitle),
                            ),
                          ),
                      ],
                    ),
                    if (onOpenExport != null ||
                        onOpenHandoff != null ||
                        onOpenUsage != null ||
                        onOpenGit != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (onOpenGit != null)
                            OutlinedButton.icon(
                              onPressed: onOpenGit,
                              icon: const Icon(
                                Icons.call_split_rounded,
                                size: 17,
                              ),
                              label: Text(l10n.gitWorkspaceTitle),
                            ),
                          if (onOpenHandoff != null)
                            OutlinedButton.icon(
                              onPressed: onOpenHandoff,
                              icon: const Icon(
                                Icons.swap_calls_rounded,
                                size: 17,
                              ),
                              label: Text(l10n.handoffTitle),
                            ),
                          if (onOpenUsage != null)
                            OutlinedButton.icon(
                              onPressed: onOpenUsage,
                              icon: const Icon(
                                Icons.data_usage_rounded,
                                size: 17,
                              ),
                              label: Text(l10n.usageSheetTitle),
                            ),
                          if (onOpenExport != null)
                            OutlinedButton.icon(
                              onPressed: onOpenExport,
                              icon: const Icon(
                                Icons.ios_share_rounded,
                                size: 17,
                              ),
                              label: Text(l10n.exportConversationAction),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    // Context & quick switches
                    _InspectorSectionTitle(l10n.sessionContextHeader),
                    _KeyValueTile(
                      label: l10n.hostLabel,
                      value: conv.hostKey ?? '-',
                    ),
                    _KeyValueTile(label: l10n.workspaceLabel, value: cwd),
                    _KeyValueTile(
                      label: l10n.backendLabel,
                      value:
                          '${conv.agentTitle ?? '-'} (${protocolDisplayName(l10n, conv.protocol)})',
                    ),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.modelSheetTitle),
                      subtitle: Text(
                        '${connection.currentCapabilities.currentModelId ?? conv.modelId ?? 'default'}'
                        '${(connection.currentCapabilities.currentEffortId ?? conv.effortId) != null ? ' · ${connection.currentCapabilities.currentEffortId ?? conv.effortId}' : ''}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showModelEffortSheet(
                        context,
                        connection: connection,
                      ),
                    ),
                    if (diffs.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _InspectorSectionTitle(
                        '${l10n.changedFilesCountLabel} (${diffs.length})',
                      ),
                      for (final diff in diffs)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.difference_outlined,
                            size: 18,
                          ),
                          title: Text(
                            diff.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                          trailing: Text(
                            '+${diff.addedLines} -${diff.removedLines}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DiffViewerPage(diffs: [diff]),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;

  const _StatChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectorSectionTitle extends StatelessWidget {
  final String title;
  const _InspectorSectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          letterSpacing: 0.8,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _KeyValueTile extends StatelessWidget {
  final String label;
  final String value;

  const _KeyValueTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
