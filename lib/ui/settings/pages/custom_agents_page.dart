import 'package:flutter/material.dart';

import '../../../backends/remote_env_prefix.dart';
import '../../../domain/agent_profile.dart';
import '../../../domain/custom_agent_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../theme/app_theme.dart';
import '../settings_router.dart';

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
  }) async {
    final result = await showModalBottomSheet<CustomAgentConfig>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CustomAgentEditorSheet(
        hostKey: hostKey,
        existing: existing,
        defaultCwd: connection.verifiedHost?.defaultCwd ?? '',
      ),
    );
    if (result != null) {
      await connection.saveCustomAgent(result);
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
            : connection.customAgentsForHost(host.hostKey);

        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.customAgentsTitle),
            actions: [
              if (host != null)
                IconButton(
                  key: const Key('addCustomAgentButton'),
                  tooltip: l10n.addCustomAgentAction,
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () =>
                      _openEditor(context, hostKey: host.hostKey),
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
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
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
  final String defaultCwd;

  const _CustomAgentEditorSheet({
    required this.hostKey,
    this.existing,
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
    final e = widget.existing;
    _title = TextEditingController(text: e?.title ?? '');
    _command = TextEditingController(text: e?.commandLine ?? '');
    _cwd = TextEditingController(text: e?.cwd ?? widget.defaultCwd);
    _env = TextEditingController(
      text: formatEnvVarsBlock(e?.envVars ?? const {}),
    );
    _protocol = e?.protocol ?? BackendProtocol.acp;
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

  void _save() {
    final cmd = _command.text.trim();
    if (cmd.isEmpty) return;
    final parts = splitCommandLine(cmd);
    if (parts.isEmpty) return;
    final cfg = CustomAgentConfig(
      id:
          widget.existing?.id ??
          'ca_${DateTime.now().microsecondsSinceEpoch}',
      hostKey: widget.hostKey,
      title: _title.text.trim().isEmpty ? parts.first : _title.text.trim(),
      protocol: _protocol,
      commandLine: cmd,
      cwd: _cwd.text.trim(),
      envVars: parseEnvVarsBlock(_env.text),
    );
    Navigator.of(context).pop(cfg);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null
                  ? l10n.addCustomAgentAction
                  : l10n.editCustomAgentTitle,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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
              decoration: InputDecoration(labelText: l10n.agentDisplayNameLabel),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('customAgentCommand'),
              controller: _command,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.commandLineLabel,
                hintText: 'goose acp',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _cwd,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.workingDirLabel,
                hintText: '/Users/dev/project',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _env,
              minLines: 2,
              maxLines: 4,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.envVarsLabel,
                hintText: 'ANTHROPIC_BASE_URL=https://...',
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('saveCustomAgentButton'),
              onPressed: _save,
              child: Text(l10n.saveAction),
            ),
          ],
        ),
      ),
    );
  }
}
