import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';
import '../render/ansi_text.dart';
import 'diff_viewer_page.dart';

/// Full-screen inspector for a single tool call step (Layer 3 detail view):
/// formatted JSON arguments, ANSI-colored stdout/stderr (capped at 60K chars
/// for display while Copy always copies full raw text), and linked diffs.
class StepDetailPage extends StatelessWidget {
  static const int maxDisplayChars = 60000;

  final ToolCallState toolCall;
  final List<FileDiffSummary> relatedDiffs;

  const StepDetailPage({
    super.key,
    required this.toolCall,
    this.relatedDiffs = const [],
  });

  String? _prettyArgs(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final prettyArgs = _prettyArgs(toolCall.argsJson);
    final rawOutput = toolCall.output ?? '';
    final truncated = rawOutput.length > maxDisplayChars;
    final shownOutput = truncated
        ? rawOutput.substring(0, maxDisplayChars)
        : rawOutput;

    return Scaffold(
      appBar: AppBar(
        title: Text(toolCall.verb),
        actions: [
          if (rawOutput.isNotEmpty)
            IconButton(
              tooltip: l10n.copyFullOutputAction,
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: AnsiText.strip(rawOutput)),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(l10n.copied)));
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _statusChip(context, toolCall.status),
                      const SizedBox(width: 8),
                      if (toolCall.exitCode != null)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            'exit ${toolCall.exitCode}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(fontFamily: 'monospace'),
                          ),
                        ),
                      if (toolCall.durationMs != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          '${(toolCall.durationMs! / 1000).toStringAsFixed(2)}s',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                  if (toolCall.summary.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SelectableText(
                      toolCall.summary,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (prettyArgs != null) ...[
            const SizedBox(height: 16),
            Text(
              l10n.stepArgsHeader.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                prettyArgs,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                l10n.stepOutputHeader.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (truncated)
                Text(
                  l10n.outputTruncatedNotice,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: colors.tertiary),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: shownOutput.isEmpty
                ? Text(
                    l10n.stepNoOutput,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  )
                : SelectableText.rich(
                    AnsiText.parse(
                      shownOutput,
                      baseStyle: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.45,
                        color: colors.onSurface,
                      ),
                      brightness: brightness,
                    ),
                  ),
          ),
          if (relatedDiffs.isNotEmpty) ...[
            const SizedBox(height: 16),
            ChangeCard(diffs: relatedDiffs),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(BuildContext context, ToolCallStatus status) {
    final colors = Theme.of(context).colorScheme;
    final (label, color) = switch (status) {
      ToolCallStatus.completed => ('Completed', Colors.green.shade700),
      ToolCallStatus.running => ('Running', colors.primary),
      ToolCallStatus.failed => ('Failed', colors.error),
      ToolCallStatus.cancelled => ('Cancelled', colors.onSurfaceVariant),
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      side: BorderSide(color: color.withValues(alpha: 0.5)),
      label: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
