import 'dart:async';

import 'package:flutter/material.dart';

import '../../../domain/host_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../dashboard/quota_dashboard_page.dart';
import '../settings_registry.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'agent_detail_config_page.dart';
import 'agents_backends_page.dart';
import 'assistant_page.dart';
import 'backup_and_channels_page.dart';
import 'custom_agents_page.dart';
import 'host_connection_page.dart';
import 'remote_environment_page.dart';
import 'tool_hub.dart';

/// Unified Agent Hub (`设置 -> Agent 中心`) consolidating local Agents, Model
/// Channels, Tools & Tasks, remote host Agents, Quota & Usage, and Remote
/// Agent Environment with an iOS-styled top host switcher (`本机` / any host).
class AgentHubPage extends StatefulWidget {
  static const String localTargetKey = '__local__';

  final SettingsDependencies deps;
  final String? initialHostKey;

  const AgentHubPage({
    super.key,
    required this.deps,
    this.initialHostKey,
  });

  @override
  State<AgentHubPage> createState() => _AgentHubPageState();
}

class _AgentHubPageState extends State<AgentHubPage> {
  late String _selectedKey;

  @override
  void initState() {
    super.initState();
    final conn = widget.deps.connection;
    if (widget.initialHostKey != null && widget.initialHostKey!.isNotEmpty) {
      _selectedKey = widget.initialHostKey!;
    } else if (conn.verifiedHost != null) {
      _selectedKey = conn.verifiedHost!.hostKey;
    } else if (conn.savedHosts.isNotEmpty) {
      _selectedKey = conn.savedHosts.values.first.hostKey;
    } else {
      _selectedKey = AgentHubPage.localTargetKey;
    }
  }

  List<HostProfile> _sortedHosts(ConnectionController conn) {
    final map = <String, HostProfile>{
      ...conn.savedHosts,
      if (conn.verifiedHost != null)
        conn.verifiedHost!.hostKey: conn.verifiedHost!,
    };
    final list = map.values.toList()
      ..sort((a, b) {
        if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
        final g = a.group.compareTo(b.group);
        return g != 0 ? g : a.displayLabel.compareTo(b.displayLabel);
      });
    return list;
  }

  Color _dotColor(ConnectionController conn, HostProfile h, ColorScheme cs) =>
      switch (conn.hostLinkState(h.hostKey)) {
        HostLinkState.connected => IosSettingsColors.green,
        HostLinkState.connecting ||
        HostLinkState.reconnecting => IosSettingsColors.orange,
        HostLinkState.error => IosSettingsColors.red,
        HostLinkState.offline => cs.outline,
      };

