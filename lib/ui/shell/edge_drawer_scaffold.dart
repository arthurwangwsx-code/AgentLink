import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'drawer_drag.dart';

/// Codex-aligned left-edge interactive drawer shell with real-time finger
/// tracking, scrim dimming, and subtle push animation of the chat canvas.
class EdgeDrawerScaffold extends StatefulWidget {
  final Widget drawer;
  final Widget child;
  final bool enabled;

  const EdgeDrawerScaffold({
    super.key,
    required this.drawer,
    required this.child,
    this.enabled = true,
  });

  @override
  State<EdgeDrawerScaffold> createState() => EdgeDrawerScaffoldState();
}

class EdgeDrawerScaffoldState extends State<EdgeDrawerScaffold>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  bool get isOpen => _controller.value > 0.5;

  double _drawerWidth(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return (width * 0.90).clamp(0.0, 420.0);
  }

  void openDrawer() {
    if (!widget.enabled) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    _controller.animateTo(1, curve: Curves.easeOutCubic);
  }

  void closeDrawer() {
    FocusManager.instance.primaryFocus?.unfocus();
    _controller.animateTo(0, curve: Curves.easeOutCubic);
  }

  void toggleDrawer() {
    if (isOpen) {
      closeDrawer();
    } else {
      openDrawer();
    }
  }

  void _onDragStart() {
    if (!widget.enabled) return;
    _controller.stop();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onDragDelta(double dx) {
    if (!widget.enabled) return;
    final width = _drawerWidth(context);
    _controller.value = (_controller.value + dx / width).clamp(0.0, 1.0);
  }

  void _onDragEnd(double velocity) {
    final shouldOpen =
        velocity > 320 || (velocity >= -320 && _controller.value > 0.35);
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
      DrawerDragRecognizer:
          GestureRecognizerFactoryWithHandlers<DrawerDragRecognizer>(
            () => DrawerDragRecognizer(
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
    final width = _drawerWidth(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return PopScope(
          canPop: t <= 0.05,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && t > 0.05) closeDrawer();
          },
          child: RawGestureDetector(
            behavior: HitTestBehavior.translucent,
            gestures: widget.enabled ? _gestures(context) : const {},
            child: Stack(
              children: [
                Transform.translate(
                  offset: Offset(width * 0.22 * t, 0),
                  child: IgnorePointer(
                    ignoring: t > 0.05,
                    child: DrawerCoverage(
                      covered: t > 0 || DrawerCoverage.of(context),
                      child: widget.child,
                    ),
                  ),
                ),
                if (t > 0.001)
                  Positioned.fill(
                    child: GestureDetector(
                      key: const Key('drawerScrim'),
                      onTap: closeDrawer,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.42 * t),
                      ),
                    ),
                  ),
                if (t > 0.001)
                  Positioned(
                    top: 0,
                    bottom: MediaQuery.viewInsetsOf(context).bottom,
                    left: -width * (1 - t),
                    width: width,
                    child: Material(
                      elevation: 16 * t,
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: widget.drawer,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
