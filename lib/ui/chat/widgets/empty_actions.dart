import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

/// Context-aware empty-chat starter panel showing active host/workspace/agent
/// chips and one-tap starter prompts.
class EmptyChatActions extends StatelessWidget {
  final String title;
  final String subtitle;
  final String actionLabel;
  final bool showConnectAction;
  final VoidCallback onConnectAction;
  final String? hostLabel;
  final String? workspacePath;
  final String? agentLabel;
  final ValueChanged<String>? onPickStarterPrompt;

  const EmptyChatActions({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.showConnectAction,
    required this.onConnectAction,
    this.hostLabel,
    this.workspacePath,
    this.agentLabel,
    this.onPickStarterPrompt,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final starters = [
      (Icons.account_tree_outlined, l10n.starterRepoOverview),
      (Icons.history_rounded, l10n.starterGitChanges),
      (Icons.bug_report_outlined, l10n.starterRunTests),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 28,
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              if (hostLabel != null || workspacePath != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    if (hostLabel != null)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.dns_outlined, size: 15),
                        label: Text(hostLabel!),
                      ),
                    if (agentLabel != null)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.smart_toy_outlined, size: 15),
                        label: Text(agentLabel!),
                      ),
                    if (workspacePath != null && workspacePath!.isNotEmpty)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.folder_outlined, size: 15),
                        label: Text(
                          workspacePath!,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ],
              if (showConnectAction) ...[
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: onConnectAction,
                  icon: const Icon(Icons.cable_rounded, size: 18),
                  label: Text(actionLabel),
                ),
              ] else if (onPickStarterPrompt != null) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (icon, prompt) in starters)
                      ActionChip(
                        avatar: Icon(icon, size: 16, color: colors.primary),
                        label: Text(prompt),
                        onPressed: () => onPickStarterPrompt!(prompt),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
