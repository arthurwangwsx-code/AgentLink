import 'package:xterm/xterm.dart';

class SessionTerminal extends Terminal {
  SessionTerminal() : super(maxLines: 5000) {
    onPrivateOSC = (code, args) {
      if (code == '133' && args.isNotEmpty) {
        final marker = args.first;
        if (marker == 'A' || marker == 'B' || marker == 'C' || marker == 'D') {
          atShell = marker == 'B';
          invalidate?.call();
        }
      }
      if (code != '7') return;
      directory = null;
      final uri = Uri.tryParse(args.join(';'));
      if (uri != null && uri.scheme == 'file' && uri.path.startsWith('/')) {
        try {
          final path = Uri.decodeComponent(uri.path);
          if (!RegExp(r'[\x00-\x1f]').hasMatch(path)) directory = path;
        } on FormatException {
          directory = null;
        }
      }
      invalidate?.call();
    };
  }
  bool? atShell;
  String? directory;
  void Function()? invalidate;
  bool Function(TerminalKey)? intercept;
  void Function(String)? typing;
  @override
  bool keyInput(
    TerminalKey key, {
    bool shift = false,
    bool alt = false,
    bool ctrl = false,
  }) {
    if (!shift && !alt && !ctrl && intercept?.call(key) == true) return true;
    invalidate?.call();
    return super.keyInput(key, shift: shift, alt: alt, ctrl: ctrl);
  }

  @override
  void textInput(String text) {
    typing?.call(text);
    super.textInput(text);
  }

  @override
  void paste(String text) {
    invalidate?.call();
    super.paste(text);
  }
}
