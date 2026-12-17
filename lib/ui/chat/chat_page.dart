import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../theme/app_theme.dart';
import 'reply_text.dart';

class ChatPage extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final TextEditingController inputController;
  final VoidCallback onOpenDrawer;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenQuickConnect;
  final VoidCallback onNewChat;
  final VoidCallback onConnectOrSetup;

  const ChatPage({
    super.key,
    required this.connection,
    required this.chat,
    required this.inputController,
    required this.onOpenDrawer,
    required this.onOpenSettings,
    this.onOpenQuickConnect,
    required this.onNewChat,
    required this.onConnectOrSetup,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scroll = ScrollController();
  bool _showScrollToBottom = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final away = _scroll.position.extentAfter > 160;
    if (away != _showScrollToBottom) {
      setState(() => _showScrollToBottom = away);
    }
  }

  void _scrollToBottom({bool animated = true}) {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    if (animated) {
      _scroll.animateTo(
        max,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    } else {
      _scroll.jumpTo(max);
    }
  }

  void _autoScrollIfNearBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.position.extentAfter < 140) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final text = widget.inputController.text.trim();
    if (text.isEmpty) return;
    widget.inputController.clear();
    _autoScrollIfNearBottom();
    await widget.chat.sendMessage(text, onStreamTick: _autoScrollIfNearBottom);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final conn = widget.connection;
    final chat = widget.chat;
    final online = conn.isAgentOnline;
    final agent = conn.selectedAgent;
    final activeTitle =
        agent?.title ?? chat.activeConversation?.title ?? l10n.connectYourAgent;
    final latency = conn.latency;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('historyOpen'),
          tooltip: l10n.hostsAndChats,
          onPressed: chat.running ? null : widget.onOpenDrawer,
          icon: const Icon(Icons.menu_rounded),
        ),
        title: InkWell(
          key: const Key('agentStatusPill'),
          borderRadius: BorderRadius.circular(20),
          onTap: chat.running
              ? null
              : (widget.onOpenQuickConnect ?? widget.onOpenSettings),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StatusDot(
                  online: online,
                  verified: conn.isSshVerified,
                  busy: conn.busy,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    activeTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (agent != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      protocolDisplayName(l10n, agent.protocol),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (latency != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    l10n.latencyMs(latency.rttMs),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: _latencyColor(latency.rttMs, colors),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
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
        actions: [
          if (agent != null && conn.verifiedHost != null)
            IconButton(
              key: const Key('newChatAction'),
              icon: const Icon(Icons.edit_square, size: 20),
              tooltip: l10n.newChat,
              onPressed: chat.running ? null : widget.onNewChat,
            )
          else
            IconButton(
              key: const Key('settingsHeaderAction'),
              icon: const Icon(Icons.tune_rounded, size: 20),
              tooltip: l10n.settingsTitle,
              onPressed: chat.running ? null : widget.onOpenSettings,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (chat.archiveIssue || conn.storageIssue)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Material(
                  color: colors.errorContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: colors.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.archiveIssueBanner,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!online || conn.errorStage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          online
                              ? Icons.check_circle_outline_rounded
                              : Icons.link_rounded,
                          size: 20,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                explainStage(l10n, conn.statusStage),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(fontWeight: FontWeight.w500),
                              ),
                              if (conn.verifiedHost != null)
                                Text(
                                  conn.verifiedHost!.host,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                            ],
                          ),
                        ),
                        if (conn.busy)
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else if (!online)
                          FilledButton.tonal(
                            key: const Key('connect'),
                            onPressed: widget.onConnectOrSetup,
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            child: Text(
                              agent == null
                                  ? l10n.setUpAction
                                  : l10n.connectAction,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Stack(
                children: [
                  if (chat.entries.isEmpty)
                    _EmptyWorkspace(
                      title: l10n.emptyChatTitle,
                      subtitle: l10n.emptyChatSubtitle,
                      actionLabel: agent == null
                          ? l10n.emptyChatAction
                          : l10n.connectAction,
                      showAction: !online,
                      onAction: widget.onConnectOrSetup,
                    )
                  else
                    ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      itemCount: chat.entries.length,
                      itemBuilder: (context, index) {
                        final message = chat.entries[index];
                        final isStreamingLast =
                            chat.running &&
                            !message.isUser &&
                            index == chat.entries.length - 1;
                        return _MessageRow(
                          message: message,
                          isStreamingLast: isStreamingLast,
                          streamingNotifier: chat.streamingText,
                          waitingLabel: l10n.waitingReply,
                          copyTooltip: l10n.copyMessage,
                        );
                      },
                    ),
                  if (_showScrollToBottom)
                    Positioned(
                      right: 16,
                      bottom: 12,
                      child: FloatingActionButton.small(
                        key: const Key('scrollToBottom'),
                        tooltip: l10n.scrollToBottomTooltip,
                        onPressed: () => _scrollToBottom(),
                        child: const Icon(Icons.arrow_downward_rounded),
                      ),
                    ),
                ],
              ),
            ),
            _ComposerBar(
              controller: widget.inputController,
              enabled: online,
              running: chat.running,
              hintText: online
                  ? l10n.messagePlaceholder
                  : l10n.connectBeforeMessaging,
              sendTooltip: l10n.sendTooltip,
              stopTooltip: l10n.stopTooltip,
              onChanged: chat.scheduleDraftSave,
              onSend: _send,
              onStop: chat.stopGeneration,
            ),
          ],
        ),
      ),
    );
  }

  Color _latencyColor(int ms, ColorScheme colors) {
    if (ms < 140) return Colors.green.shade600;
    if (ms < 400) return Colors.amber.shade700;
    return colors.error;
  }
}

