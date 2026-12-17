/// Repairs unfinished Markdown syntax at the trailing edge of a streaming
/// assistant reply so formatting does not flicker or jump mid-token.
///
/// Only the trailing unfinished block/line is adjusted:
/// - Closes unclosed inline markers (`**`, `__`, `*`, `~~`, `` ` ``) when
///   content already follows them; trims dangling lone openers.
/// - Holds back half-written images (`![alt](...`) and incomplete links until
///   valid or closes partial link targets cleanly.
/// - Holds back an incomplete table header without its delimiter row.
/// - Holds back an opening fenced code line while its info string is still
///   being typed, and closes open fenced blocks cleanly for preview rendering.
class StreamingMarkdownRepair {
  String _previous = '';
  int _scannedOffset = 0;
  bool _inFence = false;
  String _fenceMarker = '';
  int _openFenceLineStart = -1;
  int _lastBlockStart = 0;

  void reset() {
    _previous = '';
    _scannedOffset = 0;
    _inFence = false;
    _fenceMarker = '';
    _openFenceLineStart = -1;
    _lastBlockStart = 0;
  }

  String repair(String text) {
    if (text.isEmpty) return '';
    if (!text.startsWith(_previous)) {
      reset();
    }
    _previous = text;

    // Incrementally scan completed lines (terminated by '\n').
    var pos = _scannedOffset;
    while (true) {
      final nl = text.indexOf('\n', pos);
      if (nl == -1) break;
      final line = text.substring(pos, nl);
      _advanceLine(line, pos);
      pos = nl + 1;
    }
    _scannedOffset = pos;

    // Inspect trailing incomplete line on a temporary snapshot.
    var inFence = _inFence;
    var fenceMarker = _fenceMarker;
    var openFenceStart = _openFenceLineStart;
    var blockStart = _lastBlockStart;

    if (pos < text.length) {
      final tailLine = text.substring(pos);
      final trimmed = tailLine.trimLeft();
      if (!inFence && _isFenceOpener(trimmed)) {
        // Still typing the opening fence line (no newline yet) — hide it so
        // partial ```dar doesn't flicker as inline code.
        return text.substring(0, pos).trimRight();
      }
      if (inFence && _isFenceCloser(trimmed, fenceMarker)) {
        inFence = false;
      }
    }

    if (inFence) {
      // Close open fence so Markdown parser renders a clean code card.
      if (openFenceStart >= 0 && text.indexOf('\n', openFenceStart) == -1) {
        return text.substring(0, openFenceStart).trimRight();
      }
      final suffix = text.endsWith('\n') ? fenceMarker : '\n$fenceMarker';
      return '$text$suffix';
    }

    if (blockStart > text.length) blockStart = text.length;
    final prefix = text.substring(0, blockStart);
    var tail = text.substring(blockStart);

    tail = _stripUnfinishedTable(tail);
    tail = _stripPartialControlTail(tail);
    tail = _repairInlineSyntax(tail);

    if (tail.trim().isEmpty) return prefix.trimRight();
    return '$prefix$tail';
  }

  void _advanceLine(String line, int lineStart) {
    final trimmed = line.trimLeft();
    if (!_inFence) {
      final opener = _extractFenceMarker(trimmed);
      if (opener != null) {
        _inFence = true;
        _fenceMarker = opener;
        _openFenceLineStart = lineStart;
        return;
      }
      if (trimmed.isEmpty) {
        _lastBlockStart = lineStart + line.length + 1;
      }
    } else if (_isFenceCloser(trimmed, _fenceMarker)) {
      _inFence = false;
      _fenceMarker = '';
      _openFenceLineStart = -1;
      _lastBlockStart = lineStart + line.length + 1;
    }
  }

  static bool _isFenceOpener(String trimmed) =>
      trimmed.startsWith('```') || trimmed.startsWith('~~~');

  static String? _extractFenceMarker(String trimmed) {
    if (trimmed.startsWith('```')) {
      var n = 0;
      while (n < trimmed.length && trimmed.codeUnitAt(n) == 0x60) {
        n++;
      }
      return '`' * n;
    }
    if (trimmed.startsWith('~~~')) {
      var n = 0;
      while (n < trimmed.length && trimmed.codeUnitAt(n) == 0x7E) {
        n++;
      }
      return '~' * n;
    }
    return null;
  }

