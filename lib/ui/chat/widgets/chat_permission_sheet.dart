import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/interface_prefs_controller.dart';

String chatPermissionLabel(AppLocalizations l10n, ChatPermissionPreset preset) =>
    switch (preset) {
      ChatPermissionPreset.readOnly => l10n.permReadOnlyTitle,
      ChatPermissionPreset.workspaceEdit => l10n.permWorkspaceTitle,
      ChatPermissionPreset.fullAccess => l10n.permFullAccessTitle,
    };

String chatCollabModeLabel(AppLocalizations l10n, ChatCollabMode mode) =>
    switch (mode) {
      ChatCollabMode.standard => l10n.chatModeStandard,
      ChatCollabMode.plan => l10n.chatModePlan,
      ChatCollabMode.ask => l10n.chatModeAsk,
    };

/// Bottom sheet matching the `这次对话的权限` card (Read-only / Workspace Edit /
/// Full Access) with default indicator and explicit confirmation before
/// activating full access.
Future<ChatPermissionPreset?> showChatPermissionSheet(
  BuildContext context, {
  required ChatPermissionPreset current,
  required ChatPermissionPreset defaultPreset,
}) async {
  final chosen = await showModalBottomSheet<ChatPermissionPreset>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) {
      final l10n = AppLocalizations.of(ctx);
      final colors = Theme.of(ctx).colorScheme;
      final dark = Theme.of(ctx).brightness == Brightness.dark;
      final items = [
        (
          ChatPermissionPreset.readOnly,
          Icons.shield_outlined,
          l10n.permReadOnlyTitle,
          l10n.permReadOnlyDesc,
        ),
        (
          ChatPermissionPreset.workspaceEdit,
          Icons.verified_user_outlined,
          l10n.permWorkspaceTitle,
          l10n.permWorkspaceDesc,
        ),
        (
          ChatPermissionPreset.fullAccess,
          Icons.gpp_maybe_outlined,
          l10n.permFullAccessTitle,
          l10n.permFullAccessDesc,
        ),
      ];

      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.chatPermissionSheetTitle,
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            Material(
              color: dark
                  ? Colors.white.withValues(alpha: 0.05)
                  : colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(
                    alpha: dark ? 0.24 : 0.45,
                  ),
                  width: 0.7,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    _PermissionOptionTile(
                      key: Key('chatPerm_${items[i].$1.name}'),
                      icon: items[i].$2,
                      title: items[i].$3,
                      subtitle: items[i].$4,
                      selected: items[i].$1 == current,
                      isDefault: items[i].$1 == defaultPreset,
                      onTap: () => Navigator.pop(ctx, items[i].$1),
                    ),
                    if (i < items.length - 1)
                      Divider(
                        height: 1,
                        indent: 52,
                        endIndent: 16,
                        color: colors.outlineVariant.withValues(alpha: 0.2),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  if (chosen == null || !context.mounted) return null;
  if (chosen == ChatPermissionPreset.fullAccess &&
      current != ChatPermissionPreset.fullAccess) {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.fullAccessConfirmTitle),
        content: Text(l10n.fullAccessConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.confirmAction),
          ),
        ],
      ),
    );
    if (ok != true) return null;
  }
  return chosen;
}

class _PermissionOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool isDefault;
  final VoidCallback onTap;

  const _PermissionOptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.isDefault,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 22, color: colors.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (isDefault) ...[
              Text(
                l10n.defaultBadgeLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: colors.primary)
            else
              const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }
}
