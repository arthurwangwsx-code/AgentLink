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

  String get _hostKey => widget.connection.verifiedHost?.hostKey ?? '';
  String get _backendId => ConnectionController.backendIdFor(widget.agent);

  @override
  void initState() {
    super.initState();
    final cfg = widget.connection.backendConfigFor(_hostKey, _backendId);
    _policy = cfg.defaultPolicy;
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
        extraArgs: _extraArgs.text.trim(),
        envVars: parseEnvVarsBlock(_envVars.text),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.savedNotice)));
  }

  @override
  Widget build(BuildContext context) {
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
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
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
                        connection: widget.connection,
                        workspaceCwd: agent.cwd,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
