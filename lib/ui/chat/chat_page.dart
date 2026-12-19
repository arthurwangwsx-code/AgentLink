import 'package:flutter/cupertino.dart'
    show
        CupertinoActionSheet,
        CupertinoActionSheetAction,
        showCupertinoModalPopup;
import 'package:adaptive_ui/adaptive_ui.dart';

import '../settings/pages/model_channels_page.dart';
import '../settings/pages/local_controls.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/attachment_models.dart';
import '../../domain/chat_models.dart';
import '../../domain/content_reference.dart';
import '../../domain/persistent_session.dart';
import '../../backends/host_runtime.dart';

import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart' hide HostRuntime;
import '../../state/content_preview_source.dart';
import '../../state/interface_prefs_controller.dart';
import '../../state/workspace_controller.dart';
import '../preview/content_preview.dart';
import '../workspace/workspace_browser_page.dart';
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
import 'session_access.dart';
import 'context_window.dart';
import 'widgets/empty_actions.dart';
import '../shell/drawer_drag.dart';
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
  final VoidCallback? onOpenQuota;
  final VoidCallback? onOpenQuickPanel;
  final VoidCallback? onDictate;
  final VoidCallback? onStartDemo;
  final VoidCallback? onExitDemo;
  final VoidCallback? onExitDemoAndConnect;
  final VoidCallback? onOpenGuide;
  final InterfacePrefsController? interfacePrefs;
  final WorkspaceController? workspaces;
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
    this.onOpenQuota,
    this.onOpenQuickPanel,
    this.onDictate,
    this.onStartDemo,
    this.onExitDemo,
    this.onExitDemoAndConnect,
    this.onOpenGuide,
    this.interfacePrefs,
    this.workspaces,
    this.hardwareEnterSends = false,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _composerFocus = FocusNode();
  String? _viewportConversation;
  int _viewportEpoch = 0;
  int? _scheduledFollow;
  int _entryCount = 0;
  int _searchAnchor = 0;
  int _viewportRevision = 0;
  bool _hasNewContent = false;
  ScrollDirection _scrollDirection = ScrollDirection.idle;
  static const _afterAnchor = ValueKey('chatAtAndAfterAnchor');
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

  Widget _drawerAware(Widget child) => Builder(
    builder: (context) => Visibility(
      visible: !DrawerCoverage.of(context),
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: child,
    ),
  );

  bool _reading = false;
  double _travel = 0;

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final extentAfter = _scroll.position.extentAfter;
    final away = extentAfter > 40;
    if (!away && _reading) setState(() => _reading = false);
    if (extentAfter <= 40 && _userDetachedFromBottom) {
      _userDetachedFromBottom = false;
      _hasNewContent = false;
    }
    if (away != _showScrollToBottom) {
      setState(() => _showScrollToBottom = away);
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _draggingHistory = true;
      _travel = 0;
    } else if (notification is ScrollEndNotification) {
      _draggingHistory = false;
    }
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        !notification.metrics.outOfRange &&
        notification.metrics.extentAfter > 40) {
      final delta = notification.scrollDelta ?? 0;
      if (_travel * delta < 0) _travel = 0;
      _travel += delta;
      if ((!_reading && _travel <= -18) || (_reading && _travel >= 10)) {
        setState(() => _reading = !_reading);
        _travel = 0;
      }
    }
    if (notification is UserScrollNotification) {
      _scrollDirection = notification.direction;
    }
    if (notification is ScrollUpdateNotification &&
        _scrollDirection != ScrollDirection.idle &&
        notification.metrics.extentAfter > 40) {
      _userDetachedFromBottom = true;
    }
    return false;
  }

  void _scrollToBottom({bool animated = true}) {
    setState(() {
      _userDetachedFromBottom = false;
      _hasNewContent = false;
    });
    if (!_scroll.hasClients) {
      _scheduleFollow();
      return;
    }
    final position = _scroll.position;
    if (animated && !MediaQuery.disableAnimationsOf(context)) {
      unawaited(
        _scroll.animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        ),
      );
    } else {
      _scroll.jumpTo(position.maxScrollExtent);
    }
  }

  bool _draggingHistory = false;

  void _scheduleFollow() {
    final epoch = _viewportEpoch;
    if (_draggingHistory ||
        _userDetachedFromBottom ||
        _scheduledFollow == epoch) {
      return;
    }
    _scheduledFollow = epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scheduledFollow == epoch) _scheduledFollow = null;
      if (!mounted ||
          epoch != _viewportEpoch ||
          widget.chat.activeId != _viewportConversation ||
          _draggingHistory ||
          _userDetachedFromBottom ||
          !_scroll.hasClients) {
        return;
      }
      final p = _scroll.position;
      if ((p.maxScrollExtent - p.pixels).abs() > 0.5) {
        _scroll.jumpTo(p.maxScrollExtent);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  VoidCallback get _autoScrollIfNearBottom {
    final epoch = _viewportEpoch;
    final origin = widget.chat.activeId;
    return () {
      if (mounted &&
          epoch == _viewportEpoch &&
          widget.chat.activeId == origin) {
        if (_userDetachedFromBottom) {
          if (!_hasNewContent) setState(() => _hasNewContent = true);
        } else {
          _scheduleFollow();
        }
      }
    };
  }

  void _showSearchMatch(List<int> matches, int position) {
    setState(() {
      if (matches.isNotEmpty) _userDetachedFromBottom = true;
      _activeMatchPos = position;
      if (matches.isNotEmpty) {
        _searchAnchor = matches[position];
        _showScrollToBottom = true;
        _viewportRevision++;
      }
    });
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    final epoch = _viewportEpoch;
    final revision = _viewportRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          epoch != _viewportEpoch ||
          revision != _viewportRevision ||
          !_scroll.hasClients) {
        return;
      }
      _onScroll();
    });
    _scheduleFollow();
    return false;
  }

  VoidCallback _acceptedSubmission({TextEditingValue? draft}) {
    final origin = widget.chat.activeId;
    return () {
      if (!mounted || widget.chat.activeId != origin) return;
      if (draft != null && widget.inputController.value == draft) {
        widget.inputController.clear();
        if (widget.interfacePrefs?.dismissKeyboardOnSend == true) {
          _composerFocus.unfocus();
        }
      }
      _userDetachedFromBottom = false;
      _scheduleFollow();
    };
  }

  Future<void> _send() async {
    final draft = widget.inputController.value;
    final text = draft.text.trim();
    if (text.isEmpty && widget.chat.pendingAttachments.isEmpty) return;
    final accepted = _acceptedSubmission(draft: draft);
    if (widget.chat.pendingQuestion != null &&
        widget.chat.pendingPermission == null &&
        widget.chat.pendingAttachments.isEmpty &&
        text.isNotEmpty) {
      if (await widget.chat.answerQuestion([text])) accepted();
      return;
    }
    await widget.chat.sendMessage(
      text,
      onAccepted: accepted,
      onStreamTick: _autoScrollIfNearBottom,
    );
  }

  Future<void> _interruptAndSend() async {
    final draft = widget.inputController.value;
    final text = draft.text.trim();
    if (text.isEmpty && widget.chat.pendingAttachments.isEmpty) return;
    await widget.chat.interruptAndSend(
      text,
      onAccepted: _acceptedSubmission(draft: draft),
      onStreamTick: _autoScrollIfNearBottom,
    );
  }

  void _queue() {
    final draft = widget.inputController.value;
    final accepted = _acceptedSubmission(draft: draft);
    if (widget.chat.enqueueMessage(draft.text)) accepted();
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

  Future<void> _openPermissionSheet() => sessionAccess(context, widget.chat);
  Future<void> _openCollabModeSheet() async {
    final l10n = AppLocalizations.of(context);
    final chosen = await adaptiveSheet<ChatCollabMode>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ChatCollabMode.values)
              ListTile(
                enabled:
                    mode != ChatCollabMode.plan ||
                    widget.chat.controlsSnapshot.canPlan,
                title: Text(chatCollabModeLabel(l10n, mode)),
                trailing: widget.chat.activeChatMode == mode
                    ? const PlatformIcon(Icons.check_rounded)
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

  ReplyLinkHandler _previewLinks(
    ConversationRecord? conversation,
    LinkOpenMode mode,
  ) {
    final key = conversation?.hostKey;
    final workspaces = widget.workspaces;
    final workspaceId = conversation?.workspaceId;
    String? root;
    if (key != null && workspaceId != null && workspaces != null) {
      for (final workspace in workspaces.workspacesForHost(key)) {
        if (workspace.id == workspaceId) {
          root = workspace.remotePath;
          break;
        }
      }
    }
    String? absolute(String? value) =>
        value?.startsWith('/') == true ? value : null;
    final cwd = absolute(conversation?.cwd);
    final source = ContentPreviewSource(
      connection: widget.connection,
      hostKey: key,
      root: absolute(root) ?? cwd,
      chatFile: true,
      directory: cwd ?? absolute(root),
      isCurrent: () =>
          mounted && widget.chat.activeConversation?.id == conversation?.id,
    );
    return (context, label, href, options) => openContentReference(
      context,
      reference: ContentReference.parse(href),
      label: label,
      mode: mode,
      source: source,
      options: options,
      onOpenDirectory: workspaces == null || key == null
          ? null
          : (path) => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => WorkspaceBrowserPage(
                  workspaces: workspaces,
                  rootPath: path,
                  hostKey: key,
                ),
              ),
            ),
    );
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _composerFocus.dispose();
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
    void models() => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ModelChannelsPage(
          connection: conn,
          chat: chat,
          input: widget.inputController,
        ),
      ),
    );
    final online = chat.isActiveConversationOnline;
    if (_viewportConversation != chat.activeId) {
      _viewportConversation = chat.activeId;
      _reading = false;
      _travel = 0;
      _viewportEpoch++;
      _draggingHistory = false;
      _showScrollToBottom = false;
      _userDetachedFromBottom = false;
      _showInChatSearch = false;
      _activeMatchPos = 0;
      _entryCount = 0;
      _searchAnchor = 0;
      _hasNewContent = false;
      _scrollDirection = ScrollDirection.idle;
    }
    if (_entryCount != chat.entries.length) {
      if (_entryCount < chat.entries.length && _userDetachedFromBottom) {
        _hasNewContent = true;
      }
      _entryCount = chat.entries.length;
      if (_searchAnchor >= _entryCount) _searchAnchor = 0;
      _scheduleFollow();
    }
    final jump = chat.searchTarget;
    if (jump != null && jump.$1 == chat.activeId) {
      chat.searchTarget = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            chat.activeId == jump.$1 &&
            jump.$2 < chat.entries.length) {
          _showSearchMatch([jump.$2], 0);
        }
      });
    }
    final canStartTurn =
        online || (conn.isSshVerified && conn.selectedAgent != null);
    final agent = conn.selectedAgent;

    final last = chat.entries.lastOrNull;
    final interrupted = chat.activeTurnInterrupted;
    final persistent = chat.activeConversation?.persistentSessions == true;
    final recover =
        online &&
        !chat.running &&
        chat.pendingPermission == null &&
        chat.pendingQuestion == null &&
        last != null &&
        !last.isUser &&
        (last.failed || interrupted) &&
        (!persistent ||
            chat.persistentStateFor(chat.activeId) ==
                RemoteExecutionState.idle) &&
        !chat.entries.any((m) => m.delivery == 'unknown');
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final remoteState = chat.persistentStateFor(chat.activeId);
    final showRemoteNotice =
        persistent &&
        online &&
        remoteState != RemoteExecutionState.idle &&
        (!ios ||
            remoteState != RemoteExecutionState.running ||
            chat.observingOnly);
    final immersive =
        ios &&
        chat.entries.isNotEmpty &&
        !_showInChatSearch &&
        !showRemoteNotice &&
        !chat.readOnlyRemote &&
        !chat.archiveIssue &&
        !conn.storageIssue &&
        !conn.isDemoMode &&
        !chat.observingOnly &&
        !(chat.local && chat.localError != null) &&
        !chat.entries.any((m) => m.delivery == 'unknown') &&
        !(online &&
            chat.running &&
            !chat.local &&
            chat.activeConversation?.persistentSessions == false) &&
        MediaQuery.textScalerOf(context).scale(14) <= 17;
    final topInset = immersive
        ? MediaQuery.paddingOf(context).top + UiMetrics.bar + 6
        : 0.0;
    final header = FloatingChatHeader(
      hideControls: immersive && _reading,
      onReconnect: widget.onConnectOrSetup,
      connection: conn,
      chat: chat,
      onOpenDrawer: widget.onOpenDrawer,
      onTapStatusPill: widget.onOpenQuickConnect ?? widget.onOpenSettings,
      input: widget.inputController,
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
    );
    return Scaffold(
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              children: [
                if (!immersive) _drawerAware(header),
                if (chat.quotaTargetFor(chat.activeConversation)
                    case final target?)
                  ListenableBuilder(
                    listenable: chat.quota,
                    builder: (context, _) {
                      final now = DateTime.now();
                      final warning =
                          chat.quota
                              .snapshot(target)
                              ?.windows
                              .any((window) => window.isLow(now)) ??
                          false;
                      return warning
                          ? ActionChip(
                              avatar: const Icon(
                                Icons.warning_amber_rounded,
                                size: 18,
                              ),
                              label: Text(l10n.quotaLow),
                              onPressed: widget.onOpenQuota,
                            )
                          : const SizedBox.shrink();
                    },
                  ),
                if (chat.activeConversation?.entries.any(
                      (m) => m.delivery == 'unknown',
                    ) ==
                    true)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      l10n.persistentUnknownSubmission,
                      key: const Key('unknownSubmissionStatus'),
                    ),
                  ),
                if (chat.readOnlyRemote)
                  TextButton.icon(
                    icon: const Icon(Icons.visibility_outlined),
                    label: Text(
                      localText(
                        context,
                        '其他设备正在控制 · 点击接管',
                        'Viewing only · Take control',
                      ),
                    ),
                    onPressed: () => chat.takeControl(),
                  ),
                if (!chat.local && conn.verifiedHost != null)
                  ValueListenableBuilder(
                    valueListenable: HostRuntime.status,
                    builder: (context, states, _) {
                      final stage = states[conn.verifiedHost?.poolKey];
                      if (stage == 'installing' || stage == 'checking') {
                        return Text(
                          localText(
                            context,
                            stage == 'installing' ? '正在部署托管组件…' : '正在检查托管组件…',
                            stage == 'installing'
                                ? 'Deploying runtime…'
                                : 'Checking runtime…',
                          ),
                        );
                      }
                      if (stage == 'unavailable') {
                        return Text(
                          localText(
                            context,
                            '托管不可用，可从右上角检查或新建前台对话',
                            'Runtime unavailable. Check or start a foreground chat from the menu.',
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                if (online &&
                    chat.running &&
                    !chat.local &&
                    chat.activeConversation?.persistentSessions == false)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      l10n.foregroundSessionWarning,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (showRemoteNotice)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      [
                        switch (chat.persistentStateFor(chat.activeId)) {
                          RemoteExecutionState.unknown =>
                            l10n.persistentStateUnknown,
                          RemoteExecutionState.idle => l10n.persistentStateIdle,
                          RemoteExecutionState.running =>
                            chat.observingOnly
                                ? localText(
                                    context,
                                    '主机仍在执行，完成后自动同步。当前连接无法停止原任务。',
                                    'Running on host. History syncs on completion. This connection cannot stop the task.',
                                  )
                                : l10n.persistentRunningHint,
                          RemoteExecutionState.waitingApproval =>
                            l10n.persistentStateApproval,
                          RemoteExecutionState.waitingInput =>
                            l10n.persistentStateInput,
                        },
                        if (chat
                                .persistentSnapshotFor(chat.activeId)
                                ?.observedAt
                                .toLocal()
                            case final observed?)
                          l10n.persistentLastChecked(
                            MaterialLocalizations.of(
                              context,
                            ).formatTimeOfDay(TimeOfDay.fromDateTime(observed)),
                          ),
                      ].join(' · '),
                      key: const Key('persistentSessionStatus'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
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
                        onChanged: (query) => _showSearchMatch(
                          _computeSearchMatches(chat.entries, query),
                          0,
                        ),
                        onPrevious: () {
                          if (matches.isEmpty) return;
                          _showSearchMatch(
                            matches,
                            (safePos - 1 + matches.length) % matches.length,
                          );
                        },
                        onNext: () {
                          if (matches.isEmpty) return;
                          _showSearchMatch(
                            matches,
                            (safePos + 1) % matches.length,
                          );
                        },
                        onClose: () => setState(() {
                          _showInChatSearch = false;
                          _inChatSearch.clear();
                          _activeMatchPos = 0;
                        }),
                      );
                    },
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
                if (conn.isDemoMode)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: Material(
                      key: const Key('demoModeBanner'),
                      color: colors.primaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.science_outlined,
                              size: 18,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.demoModeBannerTitle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    l10n.demoModeBannerSubtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: const Key('exitDemoBannerButton'),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: widget.onExitDemo ?? chat.exitDemoMode,
                              child: Text(l10n.exitDemoAction),
                            ),
                            if (widget.onExitDemoAndConnect != null)
                              FilledButton.tonal(
                                key: const Key('exitDemoConnectButton'),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: widget.onExitDemoAndConnect,
                                child: Text(l10n.exitDemoAndConnectAction),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (chat.local && chat.localError != null)
                  Text(chat.localError!),
                if (!chat.local &&
                    !conn.isDemoMode &&
                    chat.entries.isEmpty &&
                    !canStartTurn)
                  TextButton.icon(
                    key: const Key('localStart'),
                    onPressed: models,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: Text(
                      localText(
                        context,
                        '使用自己的模型 · 无需 SSH',
                        'Use your model without SSH',
                      ),
                    ),
                  ),

                Expanded(
                  child: _ReadingViewport(
                    extend:
                        ios &&
                        chat.entries.isNotEmpty &&
                        !recover &&
                        chat.pendingPermission == null &&
                        chat.pendingQuestion == null &&
                        chat.pendingPlanReview == null &&
                        !chat.autoApproveForChat &&
                        _extractLatestTaskSteps(chat).isEmpty,
                    messages: (underlap) => Stack(
                      children: [
                        if (chat.entries.isEmpty)
                          EmptyChatActions(
                            title: l10n.emptyChatTitle,
                            subtitle: l10n.emptyChatSubtitle,
                            actionLabel: agent == null
                                ? l10n.emptyChatAction
                                : l10n.connectAction,
                            showConnectAction:
                                !canStartTurn &&
                                chat.activeConversation?.hostKey == null,
                            onConnectAction: widget.onConnectOrSetup,
                            hostLabel:
                                chat.hostLabelFor(chat.activeConversation) ??
                                conn.verifiedHost?.displayLabel,
                            workspacePath:
                                chat.activeConversation?.cwd ?? agent?.cwd,
                            localMode: chat.local
                                ? chat.activeConversation?.modeId
                                : null,
                            sshBound: chat.toolScope != null,
                            agentLabel: chat.local
                                ? chat.activeConversation?.modelId
                                : agent?.title,
                            collabMode: chat.activeChatMode,
                            permissionPreset: chat.activePermissionPreset,
                            accessTitle: accessLabel(
                              context,
                              chat.controlsSnapshot.level,
                            ),
                            onTapAgentChip: chat.local
                                ? () => header.showTargets(context)
                                : widget.onOpenQuickConnect ??
                                      widget.onOpenSettings,
                            onTapModeChip: chat.local
                                ? () => localTools(context, chat)
                                : _openCollabModeSheet,
                            onTapPermissionChip: _openPermissionSheet,
                            onStartDemo: chat.local || conn.isDemoMode
                                ? null
                                : widget.onStartDemo,
                            onOpenGuide: widget.onOpenGuide,
                            onPickStarterPrompt: canStartTurn
                                ? (prompt) {
                                    if (chat.local && prompt.isEmpty) {
                                      localTools(context, chat);
                                      return;
                                    }
                                    widget.inputController.text = prompt;
                                    if (!chat.local) unawaited(_send());
                                  }
                                : null,
                          )
                        else
                          NotificationListener<ScrollMetricsNotification>(
                            onNotification: _onMetrics,
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _onScrollNotification,
                              child: Builder(
                                builder: (context) {
                                  Widget buildMessage(
                                    BuildContext context,
                                    int index,
                                  ) {
                                    final message = chat.entries[index];
                                    final isLatest =
                                        index == chat.entries.length - 1;
                                    final isStreamingLast =
                                        chat.running &&
                                        !message.isUser &&
                                        isLatest;

                                    final canEditResend =
                                        !chat.running && message.isUser;
                                    return _MessageRow(
                                      message: message,
                                      isStreamingLast: isStreamingLast,
                                      isLatestMessage: isLatest,
                                      tableTint:
                                          ip?.tableTint ?? TableTint.follow,
                                      linkOpenMode:
                                          ip?.linkOpenMode ??
                                          LinkOpenMode.inAppSheet,
                                      onOpenReplyLink: _previewLinks(
                                        chat.activeConversation,
                                        ip?.linkOpenMode ??
                                            LinkOpenMode.inAppSheet,
                                      ),
                                      showCodeWorkView:
                                          ip?.showCodeWorkView ?? true,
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
                                      onQuote: () =>
                                          chat.setQuote(message.body),
                                      onAskFixCode: (code) {
                                        chat.setQuote(
                                          code.length > 300
                                              ? '${code.substring(0, 300)}…'
                                              : code,
                                        );
                                        widget.inputController.text = 'Please adjust or fix this markup snippet: ';
                                      },

                                      onEditResend: canEditResend
                                          ? () => _editAndResendDialog(
                                              context,
                                              index,
                                              message.body,
                                            )
                                          : null,
                                      onSave: () => saveFromMessage(
                                        context,
                                        chat,
                                        message.body,
                                      ),
                                      onFork: chat.running
                                          ? null
                                          : () => chat.forkConversationFrom(
                                              index,
                                            ),
                                      onExport: chat.activeConversation == null
                                          ? null
                                          : () => showLocalExportSheet(
                                              context,
                                              conversation:
                                                  chat.activeConversation!,
                                              singleMessage: message,
                                            ),
                                      onSwitchVersion: (nextIdx) => chat
                                          .switchMessageVersion(index, nextIdx),
                                    );
                                  }

                                  return CustomScrollView(
                                    keyboardDismissBehavior: ios
                                        ? ScrollViewKeyboardDismissBehavior
                                              .onDrag
                                        : ScrollViewKeyboardDismissBehavior
                                              .manual,
                                    key: ValueKey((
                                      chat.activeId,
                                      _viewportRevision,
                                    )),
                                    controller: _scroll,
                                    center: _afterAnchor,
                                    slivers: [
                                      if (_searchAnchor > 0)
                                        SliverPadding(
                                          padding: EdgeInsets.fromLTRB(
                                            16,
                                            topInset + 12,
                                            16,
                                            0,
                                          ),
                                          sliver: SliverList.builder(
                                            itemCount: _searchAnchor,
                                            itemBuilder: (context, index) =>
                                                buildMessage(
                                                  context,
                                                  _searchAnchor - index - 1,
                                                ),
                                          ),
                                        ),
                                      SliverPadding(
                                        key: _afterAnchor,
                                        padding: EdgeInsets.fromLTRB(
                                          16,
                                          _searchAnchor == 0
                                              ? topInset + 12
                                              : 0,
                                          16,
                                          20 + underlap,
                                        ),
                                        sliver: SliverList.builder(
                                          itemCount:
                                              chat.entries.length -
                                              _searchAnchor,
                                          itemBuilder: (context, index) =>
                                              buildMessage(
                                                context,
                                                index + _searchAnchor,
                                              ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        if (immersive)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: _drawerAware(header),
                          ),
                        if (_showScrollToBottom)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 12 + underlap,
                            child: Center(
                              child: FloatingActionButton.small(
                                shape: const CircleBorder(),
                                key: const Key('scrollToBottom'),
                                tooltip: _hasNewContent
                                    ? l10n.chatNewContent
                                    : l10n.scrollToBottomTooltip,
                                onPressed: () => _scrollToBottom(),
                                child: Badge(
                                  isLabelVisible: _hasNewContent,
                                  child: const PlatformIcon(
                                    Icons.arrow_downward_rounded,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    footer: [
                      if (recover)
                        Wrap(
                          key: const Key('turnRecovery'),
                          children: [
                            TextButton.icon(
                              onPressed: () {
                                chat.clearInterruptedFlag();
                                unawaited(
                                  chat.sendMessage(
                                    'Please continue from where you stopped.',
                                    onAccepted: _acceptedSubmission(),
                                    onStreamTick: _autoScrollIfNearBottom,
                                  ),
                                );
                              },
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: Text(l10n.continueTurnAction),
                            ),
                            if (last.failed &&
                                chat.entries.length > 1 &&
                                chat.entries[chat.entries.length - 2].isUser)
                              TextButton.icon(
                                key: const Key('failedTurnRetry'),
                                onPressed: () {
                                  chat.clearInterruptedFlag();
                                  unawaited(
                                    chat.regenerateReply(
                                      chat.entries.length - 1,
                                      onStreamTick: _autoScrollIfNearBottom,
                                    ),
                                  );
                                },
                                icon: const PlatformIcon(Icons.refresh_rounded),
                                label: Text(l10n.retryTurnAction),
                              ),
                          ],
                        ),
                      if (chat.pendingPermission != null)
                        Builder(
                          builder: (_) {
                            final request = chat.pendingPermission!;
                            return Flexible(
                              fit: FlexFit.loose,
                              child: SingleChildScrollView(
                                child: ApprovalCard(
                                  key: ValueKey(request.requestId),
                                  request: request,
                                  onDecision: (d) {
                                    if (identical(
                                      chat.pendingPermission,
                                      request,
                                    )) {
                                      unawaited(chat.respondPermission(d));
                                    }
                                  },
                                ),
                              ),
                            );
                          },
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
                            unawaited(
                              chat.sendMessage(
                                'Proceed with the plan.',
                                onAccepted: _acceptedSubmission(),
                                onStreamTick: _autoScrollIfNearBottom,
                              ),
                            );
                          },
                          onDismiss: chat.dismissPlanReview,
                        ),
                      if (chat.autoApproveForChat)
                        AutoApproveBanner(
                          onDisable: chat.disableAutoApproveForChat,
                        ),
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
                        onAgent: () => header.showTargets(context),
                        workspaces: widget.workspaces,
                        key: ValueKey(chat.activeId),
                        controller: widget.inputController,
                        connection: conn,
                        chat: chat,
                        focusNode: _composerFocus,
                        onQueue: _queue,
                        onSend: _send,
                        onStop: chat.stopGeneration,
                        onInterruptAndSend: _interruptAndSend,
                        onOpenModelSheet: chat.local
                            ? () => quickModel(context, chat, models)
                            : _openModelSheet,
                        onNewChat: widget.onNewChat,
                        onOpenHandoff: chat.local
                            ? () => header.showTargets(context)
                            : widget.onOpenHandoff,
                        onOpenUsage: widget.onOpenUsage,
                        onOpenQuota: widget.onOpenQuota,
                        onDictate: widget.onDictate,
                        busySendMode: ip?.busySendMode ?? BusySendMode.queue,
                        hardwareEnterSends: widget.hardwareEnterSends,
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

class _MessageRow extends StatefulWidget {
  final ChatMessage message;
  final bool isStreamingLast;
  final bool isLatestMessage;
  final TableTint tableTint;
  final LinkOpenMode linkOpenMode;
  final ReplyLinkHandler onOpenReplyLink;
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

  final VoidCallback? onEditResend;
  final VoidCallback? onFork;
  final VoidCallback onSave;
  final VoidCallback? onExport;
  final ValueChanged<int> onSwitchVersion;

  const _MessageRow({
    required this.message,
    required this.isStreamingLast,
    this.isLatestMessage = false,
    this.tableTint = TableTint.follow,
    this.linkOpenMode = LinkOpenMode.inAppSheet,
    required this.onOpenReplyLink,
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

    this.onEditResend,
    this.onFork,
    required this.onSave,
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
          icon: const PlatformIcon(Icons.chevron_left_rounded, size: 16),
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
          icon: const PlatformIcon(Icons.chevron_right_rounded, size: 16),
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
                        _MessageAttachmentChip(
                          att: att,
                          onOpenRemote: att.remotePath == null
                              ? null
                              : () => widget.onOpenReplyLink(
                                  context,
                                  att.name,
                                  Uri.file(
                                    att.remotePath!,
                                    windows: false,
                                  ).toString(),
                                  false,
                                ),
                        ),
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
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: colors.onSurfaceVariant),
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
                        icon: PlatformIcon(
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
                      icon: PlatformIcon(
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
                    onOpenLink: widget.onOpenReplyLink,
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
                  onOpenLink: widget.onOpenReplyLink,
                  onAskFixCode: widget.onAskFixCode,
                ),
              ),
            for (final path
                in message.toolCalls
                    .where((c) => c.verb == 'View' && c.summary.isNotEmpty)
                    .map((c) => c.summary)
                    .toSet())
              ActionChip(
                avatar: const Icon(Icons.insert_drive_file_outlined, size: 18),
                label: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
                onPressed: () =>
                    widget.onOpenReplyLink(context, path, path, false),
              ),
            if (!widget.isStreamingLast &&
                message.diffs.isNotEmpty &&
                widget.showCodeWorkView) ...[
              ChangeCard(diffs: message.diffs),
              ArtifactsStrip(
                diffs: message.diffs,
                onPreviewFile: (path) =>
                    widget.onOpenReplyLink(context, path, path, false),
              ),
            ],

            if (!widget.isStreamingLast && _showMeta)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _formatMetaStamp(message),
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: colors.onSurfaceVariant),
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
                      visualDensity: VisualDensity.standard,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: PlatformIcon(
                        Icons.copy_all_rounded,
                        size: UiMetrics.row,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: message.body));
                      },
                    ),
                    IconButton(
                      tooltip: l10n.quoteAction,
                      visualDensity: VisualDensity.standard,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: PlatformIcon(
                        Icons.format_quote_rounded,
                        size: UiMetrics.row,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: widget.onQuote,
                    ),

                    if (Theme.of(context).platform == TargetPlatform.iOS &&
                        widget.onFork != null &&
                        widget.onExport != null)
                      IconButton(
                        key: const Key('messageActions'),
                        tooltip: MaterialLocalizations.of(context)
                            .moreButtonTooltip,
                        icon: PlatformIcon(
                          Icons.more_horiz,
                          size: UiMetrics.row,
                          color: colors.onSurfaceVariant,
                        ),
                        onPressed: () async {
                          final original = widget.message;
                          final fork = widget.onFork;
                          final share = widget.onExport;
                          if (fork == null || share == null) return;
                          final action =
                              await showCupertinoModalPopup<VoidCallback>(
                                context: context,
                                builder: (sheet) => CupertinoActionSheet(
                                  actions: [
                                    for (final item in [
                                      (
                                        Icons.bookmark_add_outlined,
                                        localText(
                                          context,
                                          "保存为知识或记忆",
                                          "Save to library",
                                        ),
                                        widget.onSave,
                                      ),
                                      (
                                        Icons.call_split_rounded,
                                        l10n.forkFromHereAction,
                                        fork,
                                      ),
                                      (
                                        Icons.ios_share_rounded,
                                        l10n.shareAction,
                                        share,
                                      ),
                                    ])
                                      CupertinoActionSheetAction(
                                        onPressed: () =>
                                            Navigator.pop(sheet, item.$3),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            PlatformIcon(
                                              item.$1,
                                              size: 18,
                                              color: colors.primary,
                                            ),
                                            const SizedBox(width: 10),
                                            Flexible(
                                              child: Text(
                                                item.$2,
                                                style: TextStyle(
                                                  color: colors.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                  cancelButton: CupertinoActionSheetAction(
                                    onPressed: () => Navigator.pop(sheet),
                                    child: Text(l10n.cancelAction),
                                  ),
                                ),
                              );
                          if (mounted && identical(widget.message, original)) {
                            if (action == widget.onSave) {
                              widget.onSave();
                            } else if (action == fork) {
                              widget.onFork?.call();
                            } else if (action == share) {
                              widget.onExport?.call();
                            }
                          }
                        },
                      )
                    else ...[
                      IconButton(
                        icon: const Icon(Icons.bookmark_add_outlined),
                        onPressed: widget.onSave,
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
                          icon: PlatformIcon(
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
                          icon: PlatformIcon(
                            Icons.ios_share_rounded,
                            size: 15,
                            color: colors.onSurfaceVariant,
                          ),
                          onPressed: widget.onExport,
                        ),
                    ],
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
  final VoidCallback? onOpenRemote;
  const _MessageAttachmentChip({required this.att, this.onOpenRemote});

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
    if (onOpenRemote != null) {
      return ActionChip(
        avatar: const Icon(Icons.insert_drive_file_outlined, size: 16),
        label: Text(att.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        onPressed: onOpenRemote,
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

/// Lay out the footer once. Flex measures it before the viewport, so the
/// trailing sliver and jump button get the actual inset in this same frame.
class _ReadingViewport extends StatelessWidget {
  const _ReadingViewport({
    required this.extend,
    required this.messages,
    required this.footer,
  });
  final bool extend;
  final Widget Function(double) messages;
  final List<Widget> footer;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, full) {
      return Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, visible) {
                final height = extend ? full.maxHeight : visible.maxHeight;
                final inset = height - visible.maxHeight;
                return OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: height,
                  maxHeight: height,
                  child: messages(inset),
                );
              },
            ),
          ),
          ...footer,
        ],
      );
    },
  );
}
