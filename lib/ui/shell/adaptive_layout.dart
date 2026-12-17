import 'package:flutter/painting.dart';

/// Material 3 window size classes with landscape-phone height guard (inspired
/// by dsh-Go's adaptive_layout.dart).
enum WindowClass {
  /// Width < 600dp OR height < 480dp (phones upright or landscape).
  compact,

  /// 600dp <= width < 840dp and height >= 480dp (foldables / small tablets).
  medium,

  /// Width >= 840dp and height >= 480dp (tablets / large screens).
  expanded;

  static const double mediumMinWidth = 600.0;
  static const double expandedMinWidth = 840.0;
  static const double compactMaxHeight = 480.0;

  static WindowClass of(double width, [double height = double.infinity]) {
    if (height < compactMaxHeight) return WindowClass.compact;
    if (width >= expandedMinWidth) return WindowClass.expanded;
    if (width >= mediumMinWidth) return WindowClass.medium;
    return WindowClass.compact;
  }

  static WindowClass ofSize(Size size) => of(size.width, size.height);
}

enum LeftPaneMode { overlayDrawer, rail, persistentSidebar }

class AdaptiveLayoutPlan {
  final WindowClass windowClass;
  final LeftPaneMode leftPane;
  final bool canShowPersistentInspector;
  final double sidebarWidth;
  final double inspectorWidth;

  const AdaptiveLayoutPlan({
    required this.windowClass,
    required this.leftPane,
    required this.canShowPersistentInspector,
    this.sidebarWidth = 300.0,
    this.inspectorWidth = 340.0,
  });

  factory AdaptiveLayoutPlan.compute(
    Size size, {
    bool sidebarExpanded = true,
    bool inspectorOpen = false,
  }) {
    final wc = WindowClass.ofSize(size);
    if (wc == WindowClass.compact) {
      return const AdaptiveLayoutPlan(
        windowClass: WindowClass.compact,
        leftPane: LeftPaneMode.overlayDrawer,
        canShowPersistentInspector: false,
      );
    }
    if (wc == WindowClass.medium) {
      return const AdaptiveLayoutPlan(
        windowClass: WindowClass.medium,
        leftPane: LeftPaneMode.rail,
        canShowPersistentInspector: false,
      );
    }
    // Expanded: fold sidebar into rail when inspector is open and width < 1080
    // so the chat canvas stays >= 400dp wide.
    final bothFit = size.width >= 1080;
    final useSidebar = sidebarExpanded && (!inspectorOpen || bothFit);
    return AdaptiveLayoutPlan(
      windowClass: WindowClass.expanded,
      leftPane: useSidebar
          ? LeftPaneMode.persistentSidebar
          : LeftPaneMode.rail,
      canShowPersistentInspector: true,
    );
  }
}
