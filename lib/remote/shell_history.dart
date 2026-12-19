import 'dart:convert';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';

import '../storage/redactor.dart';

enum HistorySource {
  zsh('.zsh_history'),
  bash('.bash_history'),
  fish('.local/share/fish/fish_history');

  const HistorySource(this.path);
  final String path;
}

List<String> historyLines(
  String raw,
  HistorySource source, {
  bool truncated = false,
}) {
  final unique = <String>{};
  final lines = const LineSplitter().convert(raw);
  for (var i = lines.length - 1; i >= (truncated ? 1 : 0); i--) {
    var line = lines[i];
    if (source == HistorySource.fish) {
      if (!line.startsWith('- cmd: ')) continue;
      line = line.substring(7);
    }
    if (source == HistorySource.zsh) {
      line = line.replaceFirst(RegExp(r'^: [0-9]+:[0-9]+;'), '');
    }
    if (line.trim().isEmpty ||
        line.startsWith('#') ||
        line.length > 2048 ||
        line.endsWith('\\') ||
        (i > 0 && lines[i - 1].endsWith('\\')) ||
        RegExp(r'[\x00-\x1f\x7f\uFFFD]').hasMatch(line) ||
        SecretRedactor.redact(line).contains('[REDACTED') ||
        RegExp(
          r'(password|token|secret|api[_-]?key|private key)',
          caseSensitive: false,
        ).hasMatch(line)) {
      continue;
    }
    unique.add(line);
    if (unique.length == 200) break;
  }
  return unique.toList();
}

Future<List<String>> readShellHistory(
  SftpClient sftp,
  HistorySource source,
) async {
  final file = await sftp.open(source.path);
  try {
    final size = (await file.stat()).size;
    if (size == null || size < 1) return [];
    final count = min(65536, size);
    final raw = await file.readBytes(offset: size - count, length: count);
    return historyLines(
      utf8.decode(raw, allowMalformed: true),
      source,
      truncated: size > count,
    );
  } finally {
    await file.close();
  }
}
