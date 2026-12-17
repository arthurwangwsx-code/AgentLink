import 'package:flutter/material.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';

class ApprovalCard extends StatelessWidget {
  final PendingPermission request;
  final ValueChanged<PermissionDecision> onDecision;

  const ApprovalCard({
    super.key,
    required this.request,
    required this.onDecision,
  });

  Future<void> _confirmAllowForChat(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.permissionAllowForChatConfirmTitle),
        content: Text(l10n.permissionAllowForChatConfirmBody),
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
    if (yes == true) {
      onDecision(PermissionDecision.allowForChat);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Card(
      key: const Key('approvalCard'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.amber.shade700, width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.shield_outlined,
                  color: Colors.amber.shade800,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    request.title.isEmpty
                        ? l10n.permissionCardTitle
                        : request.title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (request.commandOrPath.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  request.commandOrPath,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ],
            if (request.reason != null && request.reason!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                request.reason!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton(
                  key: const Key('permDeny'),
                  onPressed: () => onDecision(PermissionDecision.deny),
                  child: Text(l10n.permissionDeny),
                ),
                TextButton(
                  key: const Key('permAllowForChat'),
                  onPressed: () => _confirmAllowForChat(context),
                  child: Text(l10n.permissionAllowForChat),
                ),
                FilledButton(
                  key: const Key('permAllowOnce'),
                  onPressed: () => onDecision(PermissionDecision.allowOnce),
                  child: Text(l10n.permissionAllowOnce),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AutoApproveBanner extends StatelessWidget {
  final VoidCallback onDisable;

  const AutoApproveBanner({super.key, required this.onDisable});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      key: const Key('autoApproveBanner'),
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.bolt_rounded, size: 16, color: Colors.amber.shade800),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.permissionAutoBanner,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            key: const Key('disableAutoApprove'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 26),
            ),
            onPressed: onDisable,
            child: Text(l10n.permissionAutoDisable),
          ),
        ],
      ),
    );
  }
}

class PlanReviewCard extends StatelessWidget {
  final PendingPlanReview plan;
  final VoidCallback onApprove;
  final VoidCallback onDismiss;

  const PlanReviewCard({
    super.key,
    required this.plan,
    required this.onApprove,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      key: const Key('planReviewCard'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              plan.title.isEmpty ? l10n.planReviewTitle : plan.title,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(
                child: SelectableText(plan.planMarkdown),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onDismiss,
                  child: Text(l10n.planDismissAction),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: onApprove,
                  child: Text(l10n.planApproveAction),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
