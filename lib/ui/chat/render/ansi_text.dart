import 'package:flutter/material.dart';

/// Lightweight zero-dependency ANSI SGR escape sequence parser that turns
/// terminal color/bold codes into styled [TextSpan]s while stripping unknown
/// CSI sequences cleanly.
class AnsiText {
  static final _csi = RegExp(r'\x1B\[([0-9;?]*)([A-Za-z])');

  static TextSpan parse(
    String input, {
    required TextStyle baseStyle,
    required Brightness brightness,
  }) {
    final isDark = brightness == Brightness.dark;
    final spans = <TextSpan>[];
    var cursor = 0;
    Color? fg;
    Color? bg;
    var bold = false;
    var dim = false;
    var italic = false;
    var underline = false;

    void pushText(String segment) {
      if (segment.isEmpty) return;
      final effectiveFg = dim
          ? (fg ?? baseStyle.color)?.withValues(alpha: 0.65)
          : fg;
      spans.add(
        TextSpan(
          text: segment,
          style: baseStyle.copyWith(
            color: effectiveFg,
            backgroundColor: bg,
            fontWeight: bold ? FontWeight.w700 : baseStyle.fontWeight,
            fontStyle: italic ? FontStyle.italic : baseStyle.fontStyle,
            decoration: underline ? TextDecoration.underline : null,
          ),
        ),
      );
    }

    for (final match in _csi.allMatches(input)) {
      if (match.start > cursor) {
        pushText(input.substring(cursor, match.start));
      }
      cursor = match.end;
      final cmd = match.group(2);
      if (cmd != 'm') continue; // Strip non-SGR cursor/erase CSI codes.

      final paramsRaw = match.group(1) ?? '';
      final codes = paramsRaw.isEmpty
          ? const [0]
          : paramsRaw.split(';').map((s) => int.tryParse(s) ?? 0).toList();

      for (final code in codes) {
        switch (code) {
          case 0:
            fg = null;
            bg = null;
            bold = false;
            dim = false;
            italic = false;
            underline = false;
          case 1:
            bold = true;
          case 2:
            dim = true;
          case 3:
            italic = true;
          case 4:
            underline = true;
          case 22:
            bold = false;
            dim = false;
          case 23:
            italic = false;
          case 24:
            underline = false;
          case 39:
            fg = null;
          case 49:
            bg = null;
          case >= 30 && <= 37:
            fg = _ansiColor(code - 30, bright: false, isDark: isDark);
          case >= 90 && <= 97:
            fg = _ansiColor(code - 90, bright: true, isDark: isDark);
          case >= 40 && <= 47:
            bg = _ansiColor(
              code - 40,
              bright: false,
              isDark: isDark,
            ).withValues(alpha: 0.25);
          case >= 100 && <= 107:
            bg = _ansiColor(
              code - 100,
              bright: true,
              isDark: isDark,
            ).withValues(alpha: 0.25);
        }
      }
    }

    if (cursor < input.length) {
      pushText(input.substring(cursor));
    }
    return TextSpan(style: baseStyle, children: spans);
  }

  static String strip(String input) => input.replaceAll(_csi, '');

  static Color _ansiColor(int index, {required bool bright, required bool isDark}) {
    if (isDark) {
      const normal = [
        Color(0xFF484F58),
        Color(0xFFFF7B72),
        Color(0xFF3FB950),
        Color(0xFFD29922),
        Color(0xFF58A6FF),
        Color(0xFFBC8CFF),
        Color(0xFF39C5CF),
        Color(0xFFB1BAC4),
      ];
      const hi = [
        Color(0xFF6E7681),
        Color(0xFFFFA198),
        Color(0xFF56D364),
        Color(0xFFE3B341),
        Color(0xFF79C0FF),
        Color(0xFFD2A8FF),
        Color(0xFF56D4DD),
        Color(0xFFF0F6FC),
      ];
      return (bright ? hi : normal)[index.clamp(0, 7)];
    }
    const normal = [
      Color(0xFF24292F),
      Color(0xFFCF222E),
      Color(0xFF116329),
      Color(0xFF9A6700),
      Color(0xFF0969DA),
      Color(0xFF8250DF),
      Color(0xFF1B7C83),
      Color(0xFF57606A),
    ];
    const hi = [
      Color(0xFF57606A),
      Color(0xFFA40E26),
      Color(0xFF1A7F37),
      Color(0xFFBF8700),
      Color(0xFF218BFF),
      Color(0xFFA475F9),
      Color(0xFF3192AA),
      Color(0xFF6E7781),
    ];
    return (bright ? hi : normal)[index.clamp(0, 7)];
  }
}
