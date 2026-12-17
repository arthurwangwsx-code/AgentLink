import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/attachment_models.dart';
import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../../state/interface_prefs_controller.dart';
import '../theme/app_theme.dart';
import 'blocks/artifacts_strip.dart';
import 'blocks/diff_viewer_page.dart';
import 'blocks/interactive_cards.dart';
import 'blocks/question_card.dart';
import 'blocks/tool_rows.dart';
import 'composer/composer_bar.dart';
import 'dock/task_timeline_dock.dart';
import 'model_effort_sheet.dart';
import 'reply_text.dart';
import 'share/local_export_sheet.dart';
import 'widgets/chat_permission_sheet.dart';
import 'widgets/empty_actions.dart';
import 'widgets/floating_chat_header.dart';
import 'widgets/image_gallery.dart';
import 'widgets/in_chat_search_bar.dart';

class ChatPage extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final TextEditingController inputController;
  final VoidCallback onOpenDrawer;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenQuickConnect;
  final VoidCallback onNewChat;
  final VoidCallback onConnectOrSetup;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenGit;
  final VoidCallback? onOpenInspector;
  final VoidCallback? onOpenHandoff;
  final VoidCallback? onOpenUsage;
  final VoidCallback? onOpenQuickPanel;
  final VoidCallback? onDictate;
  final InterfacePrefsController? interfacePrefs;
  final bool hardwareEnterSends;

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
    this.onOpenTerminal,
    this.onOpenFiles,
    this.onOpenGit,
    this.onOpenInspector,
    this.onOpenHandoff,
    this.onOpenUsage,
    this.onOpenQuickPanel,
    this.onDictate,
    this.interfacePrefs,
    this.hardwareEnterSends = false,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scroll = ScrollController();
  final _inChatSearch = TextEditingController();
  bool _showScrollToBottom = false;
  bool _userDetachedFromBottom = false;
  bool _showInChatSearch = false;
  int _activeMatchPos = 0;

  List<int> _computeSearchMatches(List<ChatMessage> entries, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final out = <int>[];
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].body.toLowerCase().contains(q)) {
        out.add(i);
      }
    }
    return out;
  }

  List<TaskStepItem> _extractLatestTaskSteps(ChatController chat) {
    final planText = chat.pendingPlanReview?.planMarkdown;
    if (planText != null) {
      final steps = extractTaskStepsFromMarkdown(planText);
      if (steps.length >= 2) return steps;
    }
    for (var i = chat.entries.length - 1; i >= 0; i--) {
      final msg = chat.entries[i];
      if (!msg.isUser && msg.body.isNotEmpty) {
        final steps = extractTaskStepsFromMarkdown(msg.body);
        if (steps.length >= 2) return steps;
        break;
      }
    }
    return const [];
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final extentAfter = _scroll.position.extentAfter;
    final away = extentAfter > 160;
    if (extentAfter <= 40 && _userDetachedFromBottom) {
      _userDetachedFromBottom = false;
    }
    if (away != _showScrollToBottom) {
      setState(() => _showScrollToBottom = away);
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification && _scroll.hasClients) {
      final extentAfter = _scroll.position.extentAfter;
      if (extentAfter > 80) {
        _userDetachedFromBottom = true;
      } else if (extentAfter <= 40) {
        _userDetachedFromBottom = false;
      }
    }
    return false;
  }

  void _scrollToBottom({bool animated = true}) {
    if (!_scroll.hasClients) return;
    _userDetachedFromBottom = false;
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
    if (_userDetachedFromBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients &&
          !_userDetachedFromBottom &&
          _scroll.position.extentAfter < 140) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final text = widget.inputController.text.trim();
    if (text.isEmpty && widget.chat.pendingAttachments.isEmpty) return;
    // Direct-answer shortcut when exactly one pending question is active.
    if (widget.chat.pendingQuestion != null &&
        widget.chat.pendingPermission == null &&
        widget.chat.pendingAttachments.isEmpty &&
        text.isNotEmpty) {
      widget.inputController.clear();
      await widget.chat.answerQuestion([text]);
      return;
    }
    widget.inputController.clear();
    _userDetachedFromBottom = false;
    _autoScrollIfNearBottom();
    await widget.chat.sendMessage(text, onStreamTick: _autoScrollIfNearBottom);
  }

  Future<void> _interruptAndSend() async {
    final text = widget.inputController.text.trim();
    if (text.isEmpty && widget.chat.pendingAttachments.isEmpty) return;
    widget.inputController.clear();
    _autoScrollIfNearBottom();
    await widget.chat.interruptAndSend(
      text,
      onStreamTick: _autoScrollIfNearBottom,
    );
  }

  Future<void> _editAndResendDialog(
    BuildContext context,
    int messageIndex,
    String initialBody,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: initialBody);
    final edited = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.editAndResendAction),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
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
    if (edited != null && edited.isNotEmpty) {
      await widget.chat.editAndResend(
        messageIndex,
        edited,
        onStreamTick: _autoScrollIfNearBottom,
      );
    }
  }

  void _openModelSheet() {
    showModelEffortSheet(context, connection: widget.connection);
  }

  Future<void> _openPermissionSheet() async {
    final chosen = await showChatPermissionSheet(
      context,
      current: widget.chat.activePermissionPreset,
      defaultPreset:
          widget.interfacePrefs?.defaultChatPermission ??
          ChatPermissionPreset.workspaceEdit,
    );
    if (chosen != null) {
      widget.chat.setPermissionPreset(chosen);
    }
  }

  Future<void> _openCollabModeSheet() async {
    final l10n = AppLocalizations.of(context);
    final chosen = await showModalBottomSheet<ChatCollabMode>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ChatCollabMode.values)
              ListTile(
                title: Text(chatCollabModeLabel(l10n, mode)),
                trailing: widget.chat.activeChatMode == mode
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(ctx, mode),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      widget.chat.setChatMode(chosen);
    }
  }

  Widget _buildConnectionBanner(
    BuildContext context, {
    required AppLocalizations l10n,
    required ColorScheme colors,
    required ConnectionController conn,
    required ChatController chat,
    required bool online,
  }) {
    final agent = conn.selectedAgent;
    final hostLabel =
        connectionHostLabel(conn, chat) ?? l10n.hostLabel;

    if (conn.isAutoReconnecting) {
      final attempt = conn.reconnectAttempt.clamp(1, conn.reconnectMaxAttempts);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: Card(
          key: const Key('autoReconnectingBanner'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n.autoReconnectingBanner(
                      hostLabel,
                      attempt,
                      conn.reconnectMaxAttempts,
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (conn.reconnectExhausted) {
      final reason = explainStage(l10n, conn.statusStage);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: Material(
          key: const Key('autoReconnectFailedBanner'),
          color: colors.errorContainer.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 20,
                  color: colors.onErrorContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.autoReconnectFailedBanner(
                          conn.reconnectMaxAttempts,
                          reason,
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.onErrorContainer,
                        ),
                      ),
                      Text(
                        hostLabel,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onErrorContainer.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('retryReconnectButton'),
                  onPressed: widget.onConnectOrSetup,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: colors.onErrorContainer,
                  ),
                  child: Text(l10n.retryReconnectAction),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.hostSettingsAction,
                  icon: Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: colors.onErrorContainer,
                  ),
                  onPressed: widget.onOpenSettings,
                ),
              ],
            ),
          ),
        ),
      );
    }

    // When SSH host & agent are already ready (lazy session on send) and there
    // is no error, keep the chat header clean instead of nagging to tap Connect.
    if (!conn.busy &&
        conn.errorStage == null &&
        conn.isSshVerified &&
        agent != null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (connectionHostLabel(conn, chat) != null)
                      Text(
                        connectionHostLabel(conn, chat)!,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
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
                    agent == null ? l10n.setUpAction : l10n.connectAction,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String? connectionHostLabel(ConnectionController conn, ChatController chat) {
    if (conn.reconnectHostKey != null) {
      return conn.hostDisplayLabel(conn.reconnectHostKey);
    }
    return chat.hostLabelFor(chat.activeConversation) ??
        conn.verifiedHost?.displayLabel;
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _inChatSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final conn = widget.connection;
    final chat = widget.chat;
    final ip = widget.interfacePrefs;
    final online = chat.isActiveConversationOnline;
    final canStartTurn =
        online || (conn.isSshVerified && conn.selectedAgent != null);
    final agent = conn.selectedAgent;

    return Scaffold(
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              children: [
                FloatingChatHeader(
                  connection: conn,
                  chat: chat,
                  onOpenDrawer: widget.onOpenDrawer,
                  onTapStatusPill:
                      widget.onOpenQuickConnect ?? widget.onOpenSettings,
                  onOpenModelSheet: _openModelSheet,
                  onNewChat: widget.onNewChat,
                  onOpenSettings: widget.onOpenSettings,
                  onOpenQuickPanel: widget.onOpenQuickPanel,
                  onToggleSearch: chat.entries.isNotEmpty
                      ? () {
                          setState(() {
                            _showInChatSearch = !_showInChatSearch;
                            if (!_showInChatSearch) {
                              _inChatSearch.clear();
                              _activeMatchPos = 0;
                            }
                          });
                        }
                      : null,
                ),
                if (_showInChatSearch)
                  Builder(
                    builder: (context) {
                      final matches = _computeSearchMatches(
                        chat.entries,
                        _inChatSearch.text,
                      );
                      final safePos = matches.isEmpty
                          ? 0
                          : _activeMatchPos.clamp(0, matches.length - 1);
                      return InChatSearchBar(
                        controller: _inChatSearch,
                        matchCount: matches.length,
                        activeMatchIndex: safePos,
                        onChanged: (_) => setState(() => _activeMatchPos = 0),
                        onPrevious: () {
                          if (matches.isEmpty) return;
                          setState(() {
                            _activeMatchPos =
                                (safePos - 1 + matches.length) % matches.length;
                          });
                        },
                        onNext: () {
                          if (matches.isEmpty) return;
                          setState(() {
                            _activeMatchPos = (safePos + 1) % matches.length;
                          });
                        },
                        onClose: () => setState(() {
                          _showInChatSearch = false;
                          _inChatSearch.clear();
                          _activeMatchPos = 0;
                        }),
                      );
                    },
                  ),
                if (chat.activeTurnInterrupted && !chat.running)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Material(
                      color: colors.tertiaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.wifi_protected_setup_rounded,
                              size: 18,
                              color: colors.onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.autoResumeBannerText,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colors.onTertiaryContainer,
                                    ),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                chat.clearInterruptedFlag();
                                if (!conn.isAgentOnline) {
                                  await chat.connectActiveAgent();
                                }
                                if (conn.isAgentOnline) {
                                  await chat.sendMessage(
                                    'Please continue from where you stopped.',
                                    onStreamTick: _autoScrollIfNearBottom,
                                  );
                                }
                              },
                              child: Text(l10n.continueTurnAction),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: chat.clearInterruptedFlag,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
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
                if (!online ||
                    conn.isAutoReconnecting ||
                    conn.reconnectExhausted ||
                    conn.errorStage != null)
                  _buildConnectionBanner(
                    context,
                    l10n: l10n,
                    colors: colors,
                    conn: conn,
                    chat: chat,
                    online: online,
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      if (chat.entries.isEmpty)
                        EmptyChatActions(
                          title: l10n.emptyChatTitle,
                          subtitle: l10n.emptyChatSubtitle,
                          actionLabel: agent == null
                              ? l10n.emptyChatAction
                              : l10n.connectAction,
                          showConnectAction: !canStartTurn,
                          onConnectAction: widget.onConnectOrSetup,
                          hostLabel:
                              chat.hostLabelFor(chat.activeConversation) ??
                              conn.verifiedHost?.displayLabel,
                          workspacePath:
                              chat.activeConversation?.cwd ?? agent?.cwd,
                          agentLabel: agent?.title,
                          collabMode: chat.activeChatMode,
                          permissionPreset: chat.activePermissionPreset,
                          onTapAgentChip:
                              widget.onOpenQuickConnect ?? widget.onOpenSettings,
                          onTapModeChip: _openCollabModeSheet,
                          onTapPermissionChip: _openPermissionSheet,
                          onPickStarterPrompt: canStartTurn
                              ? (prompt) {
                                  widget.inputController.text = prompt;
                                  unawaited(_send());
                                }
                              : null,
                        )
                      else
                        NotificationListener<ScrollNotification>(
                          onNotification: _onScrollNotification,
                          child: ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                            itemCount: chat.entries.length,
                            itemBuilder: (context, index) {
                              final message = chat.entries[index];
                              final isLatest = index == chat.entries.length - 1;
                              final isStreamingLast =
                                  chat.running && !message.isUser && isLatest;
                              final canRegenerate =
                                  !chat.running &&
                                  canStartTurn &&
                                  !message.isUser &&
                                  index > 0 &&
                                  chat.entries[index - 1].isUser;
                              final canEditResend =
                                  !chat.running && message.isUser;
                              return _MessageRow(
                                message: message,
                                isStreamingLast: isStreamingLast,
                                isLatestMessage: isLatest,
                                tableTint: ip?.tableTint ?? TableTint.follow,
                                linkOpenMode:
                                    ip?.linkOpenMode ?? LinkOpenMode.inAppSheet,
                                showCodeWorkView: ip?.showCodeWorkView ?? true,
                                stepDisplayMode:
                                    ip?.stepDisplayMode ??
                                    StepDisplayMode.detailed,
                                stepCollapseTiming:
                                    ip?.stepCollapseTiming ??
                                    StepCollapseTiming.afterTurn,
                                telemetryDetail:
                                    ip?.telemetryDetail ??
                                    TelemetryDetail.detailed,
                                streamingNotifier: chat.streamingText,
                                streamingThinkingNotifier:
                                    chat.streamingThinking,
                                waitingLabel: l10n.waitingReply,
                                l10n: l10n,
                                onQuote: () => chat.setQuote(message.body),
                                onAskFixCode: (code) {
                                  chat.setQuote(
                                    code.length > 300
                                        ? '${code.substring(0, 300)}…'
                                        : code,
                                  );
                                  widget.inputController.text =
                                      'Please adjust or fix this markup snippet: ';
                                },
                                onRegenerate: canRegenerate
                                    ? () => unawaited(
                                        chat.regenerateReply(
                                          index,
                                          onStreamTick: _autoScrollIfNearBottom,
                                        ),
                                      )
                                    : null,
                                onContinueFailed:
                                    !chat.running && message.failed
                                    ? () async {
                                        if (!conn.isAgentOnline) {
                                          await chat.connectActiveAgent();
                                        }
                                        if (conn.isAgentOnline) {
                                          await chat.sendMessage(
                                            'Please continue from where you stopped.',
                                            onStreamTick:
                                                _autoScrollIfNearBottom,
                                          );
                                        }
                                      }
                                    : null,
                                onEditResend: canEditResend
                                    ? () => _editAndResendDialog(
                                        context,
                                        index,
                                        message.body,
                                      )
                                    : null,
                                onFork: chat.running
                                    ? null
                                    : () => chat.forkConversationFrom(index),
                                onExport: chat.activeConversation == null
                                    ? null
                                    : () => showLocalExportSheet(
                                        context,
                                        conversation: chat.activeConversation!,
                                        singleMessage: message,
                                      ),
                                onSwitchVersion: (nextIdx) =>
                                    chat.switchMessageVersion(index, nextIdx),
                              );
                            },
                          ),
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
                if (chat.pendingPermission != null)
                  ApprovalCard(
                    request: chat.pendingPermission!,
                    onDecision: (d) => unawaited(chat.respondPermission(d)),
                  ),
                if (chat.pendingQuestion != null)
                  QuestionCard(
                    question: chat.pendingQuestion!,
                    onSubmit: (answers) =>
                        unawaited(chat.answerQuestion(answers)),
                  ),
                if (chat.pendingPlanReview != null)
                  PlanReviewCard(
                    plan: chat.pendingPlanReview!,
                    onApprove: () {
                      chat.dismissPlanReview();
                      unawaited(chat.sendMessage('Proceed with the plan.'));
                    },
                    onDismiss: chat.dismissPlanReview,
                  ),
                if (chat.autoApproveForChat)
                  AutoApproveBanner(onDisable: chat.disableAutoApproveForChat),
                Builder(
                  builder: (context) {
                    final steps = _extractLatestTaskSteps(chat);
                    if (steps.isEmpty) return const SizedBox.shrink();
                    return TaskTimelineBar(
                      steps: steps,
                      onTap: () =>
                          showTaskTimelineSheet(context, steps: steps),
                    );
                  },
                ),
                ComposerBar(
                  controller: widget.inputController,
                  connection: conn,
                  chat: chat,
                  onSend: _send,
                  onStop: chat.stopGeneration,
                  onInterruptAndSend: _interruptAndSend,
                  onOpenModelSheet: _openModelSheet,
                  onNewChat: widget.onNewChat,
                  onOpenHandoff: widget.onOpenHandoff,
                  onOpenUsage: widget.onOpenUsage,
                  onDictate: widget.onDictate,
                  busySendMode: ip?.busySendMode ?? BusySendMode.queue,
                  hardwareEnterSends: widget.hardwareEnterSends,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageRow extends StatefulWidget {
  final ChatMessage message;
  final bool isStreamingLast;
  final bool isLatestMessage;
  final TableTint tableTint;
  final LinkOpenMode linkOpenMode;
  final bool showCodeWorkView;
  final StepDisplayMode stepDisplayMode;
  final StepCollapseTiming stepCollapseTiming;
  final TelemetryDetail telemetryDetail;
  final ValueNotifier<String> streamingNotifier;
  final ValueNotifier<String> streamingThinkingNotifier;
  final String waitingLabel;
  final AppLocalizations l10n;
  final VoidCallback onQuote;
  final ValueChanged<String>? onAskFixCode;
  final VoidCallback? onRegenerate;
  final VoidCallback? onContinueFailed;
  final VoidCallback? onEditResend;
  final VoidCallback? onFork;
  final VoidCallback? onExport;
  final ValueChanged<int> onSwitchVersion;

  const _MessageRow({
    required this.message,
    required this.isStreamingLast,
    this.isLatestMessage = false,
    this.tableTint = TableTint.follow,
    this.linkOpenMode = LinkOpenMode.inAppSheet,
    this.showCodeWorkView = true,
    this.stepDisplayMode = StepDisplayMode.detailed,
    this.stepCollapseTiming = StepCollapseTiming.afterTurn,
    this.telemetryDetail = TelemetryDetail.detailed,
    required this.streamingNotifier,
    required this.streamingThinkingNotifier,
    required this.waitingLabel,
    required this.l10n,
    required this.onQuote,
    this.onAskFixCode,
    this.onRegenerate,
    this.onContinueFailed,
    this.onEditResend,
    this.onFork,
    this.onExport,
    required this.onSwitchVersion,
  });

  @override
  State<_MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<_MessageRow> {
  bool _showMeta = false;

  String _formatMetaStamp(ChatMessage msg) {
    final dt = DateTime.fromMillisecondsSinceEpoch(msg.timestampMs).toLocal();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final parts = <String>['$hh:$mm'];
    if (msg.modelId != null && msg.modelId!.isNotEmpty) {
      parts.add(msg.modelId!);
    }
    if (msg.effortId != null && msg.effortId!.isNotEmpty) {
      parts.add(msg.effortId!);
    }
    if (msg.elapsedMs != null && msg.elapsedMs! > 0) {
      final sec = msg.elapsedMs! / 1000.0;
      parts.add('${sec.toStringAsFixed(1)}s');
      if (msg.body.length > 20 && sec > 0.2) {
        parts.add('${(msg.body.length / sec).round()} ch/s');
      }
    }
    return parts.join(' · ');
  }

  Widget _buildVersionSwitcher(BuildContext context) {
    final message = widget.message;
    final colors = Theme.of(context).colorScheme;
    final idx = message.activeVersionIndex;
    final count = message.versionCount;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          icon: const Icon(Icons.chevron_left_rounded, size: 16),
          onPressed: idx > 0 ? () => widget.onSwitchVersion(idx - 1) : null,
        ),
        Text(
          '${idx + 1}/$count',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          icon: const Icon(Icons.chevron_right_rounded, size: 16),
          onPressed: idx < count - 1
              ? () => widget.onSwitchVersion(idx + 1)
              : null,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final l10n = widget.l10n;
    final colors = Theme.of(context).colorScheme;
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: const EdgeInsets.only(bottom: 16, left: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (message.attachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      for (final att in message.attachments)
                        _MessageAttachmentChip(att: att),
                    ],
                  ),
                ),
              if (message.body.isNotEmpty)
                GestureDetector(
                  onTap: () => setState(() => _showMeta = !_showMeta),
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(20),
                        topRight: Radius.circular(20),
                        bottomLeft: Radius.circular(20),
                        bottomRight: Radius.circular(6),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      vertical: 11,
                      horizontal: 15,
                    ),
                    child: SelectableText(
                      message.body,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
              if (_showMeta)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _formatMetaStamp(message),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (message.body.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (message.hasMultipleVersions)
                      _buildVersionSwitcher(context),
                    if (widget.onEditResend != null)
                      IconButton(
                        tooltip: l10n.editAndResendAction,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 15,
                          color: colors.onSurfaceVariant,
                        ),
                        onPressed: widget.onEditResend,
                      ),
                    IconButton(
                      tooltip: l10n.copyMessage,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      icon: Icon(
                        Icons.copy_all_rounded,
                        size: 15,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: message.body));
                      },
                    ),
                  ],
                ),
            ],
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
            if (widget.isStreamingLast)
              ValueListenableBuilder<String>(
                valueListenable: widget.streamingThinkingNotifier,
                builder: (context, liveThinking, _) {
                  final t = liveThinking.isEmpty
                      ? message.thinking
                      : liveThinking;
                  return TurnProcessSection(
                    thinking: t,
                    toolCalls: message.toolCalls,
                    streaming: true,
                    failed: message.failed,
                    isLatestMessage: widget.isLatestMessage,
                    displayMode: widget.stepDisplayMode,
                    collapseTiming: widget.stepCollapseTiming,
                  );
                },
              )
            else if (message.hasProcessSteps)
              TurnProcessSection(
                thinking: message.thinking,
                toolCalls: message.toolCalls,
                streaming: false,
                failed: message.failed,
                isLatestMessage: widget.isLatestMessage,
                displayMode: widget.stepDisplayMode,
                collapseTiming: widget.stepCollapseTiming,
              ),
            for (final answered in message.answeredQuestions)
              AnsweredQuestionReceiptCard(record: answered),
            if (widget.isStreamingLast)
              ValueListenableBuilder<String>(
                valueListenable: widget.streamingNotifier,
                builder: (context, liveText, _) {
                  final text = liveText.isEmpty ? message.body : liveText;
                  return ReplyText(
                    text.isEmpty ? widget.waitingLabel : text,
                    streaming: true,
                    renderStreamingMarkdown: text.isNotEmpty,
                    tableTint: widget.tableTint,
                    linkOpenMode: widget.linkOpenMode,
                  );
                },
              )
            else
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() => _showMeta = !_showMeta),
                child: ReplyText(
                  message.body,
                  streaming: false,
                  tableTint: widget.tableTint,
                  linkOpenMode: widget.linkOpenMode,
                  onAskFixCode: widget.onAskFixCode,
                ),
              ),
            if (!widget.isStreamingLast &&
                message.diffs.isNotEmpty &&
                widget.showCodeWorkView) ...[
              ChangeCard(diffs: message.diffs),
              ArtifactsStrip(diffs: message.diffs),
            ],
            if (!widget.isStreamingLast && message.failed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (widget.onContinueFailed != null)
                      FilledButton.tonalIcon(
                        key: const Key('failedTurnContinue'),
                        onPressed: widget.onContinueFailed,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 16),
                        label: Text(l10n.continueTurnAction),
                      ),
                    if (widget.onRegenerate != null)
                      OutlinedButton.icon(
                        key: const Key('failedTurnRetry'),
                        onPressed: widget.onRegenerate,
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(l10n.retryTurnAction),
                      ),
                  ],
                ),
              ),
            if (!widget.isStreamingLast && _showMeta)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _formatMetaStamp(message),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (!widget.isStreamingLast && message.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (message.hasMultipleVersions)
                      _buildVersionSwitcher(context),
                    IconButton(
                      tooltip: l10n.copyMessage,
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
                    IconButton(
                      tooltip: l10n.quoteAction,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      icon: Icon(
                        Icons.format_quote_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: widget.onQuote,
                    ),
                    if (widget.onRegenerate != null)
                      IconButton(
                        tooltip: l10n.regenerateAction,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
                        onPressed: widget.onRegenerate,
                      ),
                    if (widget.onFork != null)
                      IconButton(
                        tooltip: l10n.forkFromHereAction,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          Icons.call_split_rounded,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
                        onPressed: widget.onFork,
                      ),
                    if (widget.onExport != null)
                      IconButton(
                        tooltip: l10n.shareAction,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          Icons.ios_share_rounded,
                          size: 15,
                          color: colors.onSurfaceVariant,
                        ),
                        onPressed: widget.onExport,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MessageAttachmentChip extends StatelessWidget {
  final MessageAttachmentRef att;
  const _MessageAttachmentChip({required this.att});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final path = att.localPath;
    if (att.isImage && path != null && File(path).existsSync()) {
      return GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ImageGalleryPage(title: att.name, localPath: path),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(
            File(path),
            width: 84,
            height: 84,
            fit: BoxFit.cover,
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            att.isImage
                ? Icons.image_outlined
                : Icons.insert_drive_file_outlined,
            size: 16,
            color: colors.primary,
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              att.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}
