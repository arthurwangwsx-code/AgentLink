import 'package:flutter/material.dart';

/// Semantic colors do not change meaning when the accent changes.
extension AdaptiveColors on ColorScheme {
  /// Keep file type hues where possible, with at least 3:1 against surface.
  Color iconOnSurface(Color source) {
    final base = surface.computeLuminance() + 0.05;
    for (int step = 0; step < 10; step++) {
      final candidate = Color.lerp(source, onSurface, step / 10)!;
      final ratio = (candidate.computeLuminance() + 0.05) / base;
      if (ratio >= 3 || ratio <= 1 / 3) return candidate;
    }
    return onSurface;
  }

  Color get success => brightness == Brightness.dark
      ? const Color(0xff63dfa4)
      : const Color(0xff08754d);
  Color get caution => brightness == Brightness.dark
      ? const Color(0xffffc566)
      : const Color(0xff925000);
}

/// Shared modal policy. Preserve route results, caller focus and dismissal rules.
Future<T?> adaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool? showDragHandle,
  bool useSafeArea = false,
  bool isScrollControlled = false,
  bool? requestFocus,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
  Color? backgroundColor,
  Color? barrierColor,
  BoxConstraints? constraints,
  ShapeBorder? shape,
  Clip? clipBehavior,
  RouteSettings? routeSettings,
}) {
  final theme = Theme.of(context);
  final ios = theme.platform == TargetPlatform.iOS;
  final custom = backgroundColor == Colors.transparent;
  return showModalBottomSheet<T>(
    context: context,
    builder: builder,
    showDragHandle: showDragHandle ?? (enableDrag && !custom),
    useSafeArea: useSafeArea,
    isScrollControlled: isScrollControlled,
    requestFocus: requestFocus,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: useRootNavigator,
    backgroundColor: backgroundColor,
    barrierColor:
        barrierColor ??
        theme.colorScheme.scrim.withValues(alpha: ios ? 0.35 : 0.48),
    constraints: constraints ?? const BoxConstraints(maxWidth: 640),
    shape: shape,
    clipBehavior: clipBehavior ?? (custom ? Clip.none : Clip.antiAlias),
    routeSettings: routeSettings,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
  );
}

class SwipeActionSurface extends StatelessWidget {
  final IconData icon;
  final bool leading;
  const SwipeActionSurface({
    super.key,
    required this.icon,
    this.leading = false,
  });
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      color: leading ? c.tertiaryContainer : c.primaryContainer,
      alignment: leading
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Icon(
        icon,
        color: leading ? c.onTertiaryContainer : c.onPrimaryContainer,
      ),
    );
  }
}

class AdaptiveEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? action;
  const AdaptiveEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.action,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: theme.colorScheme.primary, size: 32),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
