import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';
import 'context_ring.dart';

Future<void> showUsageSheet(
  BuildContext context, {
  required TokenUsageSnapshot? usage,
  required String? modelId,
  VoidCallback? onCompact,
}) {
  return adaptiveSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final l10n = AppLocalizations.of(ctx);
      final colors = Theme.of(ctx).colorScheme;
      final snap = usage;
      final fraction = snap?.contextFraction;
      final tone = fraction == null
          ? colors.primary
          : contextUsageTone(colors, fraction);

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.data_usage_rounded, color: tone),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.usageSheetTitle,
                    style: Theme.of(ctx).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (modelId != null && modelId.isNotEmpty)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      modelId,
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (snap == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  l10n.usageUnavailableHint,
                  style: Theme.of(ctx).textTheme.bodyMedium
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              )
            else ...[
              if (fraction != null) ...[
                Row(
                  children: [
                    Text(
                      l10n.contextWindowLabel,
                      style: Theme.of(ctx).textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    const Spacer(),
                    Text(
                      '${(fraction * 100).round()}% · '
                      '${TokenUsageSnapshot.formatCount(snap.contextUsed!)}'
                      ' / ${TokenUsageSnapshot.formatCount(snap.contextWindow!)}',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tone,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 8,
                    color: tone,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    child: _UsageTile(
                      label: l10n.inputTokensLabel,
                      value: snap.totalTokens == 0
                          ? "—"
                          : TokenUsageSnapshot.formatCount(snap.inputTokens),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _UsageTile(
                      label: l10n.outputTokensLabel,
                      value: snap.totalTokens == 0
                          ? "—"
                          : TokenUsageSnapshot.formatCount(snap.outputTokens),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _UsageTile(
                      label: l10n.cachedTokensLabel,
                      value: snap.hasCache
                          ? TokenUsageSnapshot.formatCount(snap.cachedTokens)
                          : '—',
                    ),
                  ),
                ],
              ),
            ],
            if (onCompact != null) ...[
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onCompact();
                },
                icon: const Icon(Icons.compress_rounded, size: 18),
                label: Text(l10n.compactContextAction),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _UsageTile extends StatelessWidget {
  final String label;
  final String value;

  const _UsageTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
