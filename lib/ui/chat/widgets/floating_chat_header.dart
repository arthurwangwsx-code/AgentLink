import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';

/// Floating glassmorphic pill header for ChatPage:
/// `(≡) (Title / ● Connected · host · SSH)   (Model ⌄) (New/Settings)`
/// All controls remain interactive even while conversations are running!
class FloatingChatHeader extends StatelessWidget {
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback onOpenDrawer;
  final VoidCallback onTapStatusPill;
  final VoidCallback onOpenModelSheet;
  final VoidCallback onNewChat;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenQuickPanel;
  final VoidCallback? onToggleSearch;

  const FloatingChatHeader({
    super.key,
    required this.connection,
    required this.chat,
    required this.onOpenDrawer,
    required this.onTapStatusPill,
    required this.onOpenModelSheet,
    required this.onNewChat,
    required this.onOpenSettings,
    this.onOpenQuickPanel,
    this.onToggleSearch,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pillFill = dark
        ? Colors.white.withValues(alpha: 0.065)
        : colors.surfaceContainerLow;
    final pillBorder = BorderSide(
      color: colors.outlineVariant.withValues(alpha: dark ? 0.28 : 0.55),
      width: 0.7,
    );

    final online = chat.isActiveConversationOnline;
    final activeConv = chat.activeConversation;
    final host = connection.verifiedHost;
    final displayHostLabel =
        chat.hostLabelFor(activeConv) ?? host?.displayLabel;
    final agent = connection.selectedAgent;
    final title = (activeConv != null && chat.entries.isNotEmpty)
        ? activeConv.title
        : l10n.headerNewChatTitle;
    final String statusText;
    final Color statusDotColor;
    if (connection.isAutoReconnecting) {
      final targetLabel =
          connection.hostDisplayLabel(connection.reconnectHostKey) ??
          displayHostLabel ??
          l10n.hostLabel;
      statusText = l10n.headerReconnectingLine(
        connection.reconnectAttempt.clamp(1, connection.reconnectMaxAttempts),
        connection.reconnectMaxAttempts,
        targetLabel,
      );
      statusDotColor = Colors.amber.shade500;
    } else if (online && displayHostLabel != null) {
      statusText = l10n.headerConnectedLine(displayHostLabel);
      statusDotColor = const Color(0xFF4ADE80);
    } else if (connection.reconnectExhausted && displayHostLabel != null) {
      statusText = l10n.headerReconnectFailedLine(displayHostLabel);
      statusDotColor = colors.error;
    } else if (host != null &&
        (activeConv?.hostKey == null || activeConv?.hostKey == host.hostKey)) {
      statusText = l10n.headerConnectedLine(host.displayLabel);
      statusDotColor = Colors.amber.shade500;
    } else if (displayHostLabel != null) {
      statusText = l10n.headerOfflineHostLine(displayHostLabel);
      statusDotColor = colors.outline;
    } else {
      statusText = l10n.headerDisconnectedLine;
      statusDotColor = colors.outline;
    }
    final modelLabel =
        connection.currentCapabilities.currentModelLabel ??
        activeConv?.modelId ??
        l10n.modelChipDefault;
    final runningBg = chat.runningCount;

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Row(
          children: [
            // Circular Menu Key (ALWAYS enabled even while streaming!)
            _GlassCircleButton(
              buttonKey: const Key('historyOpen'),
              tooltip: l10n.hostsAndChats,
              fill: pillFill,
              border: pillBorder,
              onTap: onOpenDrawer,
              badgeCount: runningBg > 0 ? runningBg : null,
              icon: Icons.menu_rounded,
            ),
            const SizedBox(width: 8),

            // Dual-line Title + Status Pill
            Expanded(
              flex: 5,
              child: Material(
                color: pillFill,
                shape: StadiumBorder(side: pillBorder),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const Key('agentStatusPill'),
                  onTap: onTapStatusPill,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(fontWeight: FontWeight.w600, height: 1.2),
                        ),
                        const SizedBox(height: 1),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: statusDotColor,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontSize: 10.5,
                                      height: 1.2,
                                      color: colors.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // Model Selector Pill
            Flexible(
              flex: 4,
              child: Material(
                color: pillFill,
                shape: StadiumBorder(side: pillBorder),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const Key('headerModelPill'),
                  onTap: onOpenModelSheet,
                  child: SizedBox(
                    height: 44,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              modelLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),

            // Search button when chat has messages
            if (chat.entries.isNotEmpty && onToggleSearch != null) ...[
              _GlassCircleButton(
                buttonKey: const Key('inChatSearchAction'),
                tooltip: l10n.inChatSearchHint,
                fill: pillFill,
                border: pillBorder,
                onTap: onToggleSearch!,
                icon: Icons.search_rounded,
              ),
              const SizedBox(width: 6),
            ],

            // Far-right primary circular button: ALWAYS enabled!
            // New Chat when connected to a host/agent, else Settings.
            if (agent != null && host != null)
              _GlassCircleButton(
                buttonKey: const Key('newChatAction'),
                tooltip: l10n.newChat,
                fill: pillFill,
                border: pillBorder,
                onTap: onNewChat,
                icon: Icons.edit_square,
              )
            else
              _GlassCircleButton(
                buttonKey: const Key('settingsHeaderAction'),
                tooltip: l10n.settingsTitle,
                fill: pillFill,
                border: pillBorder,
                onTap: onOpenSettings,
                icon: Icons.tune_rounded,
              ),
          ],
        ),
      ),
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  final Key? buttonKey;
  final String tooltip;
  final Color fill;
  final BorderSide border;
  final VoidCallback onTap;
  final IconData icon;
  final int? badgeCount;

  const _GlassCircleButton({
    this.buttonKey,
    required this.tooltip,
    required this.fill,
    required this.border,
    required this.onTap,
    required this.icon,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: fill,
            shape: CircleBorder(side: border),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: buttonKey,
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(icon, size: 20, color: colors.onSurface),
              ),
            ),
          ),
          if (badgeCount != null && badgeCount! > 0)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badgeCount',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
