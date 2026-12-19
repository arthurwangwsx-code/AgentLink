import '../../../runtime/local_catalog.dart';
import 'remote_environment_page.dart';
import 'local_controls.dart';
import '../../../backends/codex_runtime.dart';
import '../../../backends/hosted_acp_runtime.dart';

import 'package:flutter/material.dart';

import '../../../backends/remote_env_prefix.dart';
import '../../../domain/agent_profile.dart';
import '../../../domain/custom_agent_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../chat/model_effort_sheet.dart';
import '../../theme/app_theme.dart';
import '../settings_router.dart';
import 'agent_instruction_file_page.dart';
import 'agent_inventory_page.dart';

/// Per-Agent configuration detail page (aligned with dsh-Go's
/// agent_settings_page.dart): status/executable, "Chat now" CTA, default model
/// policy (Follow Last vs Pinned Default), launch overrides, and remote
/// AGENTS.md / CLAUDE.md editor.
class AgentDetailConfigPage extends StatefulWidget {
  final ConnectionController connection;
  final AgentProfile agent;
  final ValueChanged<AgentProfile> onOpenAgent;

  const AgentDetailConfigPage({
    super.key,
    required this.connection,
    required this.agent,
    required this.onOpenAgent,
  });

  @override
  State<AgentDetailConfigPage> createState() => _AgentDetailConfigPageState();
}

class _AgentDetailConfigPageState extends State<AgentDetailConfigPage> {
  late TextEditingController _extraArgs;
  late TextEditingController _envVars;
  late DefaultModelPolicy _policy;
  late bool? _persistentSessions;
  late bool _dedicated;
  bool _preparingRuntime = false;

  late final String _hostKey;
  String get _backendId => ConnectionController.backendIdFor(widget.agent);

  @override
  void initState() {
    super.initState();
    _hostKey = widget.connection.verifiedHost?.hostKey ?? '__unbound__';
    final cfg = widget.connection.backendConfigFor(_hostKey, _backendId);
    _policy = cfg.defaultPolicy;
    _persistentSessions = cfg.persistencePreference;
    _dedicated = cfg.dedicatedCodex;
    _extraArgs = TextEditingController(text: cfg.extraArgs);
    _envVars = TextEditingController(text: formatEnvVarsBlock(cfg.envVars));
  }

  @override
  void dispose() {
    _extraArgs.dispose();
    _envVars.dispose();
    super.dispose();
  }

