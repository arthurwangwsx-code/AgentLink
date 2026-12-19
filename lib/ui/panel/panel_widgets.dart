import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';

import '../../domain/stream_events.dart';
import '../../l10n/app_localizations.dart';
import '../../state/interface_prefs_controller.dart';
import '../chat/widgets/context_ring.dart';
import '../settings/pages/interface_settings_page.dart';

/// Shared frosted/elevated card container for every pane & overview section.
class PanelCard extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final VoidCallback? onMore;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  const PanelCard({
    super.key,
    this.title,
    this.trailing,
    this.onMore,
    required this.children,
    this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 14),
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            InkWell(
              onTap: onMore,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 4, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                      ),
                    ),
                    ?trailing,
                    if (onMore != null)
                      PlatformIcon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ],
          Container(
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.05)
                  : colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colors.outlineVariant.withValues(
                  alpha: dark ? 0.22 : 0.45,
                ),
                width: 0.8,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class PanelStatItem {
  final Key? key;
  final String value;
  final String label;
  final VoidCallback? onTap;

  const PanelStatItem({
    this.key,
    required this.value,
    required this.label,
    this.onTap,
  });
}

/// Responsive 4-metric (or 2x2 on narrow panels) statistics bar.
class PanelStatGrid extends StatelessWidget {
  final List<PanelStatItem> items;

  const PanelStatGrid({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 270 && items.length == 4;
        if (!compact) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Row(
              children: [
                for (final item in items)
                  Expanded(child: _PanelStatCell(item: item)),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _PanelStatCell(item: items[0])),
                  Expanded(child: _PanelStatCell(item: items[1])),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _PanelStatCell(item: items[2])),
                  Expanded(child: _PanelStatCell(item: items[3])),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PanelStatCell extends StatelessWidget {
  final PanelStatItem item;

  const _PanelStatCell({required this.item});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      key: item.key,
      onTap: item.onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          children: [
            Text(
              item.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// DSH-Go-inspired context utilization row with bar, percentage, token counts,
/// and local estimation fallback when backend usage is unavailable.
class PanelContextMeter extends StatelessWidget {
  final TokenUsageSnapshot? usage;
  final int estimatedTokens;
  final VoidCallback? onTap;

  const PanelContextMeter({
    super.key,
    required this.usage,
    required this.estimatedTokens,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final snap = usage;
    final fraction = snap?.contextFraction;
    final tone = fraction == null
        ? colors.primary
        : contextUsageTone(colors, fraction);
    final usedCount = snap?.contextUsed;
    final windowCount = snap?.contextWindow;

    final facts = <String>[];
    if (snap != null && snap.totalTokens > 0) {
      facts.add(
        '${l10n.inputTokensLabel} ${TokenUsageSnapshot.formatCount(snap.inputTokens)} · '
        '${l10n.outputTokensLabel} ${TokenUsageSnapshot.formatCount(snap.outputTokens)}',
      );
      if (snap.cachedTokens > 0 && snap.inputTokens > 0) {
        final pct = ((snap.cachedTokens / snap.inputTokens) * 100)
            .clamp(0, 100)
            .round();
        facts.add(l10n.sidePanelCacheHitLabel(pct));
      }
    }

    final footerLine = fraction == null
        ? (estimatedTokens > 0
              ? l10n.sidePanelContextEstimateHint(
                  TokenUsageSnapshot.formatCount(estimatedTokens),
                )
              : l10n.usageUnavailableHint)
        : fraction >= 0.85
        ? l10n.sidePanelContextHighWarning
        : facts.join(' · ');

    return InkWell(
      key: const Key('sidePanelContextMeter'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    l10n.contextWindowLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                if (fraction != null && windowCount != null)
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${(fraction * 100).round()}%',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: fraction >= 0.65 ? tone : colors.onSurface,
                            ),
                          ),
                          TextSpan(
                            text:
                                '  ${TokenUsageSnapshot.formatCount(usedCount ?? 0)} / '
                                '${TokenUsageSnapshot.formatCount(windowCount)}',
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  )
                else if (snap != null && snap.totalTokens > 0)
                  Flexible(
                    child: Text(
                      '${TokenUsageSnapshot.formatCount(snap.totalTokens)} tokens',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: fraction ?? 0.0,
                minHeight: 6,
                color: tone,
                backgroundColor: colors.surfaceContainerHighest.withValues(
                  alpha: 0.7,
                ),
              ),
            ),
            if (footerLine.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                footerLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fraction != null && fraction >= 0.85
                      ? tone
                      : colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Interactive metadata/setting row inside a [PanelCard].
class PanelKeyValueRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final String? value;
  final String? subtitle;
  final bool monospaceValue;
  final Widget? trailing;
  final VoidCallback? onTap;

  const PanelKeyValueRow({
    super.key,
    required this.icon,
    this.iconColor,
    required this.label,
    this.value,
    this.subtitle,
    this.monospaceValue = false,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            PlatformIcon(
              icon,
              size: UiMetrics.row,
              color: iconColor ?? colors.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w500),
                  ),
                  if (hasSubtitle) ...[
                    const SizedBox(height: 1),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFamily: monospaceValue ? 'monospace' : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null && value!.isNotEmpty) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 136),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFamily: monospaceValue ? 'monospace' : null,
                  ),
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: 6),
              trailing!,
            ] else if (onTap != null) ...[
              const SizedBox(width: 4),
              PlatformIcon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Capsule selector chip for switching between registered side-panel panes.
class PanelChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;

  const PanelChip({
    super.key,
    required this.icon,
    required this.label,
    this.badge,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = selected ? colors.onPrimaryContainer : colors.onSurfaceVariant;
    final bg = selected
        ? colors.primaryContainer.withValues(alpha: dark ? 0.55 : 0.85)
        : colors.onSurface.withValues(alpha: dark ? 0.06 : 0.05);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlatformIcon(icon, size: 17, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (badge != null && badge!.isNotEmpty) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Footer icon bar displaying the user's configured [QuickPanelItem] shortcuts
/// while preserving `Key('quickPanelItem_${item.name}')`.
class PanelShortcutBar extends StatelessWidget {
  final List<QuickPanelItem> items;
  final ValueChanged<QuickPanelItem> onSelect;

  const PanelShortcutBar({
    super.key,
    required this.items,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(
          height: 1,
          color: colors.outlineVariant.withValues(alpha: 0.35),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final item in items)
                Tooltip(
                  message: quickPanelItemLabel(l10n, item),
                  child: IconButton(
                    key: Key('quickPanelItem_${item.name}'),
                    icon: PlatformIcon(
                      quickPanelItemIcon(item),
                      size: UiMetrics.action,
                      color: colors.onSurfaceVariant,
                    ),
                    onPressed: () => onSelect(item),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
