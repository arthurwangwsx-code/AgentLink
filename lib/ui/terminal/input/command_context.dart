import 'dart:async';

import 'package:xterm/xterm.dart';

import '../../../state/session_terminal.dart';

const commands = [
  'git status',
  'git diff',
  'git push',
  'git pull',
  'git log --oneline',
  'git checkout',
  'git branch',
  'git commit',
  'git switch',
  'git add',
  'git cherry-pick',
  'ls -la',
  'ls -lh',
  'cd ..',
  'codex',
  'codex resume',
  'codex --help',
  'codex exec',
  'flutter test',
  'flutter run',
  'flutter analyze',
  'flutter build ios',
  'tmux ls',
  'ssh ',
  'pwd',
  'mkdir ',
  'grep -n ',
];
final unsafeCommand = RegExp(
  r'[\x00-\x1f\x60\x7f]|password|secret|token|auth|api.?key|private|bearer|://|[;&|<>$=]|[a-z0-9_/-]{32}',
  caseSensitive: false,
);
List<String> suggestions(String q, [Iterable<String> extra = const []]) {
  if (q.length < 2 || unsafeCommand.hasMatch(q)) return [];
  return {...extra, ...commands}
      .where(
        (s) =>
            s.startsWith(q) &&
            s != q &&
            s.length <= 180 &&
            !unsafeCommand.hasMatch(s),
      )
      .take(5)
      .toList();
}

String escapeName(String s) =>
    s.replaceAllMapped(RegExp(r'[^\w.-]'), (m) => '\\${m[0]!}');

class CommandContext {
  String? prompt;
  String pending = '';
  int row = -1;
  void reset() {
    prompt = null;
    pending = '';
    row = -1;
  }

  bool usable(Terminal t) =>
      !t.isUsingAltBuffer &&
      !t.buffer.currentLine.isWrapped &&
      t.mouseMode == MouseMode.none;
  void type(Terminal t, String text) {
    if (!usable(t) ||
        text.isEmpty ||
        !RegExp(r'^[a-zA-Z0-9_./ -]+$').hasMatch(text)) {
      reset();
      return;
    }
    final s = t.buffer.currentLine.getText();
    if (prompt == null) {
      if (t is SessionTerminal && t.atShell == false ||
          !RegExp(r'[%$#>] $').hasMatch(s) ||
          RegExp(
            r'password|passphrase|token|secret|verification code|api.?key',
            caseSensitive: false,
          ).hasMatch(s) ||
          t.buffer.cursorX != s.length) {
        return;
      }
      prompt = s;
      row = t.buffer.absoluteCursorY;
    }
    pending += text;
    if (pending.length > 120 || unsafeCommand.hasMatch(pending)) reset();
  }

  String? echo(Terminal t) {
    if (prompt == null) return null;
    final s = t.buffer.currentLine.getText(), expected = '$prompt$pending';
    if (!usable(t) ||
        row != t.buffer.absoluteCursorY ||
        !expected.startsWith(s) ||
        s.length != t.buffer.cursorX ||
        !s.startsWith(prompt!)) {
      reset();
      return null;
    }
    return s == expected ? pending : null;
  }
}

class PathLookup {
  Timer? timer;
  int epoch = 0;
  void cancel() {
    timer?.cancel();
    epoch++;
  }

  void query(
    String path,
    String q,
    Future<List<String>> Function(String) load,
    void Function(List<String>) show,
  ) {
    cancel();
    final ticket = epoch;
    timer = Timer(const Duration(milliseconds: 150), () async {
      try {
        final names = await load(path)
            .timeout(const Duration(milliseconds: 800));
        if (epoch != ticket) return;
        show(
          names
              .where(
                (s) =>
                    s != '.' &&
                    s != '..' &&
                    !s.startsWith('-') &&
                    !s.contains('/') &&
                    !unsafeCommand.hasMatch(s) &&
                    s.startsWith(q.substring(3)),
              )
              .take(5)
              .map((s) => 'cd ${escapeName(s)}')
              .where((s) => s.startsWith(q) && s != q)
              .toList(),
        );
      } on Exception {
        if (epoch == ticket) show([]);
      }
    });
  }
}