  static bool _isFenceCloser(String trimmed, String marker) {
    if (marker.isEmpty) return false;
    return trimmed.startsWith(marker) &&
        trimmed.substring(marker.length).trim().isEmpty;
  }

  static String _stripUnfinishedTable(String tail) {
    final lines = tail.split('\n');
    if (lines.length == 1 &&
        lines.first.trimLeft().startsWith('|') &&
        !lines.first.trimRight().endsWith('|')) {
      return '';
    }
    if (lines.length == 2 &&
        lines[0].trimLeft().startsWith('|') &&
        RegExp(r'^\|?[\s:\-|]*$').hasMatch(lines[1]) &&
        !RegExp(r'^\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?$')
            .hasMatch(lines[1].trim())) {
      return '';
    }
    return tail;
  }

  static String _stripPartialControlTail(String tail) {
    final lastNl = tail.lastIndexOf('\n');
    final lastLine = lastNl == -1 ? tail : tail.substring(lastNl + 1);
    final trimmed = lastLine.trim();
    // Hold back lone heading hash, lone list marker, or partial horizontal rule.
    if (RegExp(r'^(#{1,6}|[-*+]|---|===|<[a-zA-Z0-9_-]*)$').hasMatch(trimmed)) {
      return lastNl == -1 ? '' : tail.substring(0, lastNl);
    }
    return tail;
  }

  static String _repairInlineSyntax(String input) {
    var out = input;

    // Hold back incomplete image syntax: `![alt](https://...`
    final imgMatch = RegExp(r'!\[[^\]]*\]\([^)\n]*$').firstMatch(out);
    if (imgMatch != null) {
      out = out.substring(0, imgMatch.start);
    } else {
      final partialImg = RegExp(r'!\[[^\]]*$').firstMatch(out);
      if (partialImg != null) {
        out = out.substring(0, partialImg.start);
      }
    }

    // Complete unfinished link target `[label](https://exa` -> `[label](https://exa)`
    final openLink = RegExp(r'\[([^\]]+)\]\(([^)\n]*)$').firstMatch(out);
    if (openLink != null) {
      final target = openLink.group(2) ?? '';
      if (target.isEmpty) {
        out = out.substring(0, openLink.start) + openLink.group(1)!;
      } else {
        out = '$out)';
      }
    }

    // Inline code backticks (ignore escaped backticks).
    final backticks = RegExp(r'(?<!\\)`').allMatches(out).length;
    if (backticks.isOdd) {
      if (out.endsWith('`')) {
        out = out.substring(0, out.length - 1);
      } else {
        out = '$out`';
      }
      // Inside inline code, skip emphasis closing.
      return out;
    }

    // Bold `**`
    final boldCount = RegExp(r'(?<!\\)\*\*').allMatches(out).length;
    if (boldCount.isOdd) {
      if (out.endsWith('**')) {
        out = out.substring(0, out.length - 2);
      } else {
        out = '$out**';
      }
    }

    // Strikethrough `~~`
    final strikeCount = RegExp(r'(?<!\\)~~').allMatches(out).length;
    if (strikeCount.isOdd) {
      if (out.endsWith('~~')) {
        out = out.substring(0, out.length - 2);
      } else {
        out = '$out~~';
      }
    }

    // Single asterisk italic `*` (excluding `**` and leading list bullet `* `).
    final strippedBold = out.replaceAll('**', '');
    final italicMatches = RegExp(r'(?<!\\)\*(?!\s)').allMatches(strippedBold);
    if (italicMatches.length.isOdd) {
      if (out.endsWith('*') && !out.endsWith('**')) {
        out = out.substring(0, out.length - 1);
      } else {
        out = '$out*';
      }
    }

    return out;
  }
}

/// Convenience one-shot wrapper for tests and stateless callers.
String repairStreamingMarkdown(String text) =>
    StreamingMarkdownRepair().repair(text);
