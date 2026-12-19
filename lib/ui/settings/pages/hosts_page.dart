import 'local_controls.dart';

import 'package:flutter/material.dart';

import '../../../domain/agent_profile.dart';
import '../../../domain/host_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../../state/workspace_controller.dart';
import '../../workspace/workspaces_page.dart';
import '../settings_registry.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'agent_hub_page.dart';
import 'agents_backends_page.dart';
import 'host_connection_page.dart';
import 'network_diagnostics_page.dart';
import 'remote_environment_page.dart';

/// Host navigation (`设置 -> 主机与连接`) with iOS inset-grouped layout, live
/// status indicators, integrated network diagnostics, and host-linked actions.
class HostsPage extends StatelessWidget {
  final ConnectionController connection;
  final ChatController chat;
  final WorkspaceController? workspaces;
  final ValueChanged<AgentProfile> onOpenAgent;
  final HostProfile? host;
  final SettingsDependencies? deps;

  const HostsPage({
    super.key,
    required this.connection,
    required this.chat,
    required this.onOpenAgent,
    this.host,
    this.workspaces,
    this.deps,
  });

  String _text(BuildContext context, String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  String _status(BuildContext context, HostProfile h) =>
      switch (connection.hostLinkState(h.hostKey)) {
        HostLinkState.offline => _text(context, '未连接', 'Disconnected'),
        HostLinkState.connecting => _text(context, '连接中', 'Connecting'),
        HostLinkState.connected => _text(context, 'SSH 已连接', 'SSH connected'),
        HostLinkState.reconnecting => _text(context, '重新连接中', 'Reconnecting'),
        HostLinkState.error => _text(context, '连接失败', 'Connection failed'),
      };

  Color _statusColor(HostProfile h, ColorScheme cs) =>
      switch (connection.hostLinkState(h.hostKey)) {
        HostLinkState.connected => IosSettingsColors.green,
        HostLinkState.connecting ||
        HostLinkState.reconnecting => IosSettingsColors.orange,
        HostLinkState.error => IosSettingsColors.red,
        HostLinkState.offline => cs.outline,
      };

  String _summary(BuildContext context, HostProfile h) {
    final chats = chat.conversations.values.where(
      (c) => c.hostKey == h.hostKey,
    );
    final running = chats.where((c) => chat.isConversationRunning(c.id)).length;
    final pending = chats.where((c) => chat.hasPendingApproval(c.id)).length;
    return _text(
      context,
      '$running 个运行任务 · $pending 个待审批',
      '$running running · $pending approvals',
    );
  }

  Future<void> _edit(BuildContext context, {HostProfile? target}) =>
      SettingsRouter.pushPage<void>(
        context,
        HostConnectionPage(
          connection: connection,
          chatRunning: false,
          onOpenAgent: onOpenAgent,
          initialHost: target,
          addNew: target == null,
          editorOnly: true,
        ),
      );

  Future<void> _remove(BuildContext context, HostProfile target) async {
    final active = chat.conversations.values
        .where(
          (c) =>
              c.hostKey == target.hostKey &&
              (chat.isConversationRunning(c.id) ||
                  chat.hasPendingApproval(c.id)),
        )
        .isNotEmpty;
    if (active) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _text(
              context,
              '请先处理此主机的运行任务和审批，再移除主机。',
              'Finish this host’s tasks and approvals before removing it.',
            ),
          ),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_text(context, '移除主机？', 'Remove host?')),
        content: Text(
          _text(
            context,
            '将断开连接并删除此主机的已保存凭据。历史会话与工作区保留，不会影响其他主机。',
            'Disconnect and delete saved credentials for this host. Conversation history and workspaces are preserved. Other hosts are unaffected.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppLocalizations.of(ctx).cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppLocalizations.of(ctx).forgetAction),
          ),
        ],
      ),
    );
    if (confirmed == true) await connection.forgetHost(target);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([connection, chat]),
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final colors = Theme.of(context).colorScheme;
      final target = host == null
          ? null
          : connection.resolveHost(host!.hostKey);
      final hosts = connection.savedHosts.values.toList()
        ..sort((a, b) {
          if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
          final group = a.group.compareTo(b.group);
          return group != 0 ? group : a.displayLabel.compareTo(b.displayLabel);
        });
      final events = chat.conversations.values
          .where(
            (c) =>
                (host == null || c.hostKey == host!.hostKey) &&
                (chat.isConversationRunning(c.id) ||
                    chat.hasPendingApproval(c.id) ||
                    chat.hasUnreadReply(c.id)),
          )
          .toList();

      return SettingsPageScaffold(
        title: host?.displayLabel ?? _text(context, '主机', 'Hosts'),
        actions: [
          IconButton(
            tooltip: target == null
                ? l10n.addNewHostTitle
                : _text(context, '编辑主机', 'Edit host'),
            icon: Icon(target == null ? Icons.add : Icons.edit_outlined),
            onPressed: () => _edit(context, target: target),
          ),
        ],
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
          children: [
            if (host == null) ...[
              SettingsSectionGroup(
                title: _text(context, '已保存主机', 'Saved hosts'),
                children: [
                  if (hosts.isEmpty)
                    ListTile(
                      leading: const IosLeadingBadge(
                        icon: Icons.dns_outlined,
                        color: IosSettingsColors.blue,
                      ),
                      title: Text(
                        _text(
                          context,
                          '添加主机，开始使用 Agent 和工作区',
                          'Add a host to access agents and workspaces',
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _edit(context),
                    )
                  else
                    for (final h in hosts)
                      ListTile(
                        key: ValueKey('hostDetail_${h.hostKey}'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: GestureDetector(
                          onTap: () => connection.renameHostLabel(
                            h.copyWith(favorite: !h.favorite),
                            h.label,
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              IosLeadingBadge(
                                icon: h.favorite
                                    ? Icons.star_rounded
                                    : Icons.dns_outlined,
                                color: h.favorite
                                    ? IosSettingsColors.orange
                                    : IosSettingsColors.blue,
                              ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: _statusColor(h, colors),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: SettingsPageScaffold.cardColor(
                                        context,
                                      ),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        onLongPress: () async {
                          var name = h.group;
                          final value = await showDialog<String>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: Text(_text(context, '主机分组', 'Host group')),
                              content: TextFormField(
                                initialValue: name,
                                autofocus: true,
                                maxLength: 48,
                                onChanged: (v) => name = v,
                              ),
                              actions: [
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(c, name.trim()),
                                  child: Text(_text(context, '保存', 'Save')),
                                ),
                              ],
                            ),
                          );
                          if (value != null &&
                              connection.savedHosts[h.hostKey] == h) {
                            await connection.renameHostLabel(
                              h.copyWith(group: value),
                              h.label,
                            );
                          }
                        },
                        title: Text(
                          h.group.isEmpty
                              ? h.displayLabel
                              : '${h.group} · ${h.displayLabel}',
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          '${h.user}@${h.host}:${h.port}\n${_status(context, h)} · ${_summary(context, h)}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        isThreeLine: true,
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                        onTap: () => SettingsRouter.pushPage(
                          context,
                          HostsPage(
                            connection: connection,
                            chat: chat,
                            onOpenAgent: onOpenAgent,
                            host: h,
                            workspaces: workspaces,
                            deps: deps,
                          ),
                        ),
                      ),
                ],
              ),
              const SizedBox(height: 18),
              SettingsSectionGroup(
                title: _text(context, '连接与诊断', 'Connection & Diagnostics'),
                children: [
                  SwitchListTile.adaptive(
                    title: Text(l10n.autoReconnectLastHostTitle),
                    value: connection.autoReconnectLastHost,
                    onChanged: connection.setAutoReconnectLastHost,
                  ),
                  SettingsNavRow(
                    key: const Key('hosts_entry_diagnostics'),
                    icon: Icons.speed_rounded,
                    iconColor: IosSettingsColors.teal,
                    title: l10n.settingsEntryDiagnostics,
                    subtitle: connection.latency == null
                        ? _text(
                            context,
                            '查看延迟、连接阶段与排障信息',
                            'Inspect latency, connection stage and diagnostics',
                          )
                        : l10n.latencyMs(connection.latency!.rttMs),
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      NetworkDiagnosticsPage(connection: connection),
                    ),
                  ),
                ],
              ),
            ] else if (target == null) ...[
              SettingsSectionGroup(
                title: _text(context, '主机状态', 'Host status'),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _text(
                        context,
                        '主机已移除，历史会话仍然保留。',
                        'Host removed. Conversation history is preserved.',
                      ),
                    ),
                  ),
                ],
              ),
            ] else ...[
              // Single Host Overview Card
              SettingsSectionGroup(
                title: _text(context, '连接状态', 'Connection'),
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    leading: IosLeadingBadge(
                      icon: Icons.dns_outlined,
                      color: _statusColor(target, colors),
                    ),
                    title: Text(
                      '${target.user}@${target.host}:${target.port}',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(_status(context, target)),
                    trailing: FilledButton.tonal(
                      onPressed: connection.busy
                          ? null
                          : () async {
                              final ok = await connection.switchHost(target);
                              if (context.mounted && !ok) {
                                await _edit(context, target: target);
                              }
                            },
                      child: Text(_text(context, '连接', 'Connect')),
                    ),
                  ),
                  if (chat.local && target.fingerprint.isNotEmpty)
                    SettingsNavRow(
                      icon: Icons.auto_awesome_outlined,
                      iconColor: IosSettingsColors.purple,
                      title: _text(
                        context,
                        '将此主机用于当前本地 AI',
                        'Use with current local AI',
                      ),
                      onTap: () => localTools(context, chat, initial: target),
                    ),
                ],
              ),
              const SizedBox(height: 18),

              // Host-linked Capabilities
              SettingsSectionGroup(
                title: _text(context, '主机能力与管理', 'Capabilities'),
                children: [
                  SettingsNavRow(
                    key: const Key('hostDetail_entry_agents'),
                    icon: Icons.auto_awesome,
                    iconColor: IosSettingsColors.indigo,
                    title: l10n.settingsEntryAgentHub,
                    subtitle: _text(
                      context,
                      '查看与配置此主机下的 Agent 与额度',
                      'Inspect Agents and usage on this host',
                    ),
                    onTap: () async {
                      if (deps != null) {
                        await SettingsRouter.pushPage(
                          context,
                          AgentHubPage(
                            deps: deps!,
                            initialHostKey: target.hostKey,
                          ),
                        );
                        return;
                      }
                      final ok = await connection.switchHost(target);
                      if (!context.mounted) return;
                      if (!ok) {
                        await _edit(context, target: target);
                        return;
                      }
                      await SettingsRouter.pushPage(
                        context,
                        AgentsBackendsPage(
                          connection: connection,
                          chatRunning: false,
                          onOpenAgent: onOpenAgent,
                        ),
                      );
                    },
                  ),
                  SettingsNavRow(
                    icon: Icons.folder_outlined,
                    iconColor: IosSettingsColors.blue,
                    title: l10n.workspacesTitle,
                    onTap: () async {
                      final controller =
                          workspaces ??
                          WorkspaceController(connection: connection);
                      final owned = workspaces == null;
                      if (!controller.loaded) await controller.load();
                      if (!context.mounted) {
                        if (owned) controller.dispose();
                        return;
                      }
                      await SettingsRouter.pushPage(
                        context,
                        WorkspacesPage(
                          workspaces: controller,
                          hostKey: target.hostKey,
                        ),
                      );
                      if (owned) controller.dispose();
                    },
                  ),
                  SettingsNavRow(
                    key: const Key('hostDetail_entry_remoteEnv'),
                    icon: Icons.settings_remote_outlined,
                    iconColor: IosSettingsColors.teal,
                    title: l10n.agentHubRemoteEnvTitle,
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      RemoteEnvironmentPage(
                        connection,
                        chat.catalog,
                        initialHost: target,
                      ),
                    ),
                  ),
                  SettingsNavRow(
                    key: const Key('hostDetail_entry_diagnostics'),
                    icon: Icons.speed_rounded,
                    iconColor: IosSettingsColors.green,
                    title: l10n.settingsEntryDiagnostics,
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      NetworkDiagnosticsPage(connection: connection),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Host Maintenance
              SettingsSectionGroup(
                title: _text(context, '主机配置与操作', 'Host Actions'),
                children: [
                  SettingsNavRow(
                    icon: Icons.settings_outlined,
                    iconColor: IosSettingsColors.gray,
                    title: _text(context, '编辑连接信息', 'Edit connection'),
                    onTap: () => _edit(context, target: target),
                  ),
                  ListTile(
                    leading: const IosLeadingBadge(
                      icon: Icons.link_off,
                      color: IosSettingsColors.orange,
                    ),
                    title: Text(_text(context, '断开连接', 'Disconnect')),
                    onTap: () async {
                      final running = chat.conversations.values.any(
                        (c) =>
                            c.hostKey == target.hostKey &&
                            chat.isConversationRunning(c.id),
                      );
                      if (running) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _text(
                                context,
                                '请先停止此主机的运行任务。',
                                'Stop this host’s running tasks first.',
                              ),
                            ),
                          ),
                        );
                        return;
                      }
                      await connection.disconnectHost(target);
                    },
                  ),
                  ListTile(
                    leading: const IosLeadingBadge(
                      icon: Icons.delete_outline,
                      color: IosSettingsColors.red,
                    ),
                    title: Text(
                      _text(context, '移除主机', 'Remove host'),
                      style: TextStyle(color: colors.error),
                    ),
                    onTap: () => _remove(context, target),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            SettingsSectionGroup(
              title: _text(context, '任务与待处理', 'Tasks and updates'),
              children: [
                if (events.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _text(
                        context,
                        '暂无运行任务、待审批或未读消息',
                        'No running tasks, approvals or unread replies',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final c in events)
                    ListTile(
                      leading: IosLeadingBadge(
                        icon: chat.hasPendingApproval(c.id)
                            ? Icons.pending_actions
                            : chat.isConversationRunning(c.id)
                            ? Icons.play_circle_outline
                            : Icons.mark_chat_unread_outlined,
                        color: chat.hasPendingApproval(c.id)
                            ? IosSettingsColors.orange
                            : IosSettingsColors.blue,
                      ),
                      title: Text(c.title),
                      subtitle: Text(
                        '${chat.hostLabelFor(c) ?? '—'} · ${c.cwd ?? ''}',
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                      onTap: () {
                        chat.selectConversation(c.id);
                        SettingsRouter.returnToChat(context);
                      },
                    ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
