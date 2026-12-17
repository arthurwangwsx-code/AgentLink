import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart' show Terminal, TerminalKey;

/// Applies Ctrl / Alt modifiers to a single character using xterm C0 / ESC
/// conventions (adapted from dsh-Go's terminal_keys.dart).
String withTerminalModifiers(String text, {bool ctrl = false, bool alt = false}) {
  if (text.isEmpty || text.runes.length != 1) return text;
  var out = text;
  if (ctrl) {
    final c = text.codeUnitAt(0);
    final code = switch (c) {
      >= 0x61 && <= 0x7a => c - 0x60, // a-z
      >= 0x41 && <= 0x5a => c - 0x40, // A-Z
      _ => switch (text) {
        '@' || ' ' || '2' => 0x00,
        '[' || '3' => 0x1b,
        r'\' || '4' => 0x1c,
        ']' || '5' => 0x1d,
        '^' || '~' || '6' => 0x1e,
        '_' || '-' || '/' || '7' => 0x1f,
        '?' || '8' => 0x7f,
        _ => null,
      },
    };
    if (code != null) out = String.fromCharCode(code);
  }
  return alt ? '\x1b$out' : out;
}

enum ModifierMode { off, armed, locked }

enum TerminalExtraKey { ctrl, alt }

/// Sticky Ctrl / Alt modifier state: tap arms for the next key, long-press
/// locks until tapped again.
class TerminalModifiers extends ChangeNotifier {
  ModifierMode _ctrl = ModifierMode.off;
  ModifierMode _alt = ModifierMode.off;

  ModifierMode get ctrl => _ctrl;
  ModifierMode get alt => _alt;
  bool get any => _ctrl != ModifierMode.off || _alt != ModifierMode.off;

  void tap(TerminalExtraKey key) {
    switch (key) {
      case TerminalExtraKey.ctrl:
        _ctrl = _ctrl == ModifierMode.off
            ? ModifierMode.armed
            : ModifierMode.off;
      case TerminalExtraKey.alt:
        _alt = _alt == ModifierMode.off
            ? ModifierMode.armed
            : ModifierMode.off;
    }
    notifyListeners();
  }

  void lock(TerminalExtraKey key) {
    switch (key) {
      case TerminalExtraKey.ctrl:
        _ctrl = ModifierMode.locked;
      case TerminalExtraKey.alt:
        _alt = ModifierMode.locked;
    }
    notifyListeners();
  }

  ({bool ctrl, bool alt}) consume() {
    final result = (
      ctrl: _ctrl != ModifierMode.off,
      alt: _alt != ModifierMode.off,
    );
    var changed = false;
    if (_ctrl == ModifierMode.armed) {
      _ctrl = ModifierMode.off;
      changed = true;
    }
    if (_alt == ModifierMode.armed) {
      _alt = ModifierMode.off;
      changed = true;
    }
    if (changed) notifyListeners();
    return result;
  }

  void clear() {
    if (!any) return;
    _ctrl = ModifierMode.off;
    _alt = ModifierMode.off;
    notifyListeners();
  }
}

/// Touch-friendly key bar rendered above the soft keyboard on the terminal
/// screen (Esc, Tab, sticky Ctrl/Alt, arrows, common POSIX symbols, ^C).
class TerminalExtraKeysBar extends StatelessWidget {
  final Terminal terminal;
  final TerminalModifiers modifiers;
  final ValueChanged<String> onSendRaw;

  const TerminalExtraKeysBar({
    super.key,
    required this.terminal,
    required this.modifiers,
    required this.onSendRaw,
  });

  void _sendKey(TerminalKey key) {
    final mods = modifiers.consume();
    terminal.keyInput(key, ctrl: mods.ctrl, alt: mods.alt);
    HapticFeedback.selectionClick();
  }

  void _sendChar(String ch) {
    final mods = modifiers.consume();
    final mapped = withTerminalModifiers(ch, ctrl: mods.ctrl, alt: mods.alt);
    onSendRaw(mapped);
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: modifiers,
      builder: (context, _) {
        return Container(
          height: 44,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Row(
              children: [
                _KeyCap(label: 'ESC', onTap: () => _sendKey(TerminalKey.escape)),
                _KeyCap(label: 'TAB', onTap: () => _sendKey(TerminalKey.tab)),
                _KeyCap(
                  label: modifiers.ctrl == ModifierMode.locked ? 'CTRL*' : 'CTRL',
                  active: modifiers.ctrl != ModifierMode.off,
                  locked: modifiers.ctrl == ModifierMode.locked,
                  onTap: () {
                    modifiers.tap(TerminalExtraKey.ctrl);
                    HapticFeedback.selectionClick();
                  },
                  onLongPress: () {
                    modifiers.lock(TerminalExtraKey.ctrl);
                    HapticFeedback.mediumImpact();
                  },
                ),
                _KeyCap(
                  label: modifiers.alt == ModifierMode.locked ? 'ALT*' : 'ALT',
                  active: modifiers.alt != ModifierMode.off,
                  locked: modifiers.alt == ModifierMode.locked,
                  onTap: () {
                    modifiers.tap(TerminalExtraKey.alt);
                    HapticFeedback.selectionClick();
                  },
                  onLongPress: () {
                    modifiers.lock(TerminalExtraKey.alt);
                    HapticFeedback.mediumImpact();
                  },
                ),
                _KeyCap(
                  label: '^C',
                  onTap: () {
                    modifiers.clear();
                    onSendRaw('\x03');
                    HapticFeedback.lightImpact();
                  },
                ),
                _KeyCap(label: '←', onTap: () => _sendKey(TerminalKey.arrowLeft)),
                _KeyCap(label: '↑', onTap: () => _sendKey(TerminalKey.arrowUp)),
                _KeyCap(label: '↓', onTap: () => _sendKey(TerminalKey.arrowDown)),
                _KeyCap(label: '→', onTap: () => _sendKey(TerminalKey.arrowRight)),
                _KeyCap(label: '|', onTap: () => _sendChar('|')),
                _KeyCap(label: '~', onTap: () => _sendChar('~')),
                _KeyCap(label: '/', onTap: () => _sendChar('/')),
                _KeyCap(label: '-', onTap: () => _sendChar('-')),
                _KeyCap(label: '_', onTap: () => _sendChar('_')),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _KeyCap extends StatelessWidget {
  final String label;
  final bool active;
  final bool locked;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _KeyCap({
    required this.label,
    this.active = false,
    this.locked = false,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bg = active
        ? (locked ? colors.primary : colors.primaryContainer)
        : colors.surfaceContainerHighest.withValues(alpha: 0.7);
    final fg = active
        ? (locked ? colors.onPrimary : colors.onPrimaryContainer)
        : colors.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 38, minHeight: 32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
