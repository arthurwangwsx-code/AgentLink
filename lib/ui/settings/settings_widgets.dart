import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

export 'package:adaptive_ui/settings.dart';

/// Apple HIG semantic icon tints for iOS-style rounded-square Settings badges.
abstract final class IosSettingsColors {
  static const Color blue = Color(0xFF007AFF);
  static const Color indigo = Color(0xFF5856D6);
  static const Color purple = Color(0xFFAF52DE);
  static const Color green = Color(0xFF34C759);
  static const Color red = Color(0xFFFF3B30);
  static const Color orange = Color(0xFFFF9500);
  static const Color teal = Color(0xFF30B0C7);
  static const Color gray = Color(0xFF8E8E93);
  static const Color pink = Color(0xFFFF2D55);
}

/// Returns the Apple-style inset-grouped canvas and card theme on iOS while
/// keeping Material surfaces clean on non-iOS platforms.
class SettingsPageScaffold extends StatelessWidget {
  final String title;
  final List<Widget>? actions;
  final Widget body;
  final Widget? floatingActionButton;

  const SettingsPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.floatingActionButton,
  });

  static Color canvasColor(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.platform != TargetPlatform.iOS) {
      return theme.scaffoldBackgroundColor;
    }
    return theme.brightness == Brightness.dark
        ? const Color(0xFF000000)
        : const Color(0xFFF2F2F7);
  }

  static Color cardColor(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.platform != TargetPlatform.iOS) {
      return theme.colorScheme.surfaceContainerLow;
    }
    return theme.brightness == Brightness.dark
        ? const Color(0xFF1C1C1E)
        : const Color(0xFFFFFFFF);
  }

  static ThemeData themed(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.platform != TargetPlatform.iOS) return theme;
    final card = cardColor(context);
    final dark = theme.brightness == Brightness.dark;
    return theme.copyWith(
      cardTheme: theme.cardTheme.copyWith(
        color: card,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      dividerColor: dark
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.black.withValues(alpha: 0.08),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = theme.platform == TargetPlatform.iOS;
    final bg = canvasColor(context);
    return Theme(
      data: themed(context),
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          centerTitle: ios ? true : null,
          title: Text(
            title,
            style: ios
                ? theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  )
                : null,
          ),
          actions: actions,
        ),
        body: SafeArea(child: body),
        floatingActionButton: floatingActionButton,
      ),
    );
  }
}

/// Subtle iOS inset-grouped footer note displayed underneath a section card.
class IosSettingsFooter extends StatelessWidget {
  final String text;

  const IosSettingsFooter(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.35,
        ),
      ),
    );
  }
}

/// Native Cupertino sliding segmented control wrapped in a tidy iOS settings
/// row, gracefully degrading on non-iOS platforms.
class IosSegmentedRow<T extends Object> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool enabled;
  final T selected;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  const IosSegmentedRow({
    super.key,
    required this.title,
    this.subtitle,
    this.enabled = true,
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return IgnorePointer(
      ignoring: !enabled,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              CupertinoSlidingSegmentedControl<T>(
                groupValue: selected,
                backgroundColor: dark
                    ? Colors.white.withValues(alpha: 0.08)
                    : colors.surfaceContainerHighest.withValues(alpha: 0.72),
                thumbColor: dark
                    ? const Color(0xFF3A3A3C)
                    : const Color(0xFFFFFFFF),
                children: {
                  for (final (value, label) in options)
                    value: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 5,
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: selected == value
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected == value
                              ? colors.onSurface
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                },
                onValueChanged: (value) {
                  if (value != null && enabled) onChanged(value);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact iOS pill descriptor for horizontal host / scope switchers.
class IosPillItem {
  final Key? key;
  final String label;
  final IconData? icon;
  final Color? dotColor;
  final bool selected;
  final VoidCallback onTap;

  const IosPillItem({
    this.key,
    required this.label,
    this.icon,
    this.dotColor,
    required this.selected,
    required this.onTap,
  });
}

/// Sleek Apple-style horizontal capsule bar for switching hosts or filters
/// without Material checkmark chip clutter.
class IosHostPillBar extends StatelessWidget {
  final List<IosPillItem> items;
  final ({Key? key, String label, IconData icon, VoidCallback onTap})? action;

  const IosHostPillBar({super.key, required this.items, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final unselectedFill = dark
        ? const Color(0xFF1C1C1E)
        : const Color(0xFFFFFFFF);
    final borderColor = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                key: item.key,
                color: item.selected ? colors.primary : unselectedFill,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: item.selected ? colors.primary : borderColor,
                    width: 0.7,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: item.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.dotColor != null) ...[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: item.selected
                                  ? Colors.white
                                  : item.dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                        ] else if (item.icon != null) ...[
                          Icon(
                            item.icon,
                            size: 15,
                            color: item.selected
                                ? colors.onPrimary
                                : colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          item.label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: item.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: item.selected
                                ? colors.onPrimary
                                : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (action != null)
            Material(
              key: action!.key,
              color: unselectedFill,
              shape: StadiumBorder(
                side: BorderSide(color: borderColor, width: 0.7),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: action!.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(action!.icon, size: 15, color: colors.primary),
                      const SizedBox(width: 4),
                      Text(
                        action!.label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// iOS rounded-square 30x30 icon badge matching `SettingsNavRow`.
class IosLeadingBadge extends StatelessWidget {
  final IconData icon;
  final Color color;

  const IosLeadingBadge({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    return Container(
      width: ios ? 30 : 34,
      height: ios ? 30 : 34,
      decoration: BoxDecoration(
        color: ios ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(ios ? 7 : 10),
      ),
      child: Icon(
        icon,
        size: ios ? 17 : 19,
        color: ios ? Colors.white : color,
      ),
    );
  }
}