  String _hostStatusLabel(
    BuildContext context,
    ConnectionController conn,
    HostProfile h,
  ) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return switch (conn.hostLinkState(h.hostKey)) {
      HostLinkState.connected => zh ? 'SSH 已连接' : 'SSH connected',
      HostLinkState.connecting => zh ? '连接中…' : 'Connecting…',
      HostLinkState.reconnecting => zh ? '重新连接中…' : 'Reconnecting…',
      HostLinkState.error => zh ? '连接异常' : 'Connection error',
      HostLinkState.offline => zh ? '未连接' : 'Disconnected',
    };
  }

  Future<void> _selectHost(HostProfile host) async {
    setState(() => _selectedKey = host.hostKey);
    final conn = widget.deps.connection;
    if (conn.verifiedHost?.hostKey != host.hostKey &&
        conn.isHostConnected(host.hostKey)) {
      conn.focusHost(host);
    }
  }

  Future<void> _connectHost(HostProfile host) async {
    final conn = widget.deps.connection;
    final ok = await conn.switchHost(host);
    if (!mounted || ok) return;
    await SettingsRouter.pushPage(
      context,
      HostConnectionPage(
        connection: conn,
        chatRunning: false,
        onOpenAgent: widget.deps.onOpenAgent,
        initialHost: host,
        editorOnly: true,
      ),
    );
  }

  void _openQuota({String? hostKey}) {
    final deps = widget.deps;
    SettingsRouter.pushPage(
      context,
      QuotaDashboardPage(
        chat: deps.chat,
        initialHostKey: hostKey,
        onSelect: (target) {
          final current = deps.connection.resolveHost(target.host.hostKey);
          if (current?.poolKey != target.host.poolKey) return;
          deps.connection.focusHost(target.host, agent: target.agent);
          deps.onOpenAgent(target.agent);
          SettingsRouter.returnToChat(context);
        },
      ),
    );
  }

  void _openRemoteEnv(HostProfile? host) {
    final deps = widget.deps;
    SettingsRouter.pushPage(
      context,
      RemoteEnvironmentPage(
        deps.connection,
        deps.chat.catalog,
        initialHost: host,
        onHosts: () => SettingsRouter.open(
          context,
          deps,
          route: SettingsRouteId.hostConnection,
        ),
      ),
    );
  }

  void _openModelChannels() {
    final deps = widget.deps;
    SettingsRouter.pushPage(
      context,
      ModelChannelsPage(
        connection: deps.connection,
        chat: deps.chat,
        clearInput: deps.onClearedHistory,
      ),
    );
  }

  void _openToolHub() {
    SettingsRouter.pushPage(context, ToolHub(widget.deps.chat));
  }

  void _openLocalAssistants() {
    final deps = widget.deps;
    SettingsRouter.pushPage(
      context,
      AssistantPage(
        deps.chat,
        clear: deps.onClearedHistory,
        remote: () => setState(() {
          final hosts = _sortedHosts(deps.connection);
          if (hosts.isNotEmpty) _selectedKey = hosts.first.hostKey;
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deps = widget.deps;
    return ListenableBuilder(
      listenable: Listenable.merge([deps.connection, deps.chat]),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final colors = Theme.of(context).colorScheme;
        final hosts = _sortedHosts(deps.connection);
        final isLocal =
            _selectedKey == AgentHubPage.localTargetKey ||
            hosts.every((h) => h.hostKey != _selectedKey);
        final selectedHost = isLocal
            ? null
            : hosts.firstWhere((h) => h.hostKey == _selectedKey);
        final isFocusedHost =
            selectedHost != null &&
            deps.connection.verifiedHost?.hostKey == selectedHost.hostKey;

        return SettingsPageScaffold(
          title: l10n.settingsEntryAgentHub,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              // 1. iOS-style Horizontal Host Switcher
              IosHostPillBar(
                items: [
                  IosPillItem(
                    key: const Key('agentHubHostChip_local'),
                    icon: Icons.smartphone_rounded,
                    label: l10n.agentHubLocalTarget,
                    selected: isLocal,
                    onTap: () => setState(
                      () => _selectedKey = AgentHubPage.localTargetKey,
                    ),
                  ),
                  for (final h in hosts)
                    IosPillItem(
                      key: Key('agentHubHostChip_${h.hostKey}'),
                      dotColor: _dotColor(deps.connection, h, colors),
                      label: h.displayLabel,
                      selected: !isLocal && selectedHost?.hostKey == h.hostKey,
                      onTap: () => unawaited(_selectHost(h)),
                    ),
                ],
                action: (
                  key: const Key('agentHubAddHostChip'),
                  label: l10n.addNewHostTitle,
                  icon: Icons.add,
                  onTap: () => SettingsRouter.pushPage(
                    context,
                    HostConnectionPage(
                      connection: deps.connection,
                      chatRunning: false,
                      onOpenAgent: deps.onOpenAgent,
                      addNew: true,
                      editorOnly: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              if (isLocal) ...[
                SettingsSectionGroup(
                  title: l10n.agentHubLocalSection,
                  children: [
                    SettingsNavRow(
                      key: const Key('agentHub_localAssistants'),
                      icon: Icons.people_outline,
                      iconColor: IosSettingsColors.indigo,
                      title: l10n.agentHubManageLocalAgents,
                      subtitle: l10n.agentHubManageLocalAgentsSubtitle,
                      onTap: _openLocalAssistants,
                    ),
                    SettingsNavRow(
                      key: const Key('agentHub_modelChannels'),
                      icon: Icons.cloud_outlined,
                      iconColor: IosSettingsColors.blue,
                      title: l10n.modelChannelsTitle,
                      subtitle: l10n.agentHubModelChannelsSubtitle,
                      onTap: _openModelChannels,
                    ),
                    SettingsNavRow(
                      key: const Key('agentHub_toolHub'),
                      icon: Icons.build_outlined,
                      iconColor: IosSettingsColors.orange,
                      title: l10n.agentHubToolsTasksTitle,
                      subtitle: l10n.agentHubToolsTasksSubtitle,
                      onTap: _openToolHub,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SettingsSectionGroup(
                  title: l10n.agentHubUsageAndEnvSection,
                  children: [
                    SettingsNavRow(
                      key: const Key('agentHub_quotaDashboard'),
                      icon: Icons.data_usage_rounded,
                      iconColor: IosSettingsColors.purple,
                      title: l10n.quotaDashboardTitle,
                      subtitle: l10n.agentHubQuotaAllHostsSubtitle,
                      onTap: () => _openQuota(),
                    ),
                    if (hosts.isNotEmpty)
                      SettingsNavRow(
                        key: const Key('agentHub_remoteEnv'),
                        icon: Icons.settings_remote_outlined,
                        iconColor: IosSettingsColors.teal,
                        title: l10n.agentHubRemoteEnvTitle,
                        subtitle: l10n.agentHubRemoteEnvSubtitle,
                        onTap: () => _openRemoteEnv(hosts.first),
                      ),
                  ],
                ),
              ] else ...[
                SettingsSectionGroup(
                  title:
                      '${selectedHost!.displayLabel} · ${_hostStatusLabel(context, deps.connection, selectedHost)}',
                  children: [
                    if (!isFocusedHost)
                      ListTile(
                        key: const Key('agentHub_connectSelectedHost'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: const IosLeadingBadge(
                          icon: Icons.sync_rounded,
                          color: IosSettingsColors.blue,
                        ),
                        title: Text(l10n.agentHubConnectToInspectTitle),
                        subtitle: Text(
                          '${selectedHost.user}@${selectedHost.host}:${selectedHost.port}',
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: deps.connection.busy
                              ? null
                              : () => unawaited(_connectHost(selectedHost)),
                          child: Text(l10n.switchHostTitle),
                        ),
                      )
                    else if (deps.connection.candidates.isEmpty)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: const IosLeadingBadge(
                          icon: Icons.auto_awesome_outlined,
                          color: IosSettingsColors.indigo,
                        ),
                        title: Text(l10n.noAgentsFoundHint),
                        trailing: TextButton(
                          onPressed: () => SettingsRouter.pushPage(
                            context,
                            AgentsBackendsPage(
                              connection: deps.connection,
                              chatRunning: deps.chat.running,
                              onOpenAgent: deps.onOpenAgent,
                              onOpenHostSetup: () => SettingsRouter.open(
                                context,
                                deps,
                                route: SettingsRouteId.hostConnection,
                              ),
                            ),
                          ),
                          child: Text(l10n.agentHubMoreBackendsAction),
                        ),
                      )
                    else ...[
                      for (final agent in deps.connection.candidates)
                        AgentCandidateRow(
                          agent: agent,
                          onTap: () {
                            deps.onOpenAgent(agent);
                            SettingsRouter.returnToChat(context);
                          },
                          onClone: () => cloneAndCreateAgentFromProfile(
                            context,
                            connection: deps.connection,
                            source: agent,
                            onOpenAgent: deps.onOpenAgent,
                          ),
                          onConfigure: () => SettingsRouter.pushPage(
                            context,
                            AgentDetailConfigPage(
                              connection: deps.connection,
                              agent: agent,
                              onOpenAgent: deps.onOpenAgent,
                            ),
                          ),
                        ),
                      SettingsNavRow(
                        key: const Key('agentHub_customAgents'),
                        icon: Icons.tune_rounded,
                        iconColor: IosSettingsColors.gray,
                        title: l10n.agentHubMoreBackendsTitle,
                        subtitle: l10n.agentHubMoreBackendsSubtitle,
                        onTap: () => SettingsRouter.pushPage(
                          context,
                          AgentsBackendsPage(
                            connection: deps.connection,
                            chatRunning: deps.chat.running,
                            onOpenAgent: deps.onOpenAgent,
                            onOpenHostSetup: () => SettingsRouter.open(
                              context,
                              deps,
                              route: SettingsRouteId.hostConnection,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 18),

                SettingsSectionGroup(
                  title: l10n.agentHubUsageAndEnvSection,
                  children: [
                    SettingsNavRow(
                      key: const Key('agentHub_quotaDashboard'),
                      icon: Icons.data_usage_rounded,
                      iconColor: IosSettingsColors.purple,
                      title: l10n.quotaDashboardTitle,
                      subtitle: selectedHost.displayLabel,
                      onTap: () => _openQuota(hostKey: selectedHost.hostKey),
                    ),
                    SettingsNavRow(
                      key: const Key('agentHub_remoteEnv'),
                      icon: Icons.settings_remote_outlined,
                      iconColor: IosSettingsColors.teal,
                      title: l10n.agentHubRemoteEnvTitle,
                      subtitle: selectedHost.displayLabel,
                      onTap: () => _openRemoteEnv(selectedHost),
                    ),
                    if (isFocusedHost)
                      SettingsNavRow(
                        key: const Key('agentHub_customWrappers'),
                        icon: Icons.extension_outlined,
                        iconColor: IosSettingsColors.indigo,
                        title: l10n.customAgentsTitle,
                        subtitle: selectedHost.displayLabel,
                        onTap: () => SettingsRouter.pushPage(
                          context,
                          CustomAgentsPage(
                            connection: deps.connection,
                            onOpenAgent: deps.onOpenAgent,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),

                SettingsSectionGroup(
                  title: l10n.agentHubLocalSection,
                  children: [
                    SettingsNavRow(
                      key: const Key('agentHub_modelChannels'),
                      icon: Icons.cloud_outlined,
                      iconColor: IosSettingsColors.blue,
                      title: l10n.modelChannelsTitle,
                      subtitle: l10n.agentHubModelChannelsSubtitle,
                      onTap: _openModelChannels,
                    ),
                    SettingsNavRow(
                      key: const Key('agentHub_toolHub'),
                      icon: Icons.build_outlined,
                      iconColor: IosSettingsColors.orange,
                      title: l10n.agentHubToolsTasksTitle,
                      subtitle: l10n.agentHubToolsTasksSubtitle,
                      onTap: _openToolHub,
                    ),
                    SettingsNavRow(
                      key: const Key('agentHub_localAssistants'),
                      icon: Icons.people_outline,
                      iconColor: IosSettingsColors.indigo,
                      title: l10n.agentHubManageLocalAgents,
                      subtitle: l10n.agentHubManageLocalAgentsSubtitle,
                      onTap: _openLocalAssistants,
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
