import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Directional horizontal drawer drag recognizer that participates cleanly in
/// the Flutter gesture arena alongside vertical lists, taps, and inner
/// horizontally scrollable content (e.g. code blocks, wide tables).
///
/// Key invariants:
/// - Never resolves on [PointerDownEvent], preserving tap and vertical scroll.
/// - Rejects predominantly vertical drags so chat & drawer lists scroll freely.
/// - When closed, only accepts movement in [openingSign] direction (+1 right
///   for the left drawer, -1 left for the right context panel) and immediately
///   rejects the opposite direction so sibling recognizers can win it.
/// - When already open, accepts both directions for 1:1 push-back tracking.
class DrawerDragRecognizer extends OneSequenceGestureRecognizer {
  DrawerDragRecognizer({
    required this.isOpen,
    required this.onStart,
    required this.onDelta,
    required this.onEnd,
    super.debugOwner,
  });

  final ValueGetter<bool> isOpen;
  final VoidCallback onStart;
  final ValueChanged<double> onDelta;
  final ValueChanged<double> onEnd;

  static const double _slop = 8.0;
  static const double _verticalSlop = kTouchSlop;

  /// +1 opens on rightward swipe (left drawer); -1 opens on leftward swipe
  /// (right context panel).
  @protected
  double get openingSign => 1.0;

  /// Whether [distance] in the opening direction is sufficient to claim the
  /// gesture when closed.
  @protected
  bool opensAfter(double distance, PointerDeviceKind kind) => true;

  /// Horizontal fling velocity at pointer up/cancel.
  @protected
  double endVelocity(PointerEvent event) =>
      _velocity?.getVelocity().pixelsPerSecond.dx ?? 0.0;

  Offset _accum = Offset.zero;
  bool _accepted = false;
  VelocityTracker? _velocity;

  @override
  String get debugDescription => 'drawer drag';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _accum = Offset.zero;
    _accepted = false;
    _velocity = VelocityTracker.withKind(event.kind);
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void handleEvent(PointerEvent event) {
    _velocity?.addPosition(event.timeStamp, event.localPosition);

    if (event is PointerMoveEvent) {
      if (_accepted) {
        onDelta(event.delta.dx);
        return;
      }
      _accum += event.delta;
      if (_accum.dy.abs() > _verticalSlop &&
          _accum.dy.abs() > _accum.dx.abs()) {
        resolve(GestureDisposition.rejected);
        stopTrackingPointer(event.pointer);
        return;
      }
      if (_accum.dx.abs() < _slop) return;

      final open = isOpen();
      final towards = _accum.dx * openingSign;
      if (open || towards > 0) {
        if (!open && !opensAfter(towards, event.kind)) return;
        _accepted = true;
        onStart();
        resolve(GestureDisposition.accepted);
        onDelta(_accum.dx);
      } else {
        resolve(GestureDisposition.rejected);
        stopTrackingPointer(event.pointer);
      }
      return;
    }

    if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (_accepted) {
        onEnd(endVelocity(event));
      }
      stopTrackingPointer(event.pointer);
      _accepted = false;
    }
  }

  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {
    stopTrackingPointer(pointer);
    _accepted = false;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

/// Mirror recognizer for the right-side context/quick panel: opens on leftward
/// drag anywhere across the chat canvas, while strictly waiting past the
/// device's touch slop so inner horizontal [Scrollable]s (code blocks, wide
/// tables) always win the gesture arena first when touched.
class QuickPanelDragRecognizer extends DrawerDragRecognizer {
  QuickPanelDragRecognizer({
    required super.isOpen,
    required super.onStart,
    required super.onDelta,
    required super.onEnd,
    super.debugOwner,
  });

  @override
  double get openingSign => -1.0;

  @override
  bool opensAfter(double distance, PointerDeviceKind kind) =>
      distance > computeHitSlop(kind, gestureSettings);

  @override
  double endVelocity(PointerEvent event) =>
      event is PointerCancelEvent ? 0.0 : super.endVelocity(event);

  @override
  String get debugDescription => 'quick panel drag';
}

/// Nested drawers propagate coverage only at the open/closed boundary.
class DrawerCoverage extends InheritedWidget {
  const DrawerCoverage({
    super.key,
    required this.covered,
    required super.child,
  });
  final bool covered;
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DrawerCoverage>()?.covered ??
      false;
  @override
  bool updateShouldNotify(DrawerCoverage oldWidget) =>
      covered != oldWidget.covered;
}
