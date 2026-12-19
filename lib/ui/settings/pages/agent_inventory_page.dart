import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/app_localizations.dart';
import '../../../remote/remote_agent_inventory_service.dart';
import '../../../state/connection_controller.dart';

/// Displays remote Agent inventory (MCP servers, skills, workflow slash
/// commands, and detected CLI versions) over the active SSH connection.
class AgentInventoryPage extends StatefulWidget {
  final ConnectionController connection;
  final String? hostKey;
  final String workspaceCwd;

  const AgentInventoryPage({
    super.key,
    required this.connection,
    this.hostKey,
    required this.workspaceCwd,
  });

  @override
  State<AgentInventoryPage> createState() => _AgentInventoryPageState();
}

class _AgentInventoryPageState extends State<AgentInventoryPage> {
  late final String _hostKey;
  final _service = const RemoteAgentInventoryService();
  AgentInventorySnapshot? _snap;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _hostKey =
        widget.hostKey ??
        widget.connection.verifiedHost?.hostKey ??
        '__unbound__';
    unawaited(_load());
  }

  Future<void> _load() async {
    final host = widget.connection.resolveHost(_hostKey);
    if (host == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final transport = widget.connection.transports.resolve(host.transport);
      final snap = await _service.probe(
        transport,
        host,
        await widget.connection.credentialForHost(host),
        widget.workspaceCwd,
      );
      if (!mounted) return;
      setState(() {
        _snap = snap;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final snap = _snap;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.agentInventoryTitle),
        actions: [
          IconButton(
            tooltip: l10n.refreshAction,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : snap == null
          ? Center(child: Text(l10n.settingsAgentsNeedHostHint))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _section(
                  context,
                  title: l10n.cliVersionsSection,
                  emptyLabel: l10n.noneDetectedLabel,
                  children: [
                    for (final entry in snap.cliVersions.entries)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.verified_outlined,
                          size: 18,
                          color: Colors.green.shade600,
                        ),
                        title: Text(entry.key),
                        subtitle: Text(
                          entry.value,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: l10n.copyCode,
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: '${entry.key} --version'),
                            );
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _section(
                  context,
                  title:
                      '${l10n.mcpServersSection} (${snap.mcpServers.length})',
                  emptyLabel: l10n.noneDetectedLabel,
                  children: [
                    for (final name in snap.mcpServers)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.hub_outlined,
                          size: 18,
                          color: colors.primary,
                        ),
                        title: Text(name),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _section(
                  context,
                  title:
                      '${l10n.skillsAndCommandsSection} (${snap.skills.length + snap.workflowCommands.length})',
                  emptyLabel: l10n.noneDetectedLabel,
                  children: [
                    for (final s in snap.skills)
                      ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.auto_awesome_outlined,
                          size: 18,
                        ),
                        title: Text(s),
                      ),
                    for (final c in snap.workflowCommands)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.terminal_rounded, size: 18),
                        title: Text('/$c'),
                      ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required String emptyLabel,
    required List<Widget> children,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            letterSpacing: 0.8,
            fontWeight: FontWeight.w700,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: colors.surfaceContainerLow,
          child: children.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    emptyLabel,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                )
              : Column(children: children),
        ),
      ],
    );
  }
}
