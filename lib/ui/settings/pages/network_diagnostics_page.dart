import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_metadata.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../theme/app_theme.dart';
import '../settings_widgets.dart';

/// Generates a strictly sanitized diagnostic summary with zero credentials,
/// fingerprints, hostnames, usernames, or chat content.
String buildSanitizedDiagnostics({
  required ConnectionController connection,
  String? platformName,
}) {
  final os = platformName ?? Platform.operatingSystem;
  final latency = connection.latency;
  final protocols = connection.candidates
      .map((a) => a.protocol.wireName)
      .toSet()
      .toList()
    ..sort();
  return [
    'app=${AppMetadata.appName}',
    'version=${AppMetadata.fullVersion}',
    'platform=$os',
    'transport=ssh',
    'phase=${connection.phase}',
    'errorStage=${connection.errorStage ?? "none"}',
    'reusedPool=${latency?.reusedConnection ?? false}',
    'rttMs=${latency?.rttMs ?? "unknown"}',
    'discoveredProtocols=${protocols.isEmpty ? "none" : protocols.join(",")}',
  ].join('\n');
}

class NetworkDiagnosticsPage extends StatefulWidget {
  final ConnectionController connection;

  const NetworkDiagnosticsPage({super.key, required this.connection});

  @override
  State<NetworkDiagnosticsPage> createState() => _NetworkDiagnosticsPageState();
}

class _NetworkDiagnosticsPageState extends State<NetworkDiagnosticsPage> {
  bool _pinging = false;

  Future<void> _ping() async {
    setState(() => _pinging = true);
    try {
      await widget.connection.refreshLatency();
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  Future<void> _copyDiagnostics() async {
    final l10n = AppLocalizations.of(context);
    final summary = buildSanitizedDiagnostics(connection: widget.connection);
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.diagnosticsCopiedSnack)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final conn = widget.connection;
        final latency = conn.latency;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryDiagnostics)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                SettingsSectionGroup(
                  title: l10n.diagnosticsOverviewSection,
                  children: [
                    SettingsInfoRow(
                      icon: Icons.cable_rounded,
                      label: l10n.diagnosticsTransportLabel,
                      value: l10n.transportLabel,
                    ),
                    SettingsInfoRow(
                      icon: Icons.radio_button_checked_rounded,
                      label: l10n.diagnosticsPhaseLabel,
                      value: explainStage(l10n, conn.statusStage),
                    ),
                    SettingsInfoRow(
                      icon: Icons.bolt_rounded,
                      label: l10n.diagnosticsPoolingLabel,
                      value: latency?.reusedConnection == true
                          ? l10n.diagnosticsPoolingReused
                          : l10n.diagnosticsPoolingFresh,
                    ),
                    SettingsInfoRow(
                      icon: Icons.speed_rounded,
                      label: l10n.diagnosticsLatencyLabel,
                      value: latency != null
                          ? l10n.latencyMs(latency.rttMs)
                          : l10n.diagnosticsLatencyUnknown,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('diagnosticsPing'),
                        onPressed:
                            !conn.isSshVerified || _pinging ? null : _ping,
                        icon: _pinging
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.network_ping_rounded, size: 18),
                        label: Text(l10n.diagnosticsPingAction),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const Key('diagnosticsCopy'),
                        onPressed: _copyDiagnostics,
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(l10n.diagnosticsCopyAction),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    l10n.diagnosticsSanitizedNote,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                SettingsSectionGroup(
                  title: l10n.diagnosticsTailscaleTipsTitle,
                  children: [
                    _TipRow(text: l10n.diagnosticsTailscaleTip1),
                    _TipRow(text: l10n.diagnosticsTailscaleTip2),
                    _TipRow(text: l10n.diagnosticsTailscaleTip3),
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

class _TipRow extends StatelessWidget {
  final String text;
  const _TipRow({required this.text});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: const Icon(Icons.info_outline_rounded, size: 18),
      title: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.45),
      ),
    );
  }
}
