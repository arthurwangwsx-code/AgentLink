import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../../backends/remote_env_prefix.dart';
import '../../../domain/agent_profile.dart';
import '../../../domain/custom_agent_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../theme/app_theme.dart';
import '../settings_router.dart';

class CustomAgentEditorResult {
  final CustomAgentConfig config;
  final bool connectImmediately;

  const CustomAgentEditorResult({
    required this.config,
    required this.connectImmediately,
  });
}

/// Reusable modal sheet to create, edit, OR clone-and-create an Agent on
/// [hostKey], with both `Save` and `Save & connect` actions.
Future<CustomAgentEditorResult?> showCustomAgentEditorSheet(
  BuildContext context, {
  required String hostKey,
  CustomAgentConfig? existing,
  CustomAgentConfig? initialDraft,
  bool isCloning = false,
  String defaultCwd = '',
}) {
  return adaptiveSheet<CustomAgentEditorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _CustomAgentEditorSheet(
      hostKey: hostKey,
      existing: existing,
      initialDraft: initialDraft,
      isCloning: isCloning,
      defaultCwd: defaultCwd,
    ),
  );
}

/// Convenience helper: opens the editor pre-filled as a fresh clone of
/// [source] (discovered or custom Agent), saves it to [connection], and
/// optionally launches chat immediately when the user taps `Save & connect`.
Future<CustomAgentConfig?> cloneAndCreateAgentFromProfile(
  BuildContext context, {
  required ConnectionController connection,
  required AgentProfile source,
  required ValueChanged<AgentProfile> onOpenAgent,
}) async {
  final host = connection.verifiedHost;
  if (host == null) return null;
  final l10n = AppLocalizations.of(context);
  final draft = CustomAgentConfig.cloneFromAgent(
    hostKey: host.hostKey,
    source: source,
    suffix: l10n.copySuffixLabel,
  );
  final res = await showCustomAgentEditorSheet(
    context,
    hostKey: host.hostKey,
    initialDraft: draft,
    isCloning: true,
    defaultCwd: host.defaultCwd,
  );
  if (res == null) return null;
  await connection.saveCustomAgent(res.config);
  if (res.connectImmediately &&
      context.mounted &&
      connection.verifiedHost?.poolKey == host.poolKey) {
    final profile = res.config.toAgentProfile(
      fallbackCwd: host.defaultCwd.isNotEmpty ? host.defaultCwd : source.cwd,
    );
    onOpenAgent(profile);
    SettingsRouter.returnToChat(context);
  }
  return res.config;
}

/// Manage user-defined ACP / Codex / Claude Agent CLIs per SSH host.
class CustomAgentsPage extends StatelessWidget {
  final ConnectionController connection;
  final ValueChanged<AgentProfile> onOpenAgent;

  const CustomAgentsPage({
    super.key,
    required this.connection,
    required this.onOpenAgent,
  });

