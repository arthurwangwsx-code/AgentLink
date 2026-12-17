import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Returns the semantic color tone for a context window utilization fraction.
Color contextUsageTone(ColorScheme colors, double fraction) {
  if (fraction >= 0.90) return colors.error;
  if (fraction >= 0.70) return Colors.amber.shade700;
  return colors.primary;
}

/// Draws a subtle circular context-window fullness ring around [child] (e.g.
/// the composer's left `+` button). Renders cleanly as a pass-through when
/// [fraction] is null.
class ContextRing extends StatelessWidget {
  final double? fraction;
  final Widget child;

  const ContextRing({super.key, required this.fraction, required this.child});

  @override
  Widget build(BuildContext context) {
    final value = fraction;
    if (value == null) return child;
    final clamped = value.clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;
    final tone = contextUsageTone(colors, clamped);
    final track = colors.onSurface.withValues(alpha: 0.12);

    return TweenAnimationBuilder<double>(
      tween: Tween(end: clamped),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, animated, inner) => CustomPaint(
        foregroundPainter: _ContextRingPainter(
          fraction: animated,
          trackColor: track,
          fillColor: tone,
        ),
        child: inner,
      ),
    );
  }
}

class _ContextRingPainter extends CustomPainter {
  final double fraction;
  final Color trackColor;
  final Color fillColor;

  const _ContextRingPainter({
    required this.fraction,
    required this.trackColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.5;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    final fillPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = fillColor;

    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    final sweep = math.pi * 2 * math.max(fraction, 0.02);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, fillPaint);
  }

  @override
  bool shouldRepaint(_ContextRingPainter old) =>
      old.fraction != fraction ||
      old.trackColor != trackColor ||
      old.fillColor != fillColor;
}
