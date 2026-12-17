import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../state/interface_prefs_controller.dart';
import '../settings/pages/interface_settings_page.dart';

/// Right-side frosted Quick Panel triggered by swiping right-to-left over chat
/// (always available even while one or more conversations are running!),
/// automatically yielding to horizontally scrollable code blocks and tables.
class QuickPanelScaffold extends StatefulWidget {
  final Widget child;
  final bool swipeEnabled;
  final List<QuickPanelItem> items;
  final ValueChanged<QuickPanelItem> onSelectItem;

  const QuickPanelScaffold({
    super.key,
    required this.child,
    required this.swipeEnabled,
    required this.items,
    required this.onSelectItem,
  });

  @override
  State<QuickPanelScaffold> createState() => QuickPanelScaffoldState();
}

class QuickPanelScaffoldState extends State<QuickPanelScaffold>
    with SingleTickerProviderStateMixin {
  static const double panelWidth = 256.0;
  static const double _rightEdgeGrabWidth = 40.0;

  late final AnimationController _controller;
  bool _dragging = false;
  bool _horizontalChildScrolling = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  bool get isOpen => _controller.value > 0.5;

  void openPanel() => _controller.fling(velocity: 2.2);

  void closePanel() => _controller.fling(velocity: -2.2);

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.horizontal) {
      if (notification is ScrollStartNotification) {
        _horizontalChildScrolling = true;
      } else if (notification is ScrollEndNotification) {
        _horizontalChildScrolling = false;
      }
    }
    return false;
  }

  void _onDragStart(DragStartDetails details) {
    if (!widget.swipeEnabled || _horizontalChildScrolling) return;
    final width = MediaQuery.sizeOf(context).width;
    final nearRightEdge = details.globalPosition.dx >= width - _rightEdgeGrabWidth;
    if (nearRightEdge || _controller.value > 0.02) {
      _dragging = true;
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final delta = -(details.primaryDelta ?? 0) / panelWidth;
    _controller.value = (_controller.value + delta).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final vx = details.primaryVelocity ?? 0;
    if (vx < -280 || (vx.abs() < 280 && _controller.value > 0.35)) {
      openPanel();
    } else {
      closePanel();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: Stack(
        children: [
          widget.child,
          if (widget.swipeEnabled)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: _rightEdgeGrabWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: _onDragStart,
                onHorizontalDragUpdate: _onDragUpdate,
                onHorizontalDragEnd: _onDragEnd,
              ),
            ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final v = _controller.value;
              if (v <= 0.001) return const SizedBox.shrink();
              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      key: const Key('quickPanelScrim'),
                      onTap: closePanel,
                      onHorizontalDragStart: _onDragStart,
                      onHorizontalDragUpdate: _onDragUpdate,
                      onHorizontalDragEnd: _onDragEnd,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.42 * v),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: -panelWidth * (1 - v),
                    width: panelWidth,
                    child: GestureDetector(
                      onHorizontalDragStart: _onDragStart,
                      onHorizontalDragUpdate: _onDragUpdate,
                      onHorizontalDragEnd: _onDragEnd,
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
                                ? const Color(0xE6181A24)
                                : colors.surface.withValues(alpha: 0.94),
                            child: SafeArea(
                              left: false,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      12,
                                      10,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            l10n.quickPanelTitle,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 20,
                                          ),
                                          onPressed: closePanel,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Divider(height: 1),
                                  Expanded(
                                    child: ListView(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      children: [
                                        for (final item in widget.items)
                                          ListTile(
                                            key: Key(
                                              'quickPanelItem_${item.name}',
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            leading: Icon(
                                              quickPanelItemIcon(item),
                                              size: 20,
                                              color: colors.onSurfaceVariant,
                                            ),
                                            title: Text(
                                              quickPanelItemLabel(l10n, item),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                            ),
                                            onTap: () {
                                              closePanel();
                                              widget.onSelectItem(item);
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