  Future<void> _saveOverrides() async {
    final l10n = AppLocalizations.of(context);
    await widget.connection.saveBackendConfig(
      _hostKey,
      _backendId,
      AgentBackendConfig(
        defaultPolicy: _policy,
        persistentSessions: _persistentSessions,
        dedicatedCodex: _persistentSessions == true && _dedicated,
        extraArgs: _extraArgs.text.trim(),
        envVars: parseEnvVarsBlock(_envVars.text),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.savedNotice)));
  }

  Future<void> _prepareRuntime() async {
    final conn = widget.connection;
    final host = conn.resolveHost(_hostKey);
    final credential = host == null
        ? null
        : conn.credentialForMatchingPool(host);
    if (host == null || credential == null) return;
    setState(() => _preparingRuntime = true);
    try {
      final agent = widget.agent.copyWith(
        args: [...widget.agent.args, ...splitCommandLine(_extraArgs.text)],
        envVars: {...widget.agent.envVars, ...parseEnvVarsBlock(_envVars.text)},
      );
      await const NativeCodexRuntimeProvider().prepare(
        conn.transports.resolve(host.transport),
        host,
        credential,
        agent,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).persistentPrepared),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).persistentUnavailable),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _preparingRuntime = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.connection,
    builder: (context, _) {
      if (widget.connection.verifiedHost?.hostKey != _hostKey) {
        return Scaffold(
          appBar: AppBar(title: Text(widget.agent.title)),
          body: Center(
            child: Text(
              AppLocalizations.of(context).settingsAgentsNeedHostHint,
            ),
          ),
        );
      }
      return _build(context);
    },
  );

  Widget _build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final agent = widget.agent;
    final caps = widget.connection.currentCapabilities;

    return Scaffold(
      appBar: AppBar(title: Text(agent.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Hero header card
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: colors.primaryContainer,
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          agent.title,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${protocolDisplayName(l10n, agent.protocol)} · ${agent.executable}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontFamily: 'monospace',
                                color: colors.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('agentDetailChatNow'),
                    onPressed: () {
                      widget.onOpenAgent(agent);
                      SettingsRouter.returnToChat(context);
                    },
                    child: Text(l10n.openChatAction),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            l10n.defaultModelPolicySection.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<DefaultModelPolicy>(
                    segments: [
                      ButtonSegment(
                        value: DefaultModelPolicy.followLast,
                        label: Text(l10n.policyFollowLast),
                      ),
                      ButtonSegment(
                        value: DefaultModelPolicy.pinnedDefault,
                        label: Text(l10n.policyPinnedDefault),
                      ),
                    ],
                    selected: {_policy},
                    onSelectionChanged: (set) {
                      setState(() => _policy = set.first);
                      _saveOverrides();
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _policy == DefaultModelPolicy.followLast
                        ? l10n.policyFollowLastDesc
                        : l10n.policyPinnedDefaultDesc,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const Divider(height: 20),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.tune_rounded, size: 20),
                    title: Text(l10n.modelSheetTitle),
                    subtitle: Text(
                      caps.currentModelId ??
                          widget.connection.currentDefaults.modelId ??
                          'default',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      widget.connection.selectAgent(agent);
                      showModelEffortSheet(
                        context,
                        connection: widget.connection,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            l10n.instructionsAndOverridesSection.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Column(
              children: [
                ListTile(
                  key: const Key('openInstructionFiles'),
                  leading: const Icon(Icons.article_outlined),
                  title: Text(l10n.instructionFilesTitle),
                  subtitle: Text(agent.cwd),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AgentInstructionFilePage(
                        hostKey: _hostKey,
                        connection: widget.connection,
                        workspaceCwd: agent.cwd,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('openAgentInventory'),
                  leading: const Icon(Icons.hub_outlined),
                  title: Text(l10n.agentInventoryTitle),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AgentInventoryPage(
                        hostKey: _hostKey,
                        connection: widget.connection,
                        workspaceCwd: agent.cwd,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                if (agent.protocol != BackendProtocol.acp)
                  ListTile(
                    leading: const Icon(Icons.settings_remote_outlined),
                    title: Text(
                      localText(
                        context,
                        '模型渠道与远程环境',
                        'Model channels & remote environment',
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RemoteEnvironmentPage(
                          widget.connection,
                          LocalCatalog(widget.connection.secureCredentials),
                          initialCli:
                              agent.protocol == BackendProtocol.codexJsonl
                              ? 'codex'
                              : 'claude',
                        ),
                      ),
                    ),
                  ),
                if (!agent.configId.startsWith('session-') &&
                    !agent.configId.startsWith('agentlink-'))
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (HostedAcpRuntime.supports(agent))
                          SwitchListTile(
                            key: const Key('hostedAcpToggle'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.persistentSessionsTitle),
                            subtitle: Text(
                              localText(
                                context,
                                '自动部署托管组件。重连后补齐进度并继续实时显示。待审批最多保留 30 分钟，超时拒绝。仅影响未绑定的会话。',
                                'Deploy the runtime and catch up on live output after reconnecting. Pending approvals expire after 30 minutes. Applies to unbound chats.',
                              ),
                            ),
                            value: _persistentSessions != false,
                            onChanged: (v) => setState(
                              () => _persistentSessions = v ? null : false,
                            ),
                          ),
                        if (agent.protocol == BackendProtocol.codexJsonl)
                          SwitchListTile(
                            key: const Key('persistentSessionsToggle'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.persistentSessionsTitle),
                            subtitle: Text(l10n.persistentSessionsHint),
                            value: _persistentSessions == true,
                            onChanged: (value) =>
                                setState(() => _persistentSessions = value),
                          ),
                        if (agent.protocol == BackendProtocol.codexJsonl &&
                            _persistentSessions != true)
                          CheckboxListTile(
                            key: const Key('autoPersistentSessions'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.persistentAuto),
                            subtitle: Text(
                              localText(
                                context,
                                '没有运行中的服务时，尝试通过 Python 3 启动独立实例。新会话可降级为前台模式。',
                                'If none is running, try a dedicated server via Python 3. New chats may fall back to foreground mode.',
                              ),
                            ),
                            value: _persistentSessions == null,
                            onChanged: (value) => setState(() {
                              _persistentSessions = value == true
                                  ? null
                                  : false;
                            }),
                          ),
                        if (agent.protocol == BackendProtocol.codexJsonl &&
                            _persistentSessions == true)
                          CheckboxListTile(
                            key: const Key('dedicatedCodex'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              localText(
                                context,
                                '使用独立 Codex 服务',
                                'Use a dedicated Codex server',
                              ),
                            ),
                            subtitle: Text(
                              localText(
                                context,
                                '未绑定的会话通过 Python 3 启动或复用独立主机进程。退出手机后进程仍常驻，不设置开机启动。',
                                'For unbound chats, use Python 3 to start or reuse a separate host process. It stays running after disconnect without starting at login.',
                              ),
                            ),
                            value: _dedicated,
                            onChanged: (v) =>
                                setState(() => _dedicated = v == true),
                          ),
                        if (agent.protocol == BackendProtocol.codexJsonl &&
                            _persistentSessions == true &&
                            !_dedicated)
                          OutlinedButton(
                            key: const Key('preparePersistentRuntime'),
                            onPressed: _preparingRuntime
                                ? null
                                : _prepareRuntime,
                            child: Text(l10n.persistentPrepare),
                          ),
                        TextField(
                          controller: _extraArgs,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: l10n.extraCliArgsLabel,
                            hintText: '--sandbox workspace-write',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _envVars,
                          minLines: 2,
                          maxLines: 4,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: l10n.envVarsLabel,
                            hintText: 'OPENAI_BASE_URL=https://...',
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                          onPressed: _saveOverrides,
                          child: Text(l10n.saveAction),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
