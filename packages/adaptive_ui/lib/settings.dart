import 'symbols.dart';

import 'package:flutter/material.dart';

class SettingsSectionGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const SettingsSectionGroup({
    super.key,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.onSurfaceVariant,
              letterSpacing: 0.2,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1)
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colors.outlineVariant.withValues(alpha: 0.4),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsNavRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailingBadge;
  final Color? iconColor;
  final VoidCallback? onTap;

  const SettingsNavRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingBadge,
    this.iconColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final tint = iconColor ?? colors.primary;
    return ListTile(
      minLeadingWidth: ios ? 30 : null,
      horizontalTitleGap: ios ? 12 : null,
      contentPadding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: ios ? 0 : 4,
      ),
      leading: Container(
        width: ios ? 30 : 34,
        height: ios ? 30 : 34,
        decoration: BoxDecoration(
          color: ios ? tint : tint.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(ios ? 7 : 10),
        ),
        child: PlatformIcon(
          icon,
          size: ios ? UiMetrics.row : 19,
          color: ios
              ? (ThemeData.estimateBrightnessForColor(tint) == Brightness.dark
                    ? Colors.white
                    : Colors.black)
              : tint,
        ),
      ),
      title: Text(
        title,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(fontWeight: FontWeight.w500),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingBadge != null) ...[
            trailingBadge!,
            const SizedBox(width: 4),
          ],
          PlatformIcon(
            Icons.chevron_right_rounded,
            size: ios ? 14 : 20,
            color: ios
                ? colors.onSurfaceVariant.withValues(alpha: .55)
                : colors.onSurfaceVariant,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

class SettingsInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Widget? trailing;

  const SettingsInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: icon == null
          ? null
          : PlatformIcon(icon, size: 19, color: colors.onSurfaceVariant),
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: colors.onSurfaceVariant),
      ),
      trailing:
          trailing ??
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
    );
  }
}

class SettingsRadioRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  const SettingsRadioRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      title: Text(
        title,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: selected
          ? PlatformIcon(Icons.check_rounded, color: colors.primary)
          : null,
      onTap: onTap,
    );
  }
}
