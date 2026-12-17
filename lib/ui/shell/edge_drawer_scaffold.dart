import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

  bool _dragging = false;

  bool get isOpen => _controller.value > 0.5;

  double _drawerWidth(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return (width * 0.84).clamp(270.0, 350.0);
  }

  void openDrawer() {
    if (!widget.enabled) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    _controller.animateTo(1, curve: Curves.easeOutCubic);
  }

  void closeDrawer() {
    _controller.animateTo(0, curve: Curves.easeOutCubic);
  }

  void toggleDrawer() {
    if (isOpen) {
      closeDrawer();
    } else {
      openDrawer();
    }
  }

  void _onDragStart(DragStartDetails details) {
    if (!widget.enabled) return;
    // Allow rightward swipe from anywhere on the chat canvas (avoids conflict
    // with Android/HyperOS system edge-back gesture zone while still allowing
    // left-edge swipes on iOS and desktop).
    _dragging = true;
    if (_controller.value > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging || !widget.enabled) return;
    final width = _drawerWidth(context);
    final delta = details.primaryDelta ?? 0;
    if (_controller.value == 0 && delta <= 0) return;
    if (_controller.value == 0 && delta > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _controller.value = (_controller.value + delta / width).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final velocity = details.primaryVelocity ?? 0;
    final shouldOpen =
        velocity > 320 || (velocity >= -320 && _controller.value > 0.35);
    if (shouldOpen) {
      HapticFeedback.selectionClick();
      _controller.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      _controller.animateTo(0, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = _drawerWidth(context);
    return PopScope(
      canPop: !isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isOpen) closeDrawer();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _onDragStart,
        onHorizontalDragUpdate: _onDragUpdate,
        onHorizontalDragEnd: _onDragEnd,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            return Stack(
              children: [
                Transform.translate(
                  offset: Offset(width * 0.22 * t, 0),
                  child: IgnorePointer(ignoring: t > 0.05, child: widget.child),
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
                    bottom: 0,
                    left: -width * (1 - t),
                    width: width,
                    child: Material(
                      elevation: 16 * t,
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: widget.drawer,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
