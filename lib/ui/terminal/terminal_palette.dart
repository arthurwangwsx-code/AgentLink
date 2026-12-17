import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

/// Light and dark ANSI terminal palettes matched to the app's surface tokens.
abstract final class TerminalPalette {
  static TerminalTheme forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  static const TerminalTheme dark = TerminalTheme(
    cursor: Color(0xFFE6EDF3),
    selection: Color(0x553B82F6),
    foreground: Color(0xFFE6EDF3),
    background: Color(0xFF0D1117),
    black: Color(0xFF484F58),
    red: Color(0xFFFF7B72),
    green: Color(0xFF3FB950),
    yellow: Color(0xFFD29922),
    blue: Color(0xFF58A6FF),
    magenta: Color(0xFFBC8CFF),
    cyan: Color(0xFF39C5CF),
    white: Color(0xFFB1BAC4),
    brightBlack: Color(0xFF6E7681),
    brightRed: Color(0xFFFFA198),
    brightGreen: Color(0xFF56D364),
    brightYellow: Color(0xFFE3B341),
    brightBlue: Color(0xFF79C0FF),
    brightMagenta: Color(0xFFD2A8FF),
    brightCyan: Color(0xFF56D4DD),
    brightWhite: Color(0xFFF0F6FC),
    searchHitBackground: Color(0x66D29922),
    searchHitBackgroundCurrent: Color(0xAAD29922),
    searchHitForeground: Color(0xFF0D1117),
  );

  static const TerminalTheme light = TerminalTheme(
    cursor: Color(0xFF1F2328),
    selection: Color(0x442563EB),
    foreground: Color(0xFF1F2328),
    background: Color(0xFFFAFAFA),
    black: Color(0xFF24292F),
    red: Color(0xFFCF222E),
    green: Color(0xFF116329),
    yellow: Color(0xFF9A6700),
    blue: Color(0xFF0969DA),
    magenta: Color(0xFF8250DF),
    cyan: Color(0xFF1B7C83),
    white: Color(0xFF6E7781),
    brightBlack: Color(0xFF57606A),
    brightRed: Color(0xFFA40E26),
    brightGreen: Color(0xFF1A7F37),
    brightYellow: Color(0xFFBF8700),
    brightBlue: Color(0xFF218BFF),
    brightMagenta: Color(0xFFA475F9),
    brightCyan: Color(0xFF3192AA),
    brightWhite: Color(0xFF8C959F),
    searchHitBackground: Color(0x55E3B341),
    searchHitBackgroundCurrent: Color(0x99E3B341),
    searchHitForeground: Color(0xFF1F2328),
  );
}
