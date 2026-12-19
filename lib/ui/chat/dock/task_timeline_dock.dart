import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

enum TaskStepStatus { pending, inProgress, done, blocked }

class TaskStepItem {
  final String title;
  final TaskStepStatus status;

  const TaskStepItem({required this.title, required this.status});
}

/// Extracts Markdown task checklist items (`- [ ]`, `- [x]`, `- [~]`, `- [!]`)
/// from an assistant plan/reply so the persistent Task Dock can track progress
/// automatically across all Agent backends.
List<TaskStepItem> extractTaskStepsFromMarkdown(String markdown) {
  if (markdown.isEmpty) return const [];
  final regex = RegExp(r'^\s*[-*]\s+\[([ xX~!/-])\]\s+(.+)$', multiLine: true);
  final out = <TaskStepItem>[];
  for (final match in regex.allMatches(markdown)) {
    final mark = match.group(1) ?? ' ';
    final title = (match.group(2) ?? '').trim();
    if (title.isEmpty) continue;
    final status = switch (mark) {
      'x' || 'X' => TaskStepStatus.done,
      '~' || '/' => TaskStepStatus.inProgress,
      '!' => TaskStepStatus.blocked,
      _ => TaskStepStatus.pending,
    };
    out.add(TaskStepItem(title: title, status: status));
  }
  return out;
}

/// Compact floating task-progress pill rendered above the chat composer when
/// an active multi-step plan/checklist is detected.
class TaskTimelineBar extends StatelessWidget {
  final List<TaskStepItem> steps;
  final VoidCallback onTap;

  const TaskTimelineBar({
    super.key,
    required this.steps,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final doneCount = steps.where((s) => s.status == TaskStepStatus.done).length;
    final progress = doneCount / steps.length;
    final active = steps.firstWhere(
      (s) => s.status == TaskStepStatus.inProgress,
      orElse: () => steps.firstWhere(
        (s) => s.status == TaskStepStatus.pending,
        orElse: () => steps.last,
      ),
    );
    final finished = doneCount == steps.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: const Key('taskTimelineBar'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: finished
                      ? Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: Colors.green.shade600,
                        )
                      : CircularProgressIndicator(
                          value: progress.clamp(0.05, 1.0),
                          strokeWidth: 2.5,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    active.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$doneCount/${steps.length}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.expand_less_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showTaskTimelineSheet(
  BuildContext context, {
  required List<TaskStepItem> steps,
}) {
  return adaptiveSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final l10n = AppLocalizations.of(ctx);
      final colors = Theme.of(ctx).colorScheme;
      final done = steps.where((s) => s.status == TaskStepStatus.done).length;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.checklist_rounded, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${l10n.taskTimelineTitle} ($done/${steps.length})',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: steps.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final step = steps[index];
                  final (icon, color) = switch (step.status) {
                    TaskStepStatus.done => (
                      Icons.check_circle_rounded,
                      Colors.green.shade600,
                    ),
                    TaskStepStatus.inProgress => (
                      Icons.timelapse_rounded,
                      colors.primary,
                    ),
                    TaskStepStatus.blocked => (
                      Icons.error_outline_rounded,
                      colors.error,
                    ),
                    TaskStepStatus.pending => (
                      Icons.radio_button_unchecked_rounded,
                      colors.onSurfaceVariant,
                    ),
                  };
                  return ListTile(
                    dense: true,
                    leading: Icon(icon, size: 18, color: color),
                    title: Text(
                      step.title,
                      style: TextStyle(
                        decoration: step.status == TaskStepStatus.done
                            ? TextDecoration.lineThrough
                            : null,
                        color: step.status == TaskStepStatus.done
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                    ),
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
