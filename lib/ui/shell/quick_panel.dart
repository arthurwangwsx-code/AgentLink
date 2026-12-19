import 'package:adaptive_ui/adaptive_ui.dart';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../state/interface_prefs_controller.dart';
import '../settings/pages/interface_settings_page.dart';
import 'drawer_drag.dart';

typedef QuickPanelContentBuilder = Widget Function(
  BuildContext context,
  VoidCallback closePanel,
);

/// Right-side frosted panel triggered by swiping right-to-left anywhere across
/// the chat canvas (always available even while one or more conversations are
/// running!), automatically yielding to horizontally scrollable code blocks
/// and tables.
///
/// When [panelBuilder] is provided, hosts the full extensible side panel (e.g.
/// `ChatSidePanel`); otherwise falls back to the compact shortcut list.
class QuickPanelScaffold extends StatefulWidget {
  final Widget child;
  final bool swipeEnabled;
  final List<QuickPanelItem> items;
  final ValueChanged<QuickPanelItem> onSelectItem;
  final QuickPanelContentBuilder? panelBuilder;

  const QuickPanelScaffold({
    super.key,
    required this.child,
    required this.swipeEnabled,
    required this.items,
    required this.onSelectItem,
    this.panelBuilder,
  });

  @override
  State<QuickPanelScaffold> createState() => QuickPanelScaffoldState();
}

class QuickPanelScaffoldState extends State<QuickPanelScaffold>
    with SingleTickerProviderStateMixin {
  static const double compactPanelWidth = 256.0;

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
    );
  }

  bool get isOpen => _controller.value > 0.5;

  double _panelWidth(BuildContext context) {
    if (widget.panelBuilder == null) return compactPanelWidth;
    final screenWidth = MediaQuery.sizeOf(context).width;
    return (screenWidth * 0.86).clamp(300.0, 360.0);
  }

  void openPanel() {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    _controller.animateTo(1, curve: Curves.easeOutCubic);
  }

  void closePanel() {
    _controller.animateTo(0, curve: Curves.easeOutCubic);
  }

  void _onDragStart() {
    if (!widget.swipeEnabled) return;
    _controller.stop();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onDragDelta(double dx) {
    if (!widget.swipeEnabled) return;
    final width = _panelWidth(context);
    _controller.value = (_controller.value - dx / width).clamp(0.0, 1.0);
  }

  void _onDragEnd(double velocity) {
    final shouldOpen =
        velocity < -280 || (velocity.abs() <= 280 && _controller.value > 0.35);
    if (shouldOpen) {
      HapticFeedback.selectionClick();
      _controller.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      _controller.animateTo(0, curve: Curves.easeOutCubic);
    }
  }

  Map<Type, GestureRecognizerFactory> _gestures(BuildContext context) {
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    return {
      QuickPanelDragRecognizer:
          GestureRecognizerFactoryWithHandlers<QuickPanelDragRecognizer>(
            () => QuickPanelDragRecognizer(
              isOpen: () => _controller.value > 0.01,
              onStart: _onDragStart,
              onDelta: _onDragDelta,
              onEnd: _onDragEnd,
              debugOwner: this,
            ),
            (recognizer) => recognizer.gestureSettings = settings,
          ),
    };
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final width = _panelWidth(context);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final v = _controller.value;
        final open = v > 0.001;
        return PopScope(
          canPop: v <= 0.05,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && v > 0.05) closePanel();
          },
          child: Stack(
            children: [
              RawGestureDetector(
                behavior: HitTestBehavior.translucent,
                gestures: widget.swipeEnabled ? _gestures(context) : const {},
                child: DrawerCoverage(
                  covered: v > 0 || DrawerCoverage.of(context),
                  child: widget.child,
                ),
              ),
              if (open)
                Positioned.fill(
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.deferToChild,
                    gestures: widget.swipeEnabled
                        ? _gestures(context)
                        : const {},
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: GestureDetector(
                            key: const Key('quickPanelScrim'),
                            onTap: closePanel,
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: 0.42 * v),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          bottom: 0,
                          right: -width * (1 - v),
                          width: width,
                          child: ClipRRect(
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(24),
                              bottomLeft: Radius.circular(24),
                            ),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(
                                sigmaX: 16 * v,
                                sigmaY: 16 * v,
                              ),
                              child: Material(
                                key: const Key('quickPanelSurface'),
                                color: dark
                                    ? colors.surface.withValues(alpha: .94)
                                    : colors.surface.withValues(alpha: 0.96),
                                child: widget.panelBuilder != null
                                    ? widget.panelBuilder!(context, closePanel)
                                    : _CompactQuickPanelBody(
                                        l10n: AppLocalizations.of(context),
                                        items: widget.items,
                                        onClose: closePanel,
                                        onSelectItem: (item) {
                                          closePanel();
                                          widget.onSelectItem(item);
                                        },
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CompactQuickPanelBody extends StatelessWidget {
  final AppLocalizations l10n;
  final List<QuickPanelItem> items;
  final VoidCallback onClose;
  final ValueChanged<QuickPanelItem> onSelectItem;

  const _CompactQuickPanelBody({
    required this.l10n,
    required this.items,
    required this.onClose,
    required this.onSelectItem,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      left: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.quickPanelTitle,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const PlatformIcon(
                    Icons.close_rounded,
                    size: UiMetrics.action,
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              children: [
                for (final item in items)
                  ListTile(
                    key: Key('quickPanelItem_${item.name}'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: PlatformIcon(
                      quickPanelItemIcon(item),
                      size: UiMetrics.action,
                      color: colors.onSurfaceVariant,
                    ),
                    title: Text(
                      quickPanelItemLabel(l10n, item),
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    onTap: () => onSelectItem(item),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
