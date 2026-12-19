import 'package:adaptive_ui/adaptive_ui.dart';

import '../../settings/pages/assistant_page.dart';
import '../../settings/pages/model_channels_page.dart';
import '../../settings/pages/local_controls.dart';
import '../../../domain/agent_profile.dart';
import '../../../state/agent_controls.dart';
import '../model_effort_sheet.dart';
import '../remote_sessions.dart';
import '../../../backends/native_history.dart';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';

/// Floating glassmorphic pill header for ChatPage:
/// History, current target and grouped actions.
/// All controls remain interactive even while conversations are running!
class FloatingChatHeader extends StatelessWidget {
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback onOpenDrawer;
  final VoidCallback onTapStatusPill;
  final bool hideControls;
  final VoidCallback onReconnect;
  final TextEditingController input;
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
    required this.onReconnect,
    this.hideControls = false,
    required this.input,
    required this.onNewChat,
    required this.onOpenSettings,
    this.onOpenQuickPanel,
    this.onToggleSearch,
  });

  Future<void> showTargets(BuildContext context) =>
      _more(context, targetsOnly: true);

  Future<void> _more(BuildContext context, {bool targetsOnly = false}) async {
    final l = AppLocalizations.of(context);
    final original = chat.activeId;
    final historyAgent = chat.historyAgent;
    final current =
        chat.activeConversation?.hostKey ?? connection.verifiedHost?.hostKey;
    var selected = current;
    var agentQuery = '';
    var ticket = 0;
    var loading = false;
    var failed = false;
    FocusScope.of(context).unfocus();
    final locals = targetsOnly ? await chat.catalog.visible() : null;
    if (!context.mounted || chat.activeId != original) return;
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => ListenableBuilder(
          listenable: connection,
          builder: (_, child) {
            final first = connection.resolveHost(current);
            final hosts = {
              ?first?.hostKey: first!,
              ...connection.savedHosts,
              ?connection.verifiedHost?.hostKey: connection.verifiedHost!,
            };
            final host = hosts[selected];
            final agents = host == null
                ? const <AgentProfile>[]
                : connection.candidatesForHost(host.hostKey);
            final offline =
                host != null && !connection.isHostConnected(host.hostKey);
            final history = chat.sortedConversations.where(
              (c) => c.hostKey == selected,
            );
            Future<void> choose(String key) async {
              final request = ++ticket;
              update(() {
                selected = key;
                loading = true;
                failed = false;
              });
              var ok = false;
              try {
                ok = await connection.ensureHostConnected(key, focus: false);
              } catch (_) {
                ok = false;
              }
              if (sheet.mounted && ticket == request) {
                update(() {
                  loading = false;
                  failed = !ok;
                });
              }
            }

            final actions = <(String, IconData, String, VoidCallback)>[
              if (!chat.isDemoMode) ...[
                if (targetsOnly)
                  for (final a in locals!.where(
                    (a) => a
                        .localized(
                          Localizations.localeOf(context).languageCode == "zh",
                        )
                        .name
                        .toLowerCase()
                        .contains(agentQuery),
                  ))
                    (
                      'local-${a.id}',
                      a.pinned ? Icons.push_pin : Icons.auto_awesome_outlined,
                      a
                          .localized(
                            Localizations.localeOf(context).languageCode ==
                                'zh',
                          )
                          .name,
                      () => startAssistant(context, chat, a, input),
                    ),
                if (targetsOnly)
                  (
                    'manageLocal',
                    Icons.person_add_alt,
                    localText(context, '创建与管理 Agent', 'Create & manage Agents'),
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AssistantPage(chat, input: input),
                      ),
                    ),
                  ),
                (
                  'localAI',
                  Icons.auto_awesome_outlined,
                  localText(context, '模型渠道', 'Model channels'),
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ModelChannelsPage(
                        connection: connection,
                        chat: chat,
                        input: input,
                      ),
                    ),
                  ),
                ),
                if (chat.local)
                  (
                    'localTools',
                    Icons.build_outlined,
                    localText(context, '工具与 SSH 权限', 'Tools & SSH permissions'),
                    () => localTools(context, chat),
                  ),
              ],
              if (selected == current) ...[
                if (!targetsOnly && chat.readOnlyRemote)
                  (
                    'takeControl',
                    Icons.phonelink,
                    localText(context, '接管此会话', 'Take control'),
                    () async {
                      final ok = await chat.takeControl();
                      if (context.mounted && !ok) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              localText(
                                context,
                                '接管失败，请重新同步',
                                'Takeover failed. Refresh and retry.',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                  ),
                if (!targetsOnly &&
                    chat.activeConversation?.persistentSessions == true &&
                    chat.activeConversation?.remoteSessionId != null)
                  (
                    'pullRemoteHistory',
                    Icons.cloud_download_outlined,
                    localText(context, '拉取远程记录', 'Fetch remote history'),
                    () async {
                      final ok = await chat.pullRemoteHistory(original);
                      if (!context.mounted || chat.activeId != original) return;
                      final message = chat.running
                          ? localText(
                              context,
                              '任务执行中，完成后可拉取完整记录',
                              'Task running. Fetch the full history after completion.',
                            )
                          : ok
                          ? localText(
                              context,
                              '已同步远程记录',
                              'Remote history synced',
                            )
                          : localText(
                              context,
                              '未能同步，已保留本地记录，请检查连接后重试',
                              'Sync failed. Local history kept. Check your connection and retry.',
                            );
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(message)));
                    },
                  ),
                if (!targetsOnly && onToggleSearch != null)
                  (
                    'inChatSearchAction',
                    Icons.search,
                    l.inChatSearchHint,
                    onToggleSearch!,
                  ),
                if (!targetsOnly &&
                    (chat.local || connection.selectedAgent != null) &&
                    connection.verifiedHost?.hostKey == current)
                  ('newChatAction', Icons.edit_square, l.newChat, onNewChat),
                if (!targetsOnly &&
                    !chat.local &&
                    connection.controls.any((s) => s.kind == ControlKind.mode))
                  (
                    'permissions',
                    Icons.shield_outlined,
                    l.permissionModeSectionTitle,
                    () => showModelEffortSheet(
                      context,
                      connection: connection,
                      permissions: true,
                    ),
                  ),
                (
                  'networkDetails',
                  Icons.wifi,
                  l.networkDetailsTitle,
                  onTapStatusPill,
                ),
                if (!targetsOnly && onOpenQuickPanel != null)
                  (
                    'workspace',
                    Icons.folder_outlined,
                    l.workspacesTitle,
                    onOpenQuickPanel!,
                  ),
              ],
              (
                'settingsHeaderAction',
                Icons.settings_outlined,
                l.settingsTitle,
                onOpenSettings,
              ),
            ];
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      MediaQuery.sizeOf(sheet).height *
                      (MediaQuery.sizeOf(sheet).height < 700 ? .9 : .76),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hosts.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                        child: Row(
                          children: [
                            Text(
                              localText(context, '主机', 'Host'),
                              style: Theme.of(sheet).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 12),
                            if (host != null)
                              Expanded(
                                child: Text(
                                  loading
                                      ? localText(
                                          context,
                                          '连接中…',
                                          'Connecting…',
                                        )
                                      : offline
                                      ? localText(context, '离线', 'Offline')
                                      : localText(context, '已连接', 'Connected'),
                                  textAlign: TextAlign.end,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(sheet).textTheme.labelMedium
                                      ?.copyWith(
                                        color: offline
                                            ? Theme.of(sheet)
                                                  .colorScheme
                                                  .onSurfaceVariant
                                            : Theme.of(sheet)
                                                  .colorScheme
                                                  .success,
                                      ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (targetsOnly &&
                        (agents.length + (locals?.length ?? 0) > 3))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextField(
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: localText(
                              context,
                              '搜索 Agent',
                              'Find an agent',
                            ),
                          ),
                          onChanged: (q) =>
                              update(() => agentQuery = q.toLowerCase().trim()),
                        ),
                      ),
                    if (hosts.isNotEmpty)
                      SizedBox(
                        width: double.infinity,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              for (final h in hosts.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    side: BorderSide.none,
                                    shape: const StadiumBorder(),
                                    selectedColor: Theme.of(sheet)
                                        .colorScheme
                                        .primaryContainer,
                                    backgroundColor: Colors.transparent,
                                    key: ValueKey('host-${h.hostKey}'),
                                    selected: selected == h.hostKey,
                                    showCheckmark: false,
                                    labelStyle: TextStyle(
                                      fontWeight: selected == h.hostKey
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                    avatar: PlatformIcon(
                                      connection.isHostConnected(h.hostKey)
                                          ? Icons.cloud_done_outlined
                                          : Icons.cloud_off_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      hosts.values
                                                  .where(
                                                    (x) =>
                                                        x.displayLabel ==
                                                        h.displayLabel,
                                                  )
                                                  .length >
                                              1
                                          ? '${h.displayLabel} · ${h.user}:${h.port}'
                                          : h.displayLabel,
                                    ),
                                    onSelected: (_) => choose(h.hostKey),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (host != null && agents.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                        child: Row(
                          children: [
                            Text(
                              'Agent',
                              style: Theme.of(sheet).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 12),
                            if (chat.entries.isNotEmpty && !offline)
                              Expanded(
                                child: Text(
                                  localText(
                                    context,
                                    '长按 Agent 交接选中消息',
                                    'Hold an agent to hand off messages',
                                  ),
                                  textAlign: TextAlign.end,
                                  style: Theme.of(sheet).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(sheet)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (loading) const LinearProgressIndicator(),
                    if (failed && host != null)
                      TextButton.icon(
                        icon: const PlatformIcon(Icons.refresh),
                        onPressed: () => choose(host.hostKey),
                        label: Text(
                          l.headerReconnectFailedLine(host.displayLabel),
                        ),
                      ),
                    if (host != null)
                      Flexible(
                        child: GestureDetector(
                          onHorizontalDragEnd: (d) {
                            final keys = hosts.keys.toList();
                            final v = d.primaryVelocity ?? 0;
                            if (v.abs() < 90 || keys.isEmpty) return;
                            choose(
                              keys[(keys.indexOf(host.hostKey) +
                                      (v < 0 ? 1 : -1))
                                  .clamp(0, keys.length - 1)],
                            );
                          },
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              if (agents.isEmpty && !loading && history.isEmpty)
                                ListTile(
                                  title: Text(l.noAgentsFoundHint),
                                  onTap: () => choose(host.hostKey),
                                ),
                              for (final agent in agents.where(
                                (a) =>
                                    a.title.toLowerCase().contains(agentQuery),
                              ))
                                ListTile(
                                  leading: const PlatformIcon(
                                    Icons.terminal,
                                    size: 19,
                                  ),
                                  minLeadingWidth: 22,
                                  horizontalTitleGap: 12,
                                  selected:
                                      current == selected &&
                                      chat.activeConversation?.route ==
                                          chat.routeKey(host, agent),
                                  selectedColor: Theme.of(sheet)
                                      .colorScheme
                                      .primary,

                                  title: Text(agent.title),
                                  subtitle:
                                      agents
                                              .where(
                                                (other) =>
                                                    other.title == agent.title,
                                              )
                                              .length <
                                          2
                                      ? null
                                      : Text(
                                          [
                                            if (agent.configId.isNotEmpty)
                                              '#${agents.indexOf(agent) + 1}',
                                            agent.cwd,
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                  trailing:
                                      current == selected &&
                                          chat.activeConversation?.route ==
                                              chat.routeKey(host, agent)
                                      ? PlatformIcon(
                                          Icons.check,
                                          size: 18,
                                          color: Theme.of(sheet)
                                              .colorScheme
                                              .primary,
                                        )
                                      : null,
                                  enabled:
                                      !loading &&
                                      connection.isHostConnected(host.hostKey),
                                  onLongPress:
                                      chat.entries.isEmpty ||
                                          !connection.isHostConnected(
                                            host.hostKey,
                                          )
                                      ? null
                                      : () async {
                                          final draft = await selectContext(
                                            sheet,
                                            chat,
                                          );
                                          if (!sheet.mounted ||
                                              draft == null ||
                                              chat.activeId != original ||
                                              connection
                                                      .resolveHost(host.hostKey)
                                                      ?.poolKey !=
                                                  host.poolKey) {
                                            return;
                                          }
                                          Navigator.pop(sheet);
                                          chat.activeConversation?.draft =
                                              input.text;
                                          connection.focusHost(
                                            host,
                                            agent: agent,
                                          );
                                          chat.handoffToAgent(
                                            host,
                                            agent,
                                            draft,
                                          );
                                          chat.activeConversation!
                                            ..sourceId = original
                                            ..draft = draft;
                                          input.text = draft;
                                          chat.persistNow();
                                        },
                                  onTap: () {
                                    if (original != chat.activeId ||
                                        !connection.isHostConnected(
                                          host.hostKey,
                                        ) ||
                                        connection
                                                .resolveHost(host.hostKey)
                                                ?.poolKey !=
                                            host.poolKey) {
                                      return;
                                    }
                                    Navigator.pop(sheet);
                                    if (chat.activeConversation?.route ==
                                        chat.routeKey(host, agent)) {
                                      return;
                                    }
                                    connection.focusHost(host, agent: agent);
                                    input.text = chat.openForAgent(
                                      host,
                                      agent,
                                      currentDraft: input.text,
                                    );
                                  },
                                ),
                              if (selected == current &&
                                  !targetsOnly &&
                                  !chat.isDemoMode &&
                                  !chat.local &&
                                  historyAgent != null &&
                                  NativeHistory.providers.containsKey(
                                    historyAgent.protocol,
                                  ) &&
                                  !historyAgent.configId.startsWith(
                                    'agentlink-',
                                  ) &&
                                  !historyAgent.configId.startsWith('session-'))
                                ListTile(
                                  key: const Key('remoteHistoryBrowser'),
                                  leading: const PlatformIcon(
                                    Icons.cloud_outlined,
                                  ),
                                  title: Text(
                                    localText(
                                      context,
                                      '远程会话与托管服务',
                                      'Remote sessions & runtime',
                                    ),
                                  ),
                                  onTap: () {
                                    if (original != chat.activeId) return;
                                    Navigator.pop(sheet);
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => RemoteSessions(
                                          chat,
                                          host,
                                          historyAgent,
                                          input,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              if (offline && !loading)
                                for (final record in history)
                                  ListTile(
                                    leading: const PlatformIcon(Icons.history),
                                    title: Text(
                                      record.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      [
                                        record.agentTitle,
                                        l.cachedTokensLabel,
                                      ].whereType<String>().join(' · '),
                                    ),
                                    onTap: () {
                                      if (original != chat.activeId) return;
                                      Navigator.pop(sheet);
                                      input.text = chat.selectConversation(
                                        record.id,
                                        currentDraft: input.text,
                                      );
                                    },
                                  ),
                            ],
                          ),
                        ),
                      ),
                    const Divider(height: 1),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final action in actions)
                            ListTile(
                              key: Key(action.$1),
                              visualDensity:
                                  MediaQuery.sizeOf(sheet).height < 700
                                  ? VisualDensity.compact
                                  : null,
                              onLongPress:
                                  action.$1.startsWith('local-') &&
                                      chat.entries.isNotEmpty
                                  ? () {
                                      Navigator.pop(sheet);
                                      startAssistant(
                                        context,
                                        chat,
                                        locals!.firstWhere(
                                          (a) => 'local-${a.id}' == action.$1,
                                        ),
                                        input,
                                        handoff: true,
                                      );
                                    }
                                  : null,
                              leading: PlatformIcon(action.$2, size: 19),
                              minLeadingWidth: 22,
                              horizontalTitleGap: 12,
                              title: Text(action.$3),
                              onTap: () {
                                Navigator.pop(sheet);
                                if (chat.activeId == original) action.$4();
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    const pillFill = Colors.transparent;
    const pillBorder = BorderSide.none;

    final activeConv = chat.activeConversation;
    final host = connection.verifiedHost;
    final displayHostLabel =
        chat.hostLabelFor(activeConv) ?? host?.displayLabel;
    final agent = connection.selectedAgent;
    final rawTitle = (activeConv != null && chat.entries.isNotEmpty)
        ? activeConv.title
        : l10n.headerNewChatTitle;
    final title =
        rawTitle.contains('/') &&
            rawTitle.split('/').last.trim().isNotEmpty &&
            (rawTitle.startsWith('/') ||
                rawTitle.startsWith('目录') ||
                rawTitle.startsWith('Directory'))
        ? rawTitle.split('/').last
        : rawTitle;
    final target =
        activeConv?.hostKey ?? connection.reconnectHostKey ?? host?.hostKey;
    final retrying =
        connection.isAutoReconnecting && connection.reconnectHostKey == target;
    final connected =
        chat.isActiveConversationOnline ||
        (target != null &&
            connection.isHostConnected(target) &&
            !retrying &&
            !chat.activeTurnInterrupted &&
            (activeConv?.remoteSessionId == null || chat.entries.isEmpty) &&
            connection.errorStage == null);
    final offline =
        !chat.local && !connection.isDemoMode && target != null && !connected;
    final pending = offline && (retrying || connection.busy);
    final String statusText;
    final Color statusDotColor;
    if (chat.local) {
      statusText = [
        activeConv?.assistantId == 'general'
            ? localText(context, '通用助手', 'General assistant')
            : activeConv?.agentTitle ?? localText(context, '本地 AI', 'Local AI'),
        activeConv?.hostLabel,
        activeConv?.modelId,
        if (chat.toolScope != null)
          'SSH · ${chat.toolScope!.host.displayLabel}',
      ].whereType<String>().join(' · ');
      statusDotColor = colors.primary;
    } else if (retrying && offline) {
      final targetLabel =
          connection.hostDisplayLabel(connection.reconnectHostKey) ??
          displayHostLabel ??
          l10n.hostLabel;
      statusText = l10n.headerReconnectingLine(
        connection.reconnectAttempt.clamp(1, connection.reconnectMaxAttempts),
        connection.reconnectMaxAttempts,
        targetLabel,
      );
      statusDotColor = colors.caution;
    } else if (connected) {
      statusText = l10n.headerConnectedLine(displayHostLabel ?? l10n.hostLabel);
      statusDotColor = colors.success;
    } else if (offline) {
      final label =
          displayHostLabel ??
          connection.hostDisplayLabel(target) ??
          l10n.hostLabel;
      statusText =
          connection.reconnectExhausted && connection.reconnectHostKey == target
          ? l10n.headerReconnectFailedLine(label)
          : l10n.headerOfflineHostLine(label);
      statusDotColor = pending ? colors.caution : colors.error;
    } else {
      statusText = l10n.headerDisconnectedLine;
      statusDotColor = colors.outline;
    }
    final runningBg = chat.runningCount;

    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final history = _GlassCircleButton(
      buttonKey: const Key('historyOpen'),
      tooltip: l10n.hostsAndChats,
      fill: pillFill,
      border: pillBorder,
      onTap: onOpenDrawer,
      badgeCount: runningBg > 0 ? runningBg : null,
      icon: UiGlyph.sidebar,
    );
    final more = _GlassCircleButton(
      buttonKey: const Key('chatMore'),
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      fill: pillFill,
      border: pillBorder,
      onTap: () => _more(context),
      icon: UiGlyph.more,
      onHold: () => adaptiveQuickMenu(
        context,
        {
          l10n.hostsAndChats: () => showTargets(context),
          l10n.inChatSearchHint: ?onToggleSearch,
          l10n.settingsTitle: onOpenSettings,
        },
        l10n.cancelAction,
        () => _more(context),
      ),
    );

    if (ios) {
      final action = offline
          ? l10n.reconnectAction
          : localText(context, '切换主机和 Agent', 'Switch host and agent');
      final targetButton = Stack(
        children: [
          _GlassCircleButton(
            buttonKey: offline
                ? const Key('retryReconnectButton')
                : const Key('agentStatusPill'),
            tooltip: [title, statusText, if (!pending) action].join(' · '),
            fill: pillFill,
            border: pillBorder,
            icon: offline ? UiGlyph.refreshRounded : UiGlyph.swapHorizRounded,
            onTap: offline
                ? (pending ? null : onReconnect)
                : () => showTargets(context),
            onHold: () => showTargets(context),
          ),
          Positioned(
            right: 4,
            top: 5,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusDotColor,
                  border: Border.all(color: colors.surface, width: 1.4),
                ),
                child: const SizedBox.square(dimension: 10),
              ),
            ),
          ),
        ],
      );
      // Only the two islands participate in hit testing. The status-bar
      // scrim ends above the buttons and lets the list handle gestures.
      final top = MediaQuery.paddingOf(context).top;
      return Stack(
        children: [
          if (top > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 4,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        colors.surface,
                        colors.surface,
                        colors.surface.withValues(alpha: 0),
                      ],
                      stops: const [0, .73, 1],
                    ),
                  ),
                ),
              ),
            ),
          IgnorePointer(
            ignoring: hideControls,
            child: AnimatedOpacity(
              opacity: hideControls ? 0 : 1,
              duration:
                  UiTokens.of(context).motion &&
                      !MediaQuery.disableAnimationsOf(context)
                  ? const Duration(milliseconds: 140)
                  : Duration.zero,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _ControlIsland(child: history),
                      _ControlIsland(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [targetButton, more],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final controls = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: UiMetrics.hit),
      child: Row(
        children: [
          // Circular Menu Key (ALWAYS enabled even while streaming!)
          history,
          const SizedBox(width: 8),

          // Dual-line Title + Status Pill
          Expanded(
            flex: 5,
            child: Material(
              color: pillFill,
              shape: StadiumBorder(side: pillBorder),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: offline
                    ? const Key('retryReconnectButton')
                    : const Key('agentStatusPill'),
                onTap: offline
                    ? (pending ? null : onReconnect)
                    : () => showTargets(context),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (pending)
                            SizedBox.square(
                              dimension: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                color: statusDotColor,
                              ),
                            )
                          else if (offline)
                            PlatformIcon(
                              Icons.refresh_rounded,
                              size: 15,
                              color: statusDotColor,
                              semanticLabel: l10n.reconnectAction,
                            )
                          else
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
                              chat.local
                                  ? '$statusText ⌄'
                                  : '${[statusText, if (activeConv?.agentTitle != null || agent != null) activeConv?.agentTitle ?? agent!.title].join(' · ')}${offline ? '' : '  ⌄'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    fontSize: 11,
                                    height: 1.2,
                                    color: offline
                                        ? statusDotColor
                                        : colors.onSurfaceVariant,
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

          more,
        ],
      ),
    );

    return AdaptiveSurface(
      flutterGlass: true,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: controls,
        ),
      ),
    );
  }
}

class _ControlIsland extends StatelessWidget {
  const _ControlIsland({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const radius = BorderRadius.all(Radius.circular(UiMetrics.hit / 2));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? .25 : .12),
                    blurRadius: 12,
                    spreadRadius: -3,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: AdaptiveSurface(
                  flutterGlass: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: dark ? .24 : .88),
                        width: .8,
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  final Key? buttonKey;
  final String tooltip;
  final Color fill;
  final BorderSide border;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final UiGlyph icon;
  final int? badgeCount;

  const _GlassCircleButton({
    this.buttonKey,
    required this.tooltip,
    required this.fill,
    required this.border,
    required this.onTap,
    required this.icon,
    this.onHold,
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
              onLongPress: onHold,
              child: SizedBox(
                width: UiMetrics.hit,
                height: UiMetrics.hit,
                child: AdaptiveGlyph(
                  icon,
                  size: UiMetrics.action,
                  color: colors.onSurface,
                ),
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