  Future<void> _openEditor(
    BuildContext context, {
    required String hostKey,
    CustomAgentConfig? existing,
    CustomAgentConfig? initialDraft,
    bool isCloning = false,
  }) async {
    final originalHost = connection.verifiedHost;
    final res = await showCustomAgentEditorSheet(
      context,
      hostKey: hostKey,
      existing: existing,
      initialDraft: initialDraft,
      isCloning: isCloning,
      defaultCwd: connection.verifiedHost?.defaultCwd ?? '',
    );
    if (res == null) return;
    await connection.saveCustomAgent(res.config);
    if (res.connectImmediately &&
        context.mounted &&
        originalHost?.hostKey == hostKey &&
        connection.verifiedHost?.poolKey == originalHost?.poolKey) {
      final host = connection.verifiedHost;
      final profile = res.config.toAgentProfile(
        fallbackCwd: (host != null && host.defaultCwd.isNotEmpty)
            ? host.defaultCwd
            : '/',
      );
      onOpenAgent(profile);
      SettingsRouter.returnToChat(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: connection,
      builder: (context, _) {
        final host = connection.verifiedHost;
        final items = host == null
            ? const <CustomAgentConfig>[]
            : connection
                  .customAgentsForHost(host.hostKey)
                  .where(
                    (a) =>
                        !a.id.startsWith('session-') &&
                        !a.id.startsWith('agentlink-'),
                  )
                  .toList();

        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.customAgentsTitle),
            actions: [
              if (host != null)
                IconButton(
                  key: const Key('addCustomAgentButton'),
                  tooltip: l10n.addCustomAgentAction,
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _openEditor(context, hostKey: host.hostKey),
                ),
            ],
          ),
          body: host == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.settingsAgentsNeedHostHint,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                )
              : items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.extension_outlined,
                          size: 48,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.noCustomAgentsYet,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () =>
                              _openEditor(context, hostKey: host.hostKey),
                          icon: const Icon(Icons.add_rounded),
                          label: Text(l10n.addCustomAgentAction),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: colors.surfaceContainerLow,
                      child: ListTile(
                        title: Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${protocolDisplayName(l10n, item.protocol)} · ${item.commandLine}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: Key('cloneCustomAgent_${item.id}'),
                              tooltip: l10n.cloneAndCreateAgentTooltip,
                              icon: const Icon(
                                Icons.content_copy_rounded,
                                size: 19,
                              ),
                              onPressed: () => _openEditor(
                                context,
                                hostKey: host.hostKey,
                                initialDraft: item.cloneAsNew(
                                  suffix: l10n.copySuffixLabel,
                                ),
                                isCloning: true,
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.openChatAction,
                              icon: Icon(
                                Icons.chat_bubble_outline_rounded,
                                color: colors.primary,
                                size: 20,
                              ),
                              onPressed: () {
                                final profile = item.toAgentProfile(
                                  fallbackCwd: host.defaultCwd.isNotEmpty
                                      ? host.defaultCwd
                                      : '/',
                                );
                                onOpenAgent(profile);
                                SettingsRouter.returnToChat(context);
                              },
                            ),
                            IconButton(
                              tooltip: l10n.deleteAction,
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                color: colors.error,
                                size: 20,
                              ),
                              onPressed: () =>
                                  connection.deleteCustomAgent(item.id),
                            ),
                          ],
                        ),
                        onTap: () => _openEditor(
                          context,
                          hostKey: host.hostKey,
                          existing: item,
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _CustomAgentEditorSheet extends StatefulWidget {
  final String hostKey;
  final CustomAgentConfig? existing;
  final CustomAgentConfig? initialDraft;
  final bool isCloning;
  final String defaultCwd;

  const _CustomAgentEditorSheet({
    required this.hostKey,
    this.existing,
    this.initialDraft,
    this.isCloning = false,
    required this.defaultCwd,
  });

  @override
  State<_CustomAgentEditorSheet> createState() =>
      _CustomAgentEditorSheetState();
}

class _CustomAgentEditorSheetState extends State<_CustomAgentEditorSheet> {
  late final TextEditingController _title;
  late final TextEditingController _command;
  late final TextEditingController _cwd;
  late final TextEditingController _env;
  late BackendProtocol _protocol;

  @override
  void initState() {
    super.initState();
    final seed = widget.existing ?? widget.initialDraft;
    _title = TextEditingController(text: seed?.title ?? '');
    _command = TextEditingController(text: seed?.commandLine ?? '');
    _cwd = TextEditingController(text: seed?.cwd ?? widget.defaultCwd);
    _env = TextEditingController(
      text: formatEnvVarsBlock(seed?.envVars ?? const {}),
    );
    _protocol = seed?.protocol ?? BackendProtocol.acp;
  }

  @override
  void dispose() {
    _title.dispose();
    _command.dispose();
    _cwd.dispose();
    _env.dispose();
    super.dispose();
  }

  void _applyPreset(CustomAgentPreset preset) {
    setState(() {
      _title.text = preset.title;
      _command.text = preset.commandLine;
      _protocol = preset.protocol;
    });
  }

  void _submit({required bool connectImmediately}) {
    final cmd = _command.text.trim();
    if (cmd.isEmpty) return;
    final parts = splitCommandLine(cmd);
    if (parts.isEmpty) return;
    final cfg = CustomAgentConfig(
      id: widget.existing?.id ?? 'ca_${DateTime.now().microsecondsSinceEpoch}',
      hostKey: widget.hostKey,
      title: _title.text.trim().isEmpty ? parts.first : _title.text.trim(),
      protocol: _protocol,
      commandLine: cmd,
      cwd: _cwd.text.trim(),
      envVars: parseEnvVarsBlock(_env.text),
    );
    Navigator.of(context).pop(
      CustomAgentEditorResult(
        config: cfg,
        connectImmediately: connectImmediately,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final headerTitle = widget.isCloning
        ? l10n.cloneAndCreateAgentTitle
        : (widget.existing == null
              ? l10n.addCustomAgentAction
              : l10n.editCustomAgentTitle);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              headerTitle,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in builtInCustomAgentPresets)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(preset.title),
                    onPressed: () => _applyPreset(preset),
                  ),
              ],
            ),
            const SizedBox(height: 12),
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
              selected: {_protocol},
              onSelectionChanged: (set) =>
                  setState(() => _protocol = set.first),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('customAgentTitle'),
              controller: _title,
              decoration: InputDecoration(
                labelText: l10n.agentDisplayNameLabel,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('customAgentCommand'),
              controller: _command,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.commandLineLabel,
                hintText: switch (_protocol) {
                  BackendProtocol.codexJsonl =>
                    'codex2  /  /Users/me/.local/bin/codex2',
                  BackendProtocol.claudeStreamJson =>
                    'claude2  /  /usr/local/bin/claude',
                  BackendProtocol.acp => 'agy acp',
                },
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('customAgentCwd'),
              controller: _cwd,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.workingDirLabel,
                hintText: '/Users/dev/project',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('customAgentEnv'),
              controller: _env,
              minLines: 2,
              maxLines: 4,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.envVarsLabel,
                hintText: switch (_protocol) {
                  BackendProtocol.codexJsonl =>
                    'CODEX_HOME=/Users/me/.codex-account2',
                  BackendProtocol.claudeStreamJson =>
                    'CLAUDE_CONFIG_DIR=/Users/me/.claude-account2',
                  BackendProtocol.acp => 'OPENAI_BASE_URL=https://...',
                },
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('saveCustomAgentButton'),
                    onPressed: () => _submit(connectImmediately: false),
                    child: Text(l10n.saveAction),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    key: const Key('saveAndConnectAgentButton'),
                    onPressed: () => _submit(connectImmediately: true),
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: Text(l10n.saveAndConnectAction),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
