import 'package:flutter/material.dart';

import '../../../domain/agent_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../theme/app_theme.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'agent_detail_config_page.dart';
import 'custom_agents_page.dart';

class AgentsBackendsPage extends StatefulWidget {
  final ConnectionController connection;
  final bool chatRunning;
  final ValueChanged<AgentProfile> onOpenAgent;
  final VoidCallback? onOpenHostSetup;

  const AgentsBackendsPage({
    super.key,
    required this.connection,
    required this.chatRunning,
    required this.onOpenAgent,
    this.onOpenHostSetup,
  });

  @override
  State<AgentsBackendsPage> createState() => _AgentsBackendsPageState();
}

class _AgentsBackendsPageState extends State<AgentsBackendsPage> {
  late final String _hostKey;
  @override
  void initState() {
    super.initState();
    _hostKey = widget.connection.verifiedHost?.hostKey ?? '__unbound__';
  }

  final _exe = TextEditingController();
  final _cwd = TextEditingController();
  BackendProtocol _manualProtocol = BackendProtocol.acp;

  void _openManual() {
    final l10n = AppLocalizations.of(context);
    final agent = AgentProfile(
      l10n.customBackendTitle,
      _exe.text.trim(),
      _cwd.text.trim(),
      _manualProtocol.defaultArgs,
      _manualProtocol,
    );
    try {
      agent.validatePaths();
    } catch (_) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.stageInvalidAgent)));
      return;
    }
    widget.onOpenAgent(agent);
    SettingsRouter.returnToChat(context);
  }

  @override
  void dispose() {
    _exe.dispose();
    _cwd.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final conn = widget.connection;
        final host = conn.resolveHost(_hostKey);
        if (host != null && conn.verifiedHost?.hostKey != _hostKey) {
          return Scaffold(
            appBar: AppBar(title: Text(host.displayLabel)),
            body: Center(
              child: FilledButton(
                onPressed: () => conn.switchHost(host),
                child: Text(l10n.switchHostTitle),
              ),
            ),
          );
        }
        final verified = host != null;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              '${host?.displayLabel ?? '—'} · ${l10n.settingsEntryAgentsBackends}',
            ),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                if (!verified)
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.settingsAgentsNeedHostHint,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  height: 1.45,
                                ),
                          ),
                          if (widget.onOpenHostSetup != null) ...[
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: widget.onOpenHostSetup,
                              icon: const Icon(Icons.dns_outlined, size: 18),
                              label: Text(l10n.settingsGoToHostSetup),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else ...[
                  SettingsSectionGroup(
                    title: l10n.discoveredAgentsSection,
                    children: [
                      if (conn.candidates.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            l10n.noAgentsFoundHint,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        )
                      else
                        for (final agent in conn.candidates)
                          AgentCandidateRow(
                            agent: agent,
                            onTap: () {
                              widget.onOpenAgent(agent);
                              SettingsRouter.returnToChat(context);
                            },
                            onClone: () => cloneAndCreateAgentFromProfile(
                              context,
                              connection: conn,
                              source: agent,
                              onOpenAgent: widget.onOpenAgent,
                            ),
                            onConfigure: () => SettingsRouter.pushPage(
                              context,
                              AgentDetailConfigPage(
                                connection: conn,
                                agent: agent,
                                onOpenAgent: widget.onOpenAgent,
                              ),
                            ),
                          ),
                      ListTile(
                        key: const Key('openCustomAgentsPage'),
                        leading: Icon(
                          Icons.extension_outlined,
                          color: colors.primary,
                        ),
                        title: Text(l10n.customAgentsTitle),
                        subtitle: Text(
                          l10n.customAgentsCountSubtitle(
                            conn
                                .customAgentsForHost(
                                  conn.verifiedHost?.hostKey ?? '',
                                )
                                .length,
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => SettingsRouter.pushPage(
                          context,
                          CustomAgentsPage(
                            connection: conn,
                            onOpenAgent: widget.onOpenAgent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                    child: Text(
                      l10n.manualBackendToggle,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            l10n.protocolLabel,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          const SizedBox(height: 8),
                          SegmentedButton<BackendProtocol>(
                            segments: [
                              ButtonSegment(
                                value: BackendProtocol.acp,
                                label: Text(l10n.protocolAcp),
                              ),
                              ButtonSegment(
                                value: BackendProtocol.codexJsonl,
                                label: Text(l10n.protocolCodex),
                              ),
                              ButtonSegment(
                                value: BackendProtocol.claudeStreamJson,
                                label: Text(l10n.protocolClaude),
                              ),
                            ],
                            selected: {_manualProtocol},
                            onSelectionChanged: (set) =>
                                setState(() => _manualProtocol = set.first),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('manualExecutable'),
                            controller: _exe,
                            enabled: !widget.chatRunning,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: l10n.executablePathLabel,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('manualWorkingDir'),
                            controller: _cwd,
                            enabled: !widget.chatRunning,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: l10n.workingDirLabel,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            key: const Key('manualOpenChat'),
                            onPressed: widget.chatRunning ? null : _openManual,
                            child: Text(l10n.openChatAction),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SettingsSectionGroup(
                  title: l10n.settingsProtocolGuideTitle,
                  children: [
                    _ProtocolGuideTile(
                      icon: Icons.auto_awesome_rounded,
                      title: l10n.protocolAcp,
                      description: l10n.settingsProtocolAcpDesc,
                    ),
                    _ProtocolGuideTile(
                      icon: Icons.terminal_rounded,
                      title: l10n.protocolCodex,
                      description: l10n.settingsProtocolCodexDesc,
                    ),
                    _ProtocolGuideTile(
                      icon: Icons.psychology_outlined,
                      title: l10n.protocolClaude,
                      description: l10n.settingsProtocolClaudeDesc,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class AgentCandidateRow extends StatelessWidget {
  final AgentProfile agent;
  final VoidCallback onTap;
  final VoidCallback? onClone;
  final VoidCallback? onConfigure;

  const AgentCandidateRow({
    super.key,
    required this.agent,
    required this.onTap,
    this.onClone,
    this.onConfigure,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(_iconFor(agent.protocol), color: colors.primary),
      title: Row(
        children: [
          Flexible(
            child: Text(
              agent.title,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              protocolDisplayName(l10n, agent.protocol),
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: colors.onSecondaryContainer),
            ),
          ),
        ],
      ),
      subtitle: Text(
        agent.executable,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onClone != null)
            IconButton(
              key: Key('cloneAgent_${agent.title}_${agent.executable}'),
              tooltip: l10n.cloneAndCreateAgentTooltip,
              icon: const Icon(Icons.content_copy_rounded, size: 18),
              onPressed: onClone,
            ),
          if (onConfigure != null)
            IconButton(
              tooltip: l10n.configureAgentTooltip,
              icon: const Icon(Icons.tune_rounded, size: 19),
              onPressed: onConfigure,
            ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
      onTap: onTap,
    );
  }

  IconData _iconFor(BackendProtocol protocol) => switch (protocol) {
    BackendProtocol.acp => Icons.auto_awesome_rounded,
    BackendProtocol.codexJsonl => Icons.terminal_rounded,
    BackendProtocol.claudeStreamJson => Icons.psychology_outlined,
  };
}

class _ProtocolGuideTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _ProtocolGuideTile({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, size: 20, color: colors.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        description,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: colors.onSurfaceVariant, height: 1.4),
      ),
    );
  }
}
