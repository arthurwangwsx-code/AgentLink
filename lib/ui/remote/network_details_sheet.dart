import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../state/connection_controller.dart';
import '../theme/app_theme.dart';

/// Quick network & SSH connection details sheet launched from the chat header
/// status/latency pill or host settings.
Future<void> showNetworkDetailsSheet(
  BuildContext context, {
  required ConnectionController connection,
  required VoidCallback onOpenAgents,
  required VoidCallback onOpenHostSetup,
}) {
  return adaptiveSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _NetworkDetailsSheet(
      connection: connection,
      onOpenAgents: onOpenAgents,
      onOpenHostSetup: onOpenHostSetup,
    ),
  );
}

class _NetworkDetailsSheet extends StatefulWidget {
  final ConnectionController connection;
  final VoidCallback onOpenAgents;
  final VoidCallback onOpenHostSetup;

  const _NetworkDetailsSheet({
    required this.connection,
    required this.onOpenAgents,
    required this.onOpenHostSetup,
  });

  @override
  State<_NetworkDetailsSheet> createState() => _NetworkDetailsSheetState();
}

class _NetworkDetailsSheetState extends State<_NetworkDetailsSheet> {
  bool _pinging = false;

  Future<void> _measurePing() async {
    setState(() => _pinging = true);
    try {
      await widget.connection.measureLatency();
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final conn = widget.connection;
        final host = conn.verifiedHost;
        final latency = conn.latency;
        final agent = conn.selectedAgent;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.network_check_rounded, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.networkDetailsTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      _MetricRow(
                        label: l10n.hostLabel,
                        value: host != null
                            ? '${host.displayLabel} (${host.user}@${host.host}:${host.port})'
                            : '-',
                      ),
                      _MetricRow(
                        label: l10n.authMethodLabel,
                        value: host == null
                            ? '-'
                            : (host.authMethod.wireName == 'private_key'
                                  ? l10n.authMethodPrivateKey
                                  : l10n.authMethodPassword),
                      ),
                      _MetricRow(
                        label: l10n.connectionStatusLabel,
                        value: conn.isAutoReconnecting
                            ? l10n.autoReconnectingBanner(
                                conn.hostDisplayLabel(conn.reconnectHostKey) ??
                                    l10n.hostLabel,
                                conn.reconnectAttempt.clamp(
                                  1,
                                  conn.reconnectMaxAttempts,
                                ),
                                conn.reconnectMaxAttempts,
                              )
                            : explainStage(l10n, conn.statusStage),
                      ),
                      if (conn.savedHosts.length > 1)
                        _MetricRow(
                          label: l10n.savedHostsSection,
                          value:
                              '${l10n.connectedHostsCount(conn.connectedHostCount)} / ${conn.savedHosts.length}',
                        ),
                      _MetricRow(
                        label: l10n.latencyLabel,
                        value: latency != null
                            ? '${l10n.latencyMs(latency.rttMs)} · ${latency.reusedConnection ? l10n.pooledLabel : l10n.freshConnectionLabel}'
                            : '-',
                      ),
                      if (agent != null)
                        _MetricRow(
                          label: l10n.backendLabel,
                          value:
                              '${agent.title} (${protocolDisplayName(l10n, agent.protocol)})',
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: host == null || _pinging ? null : _measurePing,
                      icon: _pinging
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.speed_rounded, size: 18),
                      label: Text(l10n.measureLatencyAction),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onOpenAgents();
                      },
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: Text(l10n.settingsEntryAgentsBackends),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenHostSetup();
                },
                icon: const Icon(Icons.dns_outlined, size: 18),
                label: Text(l10n.settingsEntryHostConnection),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MetricRow extends StatelessWidget {
  final String label;
  final String value;

  const _MetricRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
