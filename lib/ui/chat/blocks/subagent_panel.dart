import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

enum SubagentStatus { running, completed, failed }

class SubagentNode {
  final String id;
  final String role;
  final String task;
  final SubagentStatus status;
  final int? elapsedMs;
  final String summary;

  const SubagentNode({
    required this.id,
    required this.role,
    required this.task,
    this.status = SubagentStatus.running,
    this.elapsedMs,
    this.summary = '',
  });
}

/// Compact header capsule showing live subagent count and activity dot.
class SubagentCapsule extends StatelessWidget {
  final List<SubagentNode> subagents;
  final VoidCallback onTap;

  const SubagentCapsule({
    super.key,
    required this.subagents,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (subagents.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final running = subagents.any((s) => s.status == SubagentStatus.running);
    return ActionChip(
      visualDensity: VisualDensity.compact,
      avatar: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: running ? Colors.green.shade500 : colors.outline,
        ),
      ),
      label: Text('${subagents.length}'),
      onPressed: onTap,
    );
  }
}

Future<void> showSubagentTreeSheet(
  BuildContext context, {
  required List<SubagentNode> subagents,
}) {
  return adaptiveSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final l10n = AppLocalizations.of(ctx);
      final colors = Theme.of(ctx).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.subagentsTitle,
              style: Theme.of(
                ctx,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (subagents.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  l10n.noSubagentsActive,
                  style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 380),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: subagents.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final node = subagents[index];
                    final color = switch (node.status) {
                      SubagentStatus.running => colors.primary,
                      SubagentStatus.completed => Colors.green.shade600,
                      SubagentStatus.failed => colors.error,
                    };
                    return ListTile(
                      dense: true,
                      leading: Icon(Icons.hub_outlined, size: 18, color: color),
                      title: Text(
                        node.role,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        node.summary.isNotEmpty ? node.summary : node.task,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: node.elapsedMs != null
                          ? Text(
                              '${(node.elapsedMs! / 1000).toStringAsFixed(1)}s',
                              style: Theme.of(ctx).textTheme.labelSmall,
                            )
                          : null,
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
