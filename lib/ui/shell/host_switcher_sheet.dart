import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../domain/host_profile.dart';
import '../../l10n/app_localizations.dart';
import '../../state/connection_controller.dart';

/// Quick multi-host switcher modal launched from the drawer footer.
Future<void> showHostSwitcherSheet(
  BuildContext context, {
  required ConnectionController connection,
  required ValueChanged<HostProfile> onOpenHostConfig,
  required VoidCallback onAddNewHost,
}) {
  return adaptiveSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _HostSwitcherSheet(
      connection: connection,
      onOpenHostConfig: onOpenHostConfig,
      onAddNewHost: onAddNewHost,
    ),
  );
}

class _HostSwitcherSheet extends StatelessWidget {
  final ConnectionController connection;
  final ValueChanged<HostProfile> onOpenHostConfig;
  final VoidCallback onAddNewHost;

  const _HostSwitcherSheet({
    required this.connection,
    required this.onOpenHostConfig,
    required this.onAddNewHost,
  });

  Future<void> _renameHost(BuildContext context, HostProfile host) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: host.displayLabel);
    final label = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.renameHostAction),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: host.host),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: Text(l10n.confirmAction),
          ),
        ],
      ),
    );
    controller.dispose();
    if (label != null) {
      await connection.renameHostLabel(host, label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: connection,
      builder: (context, _) {
        final hosts = connection.savedHosts.values.toList();
        final activeKey = connection.verifiedHost?.hostKey;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.switchHostTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onAddNewHost();
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.addHostAction),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (hosts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    l10n.noSavedHostsYet,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: hosts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final host = hosts[index];
                      final isActive = host.hostKey == activeKey;
                      final linkState = connection.hostLinkState(host.hostKey);
                      final hostLatency = connection.latencyForHost(
                        host.hostKey,
                      );
                      final hasCreds = connection.hasAnyCredentialFor(
                        host.hostKey,
                      );
                      final statusColor = switch (linkState) {
                        HostLinkState.connected => const Color(0xFF4ADE80),
                        HostLinkState.connecting ||
                        HostLinkState.reconnecting => Colors.amber.shade600,
                        HostLinkState.error => colors.error,
                        HostLinkState.offline => colors.outline,
                      };
                      final statusTag = switch (linkState) {
                        HostLinkState.connected =>
                          hostLatency != null
                              ? '${l10n.hostStatusOnline} · ${l10n.latencyMs(hostLatency.rttMs)}'
                              : l10n.hostStatusOnline,
                        HostLinkState.connecting ||
                        HostLinkState.reconnecting =>
                          l10n.hostStatusReconnecting,
                        HostLinkState.error => l10n.hostStatusError,
                        HostLinkState.offline => l10n.hostStatusOffline,
                      };
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: isActive
                                ? colors.primary.withValues(alpha: 0.5)
                                : colors.outlineVariant.withValues(alpha: 0.4),
                          ),
                        ),
                        tileColor: isActive
                            ? colors.primaryContainer.withValues(alpha: 0.3)
                            : colors.surfaceContainerLow,
                        leading: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Icon(
                              isActive
                                  ? Icons.check_circle_rounded
                                  : Icons.dns_outlined,
                              color: isActive
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 8.5,
                                height: 8.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: statusColor,
                                  border: Border.all(
                                    color: colors.surface,
                                    width: 1.3,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        title: Text(
                          host.displayLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${host.user}@${host.host}:${host.port} · $statusTag',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: l10n.renameHostAction,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () => _renameHost(context, host),
                        ),
                        onTap: () async {
                          Navigator.of(context).pop();
                          if (isActive) return;
                          if (linkState == HostLinkState.connected ||
                              hasCreds) {
                            await connection.switchHost(host);
                          } else {
                            onOpenHostConfig(host);
                          }
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
