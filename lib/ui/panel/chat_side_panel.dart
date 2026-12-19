import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';

import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../../state/interface_prefs_controller.dart';
import 'chat_side_panel_registry.dart';
import 'panel_widgets.dart';

/// General-purpose, extensible right-side conversation panel.
///
/// Renders registered panes from [registry] (defaulting to
/// [ChatSidePanelRegistry.standard]) inside either:
/// - the right-swipe frosted drawer on phones (`QuickPanelScaffold`), or
/// - the persistent right sidebar on wide tablet layouts.
///
/// New capabilities (MCP, Skills, Subagents, Memory, custom Agent tools, etc.)
/// plug in cleanly via [ChatSidePanelRegistry.standard] or `.extend(...)`
/// without modifying this host widget.
class ChatSidePanel extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final InterfacePrefsController? interfacePrefs;
  final ChatSidePanelRegistry? registry;
  final String? initialPaneId;
  final String? activeCwdOverride;
  final List<QuickPanelItem> quickItems;
  final bool isCompactDrawer;

  final VoidCallback? onClose;
  final ValueChanged<QuickPanelItem>? onSelectQuickItem;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenGit;
  final VoidCallback? onOpenHandoff;
  final VoidCallback? onOpenExport;
  final VoidCallback? onOpenUsage;
  final VoidCallback? onOpenRemoteSessions;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onCompactContext;
  final VoidCallback? onNewChat;

  const ChatSidePanel({
    super.key,
    required this.connection,
    required this.chat,
    this.interfacePrefs,
    this.registry,
    this.initialPaneId,
    this.activeCwdOverride,
    this.quickItems = const [],
    this.isCompactDrawer = true,
    this.onClose,
    this.onSelectQuickItem,
    this.onOpenFiles,
    this.onOpenTerminal,
    this.onOpenGit,
    this.onOpenHandoff,
    this.onOpenExport,
    this.onOpenUsage,
    this.onOpenRemoteSessions,
    this.onOpenInventory,
    this.onOpenSettings,
    this.onCompactContext,
    this.onNewChat,
  });

  @override
  State<ChatSidePanel> createState() => _ChatSidePanelState();
}

class _ChatSidePanelState extends State<ChatSidePanel> {
  late final ChatSidePanelRegistry _defaultRegistry =
      ChatSidePanelRegistry.standard();
  late String _selectedPaneId =
      widget.initialPaneId ?? ChatSidePanelRegistry.overviewPaneId;

  ChatSidePanelRegistry get _registry => widget.registry ?? _defaultRegistry;

  void _selectPane(String paneId) {
    if (_selectedPaneId == paneId) return;
    setState(() => _selectedPaneId = paneId);
  }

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
      widget.chat.renameConversation(conv.id, next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[
      widget.connection,
      widget.chat,
      if (widget.interfacePrefs != null) widget.interfacePrefs!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final colors = Theme.of(context).colorScheme;
        final conv = widget.chat.activeConversation;
        final cwd =
            widget.activeCwdOverride ??
            conv?.cwd ??
            widget.connection.selectedAgent?.cwd ??
            '/';
        final metrics = ConversationContextMetrics.fromConversation(conv);
        final quickItems = widget.quickItems.isNotEmpty
            ? widget.quickItems
            : (widget.interfacePrefs?.quickPanelItems ?? const []);

        final panelCtx = ChatSidePanelContext(
          connection: widget.connection,
          chat: widget.chat,
          conversation: conv,
          metrics: metrics,
          interfacePrefs: widget.interfacePrefs,
          quickItems: quickItems,
          activeCwd: cwd,
          selectedPaneId: _selectedPaneId,
          isCompactDrawer: widget.isCompactDrawer,
          onSelectPane: _selectPane,
          onClose: widget.onClose,
          onSelectQuickItem: widget.onSelectQuickItem,
          onOpenFiles: widget.onOpenFiles,
          onOpenTerminal: widget.onOpenTerminal,
          onOpenGit: widget.onOpenGit,
          onOpenHandoff: widget.onOpenHandoff,
          onOpenExport: widget.onOpenExport,
          onOpenUsage: widget.onOpenUsage,
          onOpenRemoteSessions: widget.onOpenRemoteSessions,
          onOpenInventory: widget.onOpenInventory,
          onOpenSettings: widget.onOpenSettings,
          onCompactContext: widget.onCompactContext,
          onNewChat: widget.onNewChat,
          onRenameConversation: _renameConversation,
        );

        final panes = _registry.visiblePanes(panelCtx);
        final activePane =
            panes.where((p) => p.id == _selectedPaneId).firstOrNull ??
            (panes.isNotEmpty ? panes.first : null);
        final activePaneId =
            activePane?.id ?? ChatSidePanelRegistry.overviewPaneId;

        final headerTitle = conv?.agentTitle?.isNotEmpty == true
            ? conv!.agentTitle!
            : (widget.connection.selectedAgent?.title ??
                  l10n.conversationDetailsTitle);

        return SafeArea(
          left: false,
          child: Column(
            key: const Key('chatSidePanelRoot'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Panel header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: PlatformIcon(
                        Icons.auto_awesome_rounded,
                        size: 18,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        headerTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (widget.onNewChat != null &&
                        widget.connection.verifiedHost != null &&
                        widget.connection.selectedAgent != null)
                      IconButton(
                        key: const Key('sidePanelNewChatBtn'),
                        tooltip: l10n.newChat,
                        icon: const PlatformIcon(
                          Icons.edit_square,
                          size: UiMetrics.action,
                        ),
                        onPressed: () {
                          if (widget.isCompactDrawer) widget.onClose?.call();
                          widget.onNewChat?.call();
                        },
                      ),
                    if (widget.onClose != null)
                      IconButton(
                        key: const Key('sidePanelCloseBtn'),
                        icon: const PlatformIcon(
                          Icons.close_rounded,
                          size: UiMetrics.action,
                        ),
                        onPressed: widget.onClose,
                      ),
                  ],
                ),
              ),

              // Extensible horizontal pane chip selector
              if (panes.length > 1)
                SingleChildScrollView(
                  key: const Key('sidePanelTabStrip'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Row(
                    children: [
                      for (var i = 0; i < panes.length; i++) ...[
                        PanelChip(
                          key: Key('sidePanelTab_${panes[i].id}'),
                          icon: panes[i].icon,
                          label: panes[i].labelBuilder(l10n),
                          badge: panes[i].badgeBuilder?.call(panelCtx),
                          selected: panes[i].id == activePaneId,
                          onTap: () => _selectPane(panes[i].id),
                        ),
                        if (i < panes.length - 1) const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),

              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.3),
              ),

              // Active pane body
              Expanded(
                child: PrimaryScrollController.none(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: activePane == null
                        ? const SizedBox.shrink()
                        : KeyedSubtree(
                            key: ValueKey(
                              '${conv?.id ?? 'none'}/$activePaneId',
                            ),
                            child: activePane.builder(context, panelCtx),
                          ),
                  ),
                ),
              ),

              // Persistent customizable shortcut footer
              if (widget.onSelectQuickItem != null && quickItems.isNotEmpty)
                PanelShortcutBar(
                  items: quickItems,
                  onSelect: (item) {
                    if (widget.isCompactDrawer) widget.onClose?.call();
                    widget.onSelectQuickItem!(item);
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}