class _StatusDot extends StatelessWidget {
  final bool online;
  final bool verified;
  final bool busy;

  const _StatusDot({
    required this.online,
    required this.verified,
    required this.busy,
  });

  @override
  Widget build(BuildContext context) {
    final color = online
        ? Colors.green.shade500
        : busy || verified
        ? Colors.amber.shade600
        : Theme.of(context).colorScheme.outline;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _EmptyWorkspace extends StatelessWidget {
  final String title;
  final String subtitle;
  final String actionLabel;
  final bool showAction;
  final VoidCallback onAction;

  const _EmptyWorkspace({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.showAction,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 28,
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              if (showAction) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.cable_rounded, size: 18),
                  label: Text(actionLabel),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  final ChatMessage message;
  final bool isStreamingLast;
  final ValueNotifier<String> streamingNotifier;
  final String waitingLabel;
  final String copyTooltip;

  const _MessageRow({
    required this.message,
    required this.isStreamingLast,
    required this.streamingNotifier,
    required this.waitingLabel,
    required this.copyTooltip,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: const EdgeInsets.only(bottom: 16, left: 40),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 15),
          child: SelectableText(
            message.body,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colors.onPrimaryContainer,
              height: 1.45,
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 680),
        margin: const EdgeInsets.only(bottom: 18, right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isStreamingLast)
              ValueListenableBuilder<String>(
                valueListenable: streamingNotifier,
                builder: (context, liveText, _) {
                  final text = liveText.isEmpty ? message.body : liveText;
                  return ReplyText(
                    text.isEmpty ? waitingLabel : text,
                    streaming: true,
                  );
                },
              )
            else
              ReplyText(message.body, streaming: false),
            if (!isStreamingLast && message.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: IconButton(
                  tooltip: copyTooltip,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  icon: Icon(
                    Icons.copy_all_rounded,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: message.body));
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ComposerBar extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final bool running;
  final String hintText;
  final String sendTooltip;
  final String stopTooltip;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;
  final VoidCallback onStop;

  const _ComposerBar({
    required this.controller,
    required this.enabled,
    required this.running,
    required this.hintText,
    required this.sendTooltip,
    required this.stopTooltip,
    required this.onChanged,
    required this.onSend,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('chatInput'),
                controller: controller,
                onChanged: onChanged,
                enabled: enabled,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: hintText,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: IconButton.filled(
                key: const Key('chatSend'),
                tooltip: running ? stopTooltip : sendTooltip,
                onPressed: running
                    ? onStop
                    : enabled
                    ? onSend
                    : null,
                icon: Icon(
                  running ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                  size: 20,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
