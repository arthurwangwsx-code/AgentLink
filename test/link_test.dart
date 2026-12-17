import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_chat_flutter/link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('empty and incorrect pins never match', () {
    final good = "SHA256:${List.filled(43, 'A').join()}";
    expect(fingerprintMatches('', good), isFalse);
    expect(fingerprintMatches(good.toLowerCase(), good), isFalse);
    expect(fingerprintMatches(good, good), isTrue);
    expect(fingerprintMatches(good, 'not-a-key'), isFalse);
  });

  test('paths remain separate SSH arguments and reject controls', () {
    expect(
      const AgentTarget('Synthetic', "/bin/it's", '/work area').command,
      r"cd '/work area' && exec '/bin/it'\''s' 'acp'",
    );
    expect(
      () => const AgentTarget('Synthetic', 'relative', '/work').command,
      throwsA(isA<LinkIssue>()),
    );
    expect(
      () => const AgentTarget('Synthetic', '/bin/ok', '/work\nrm').command,
      throwsA(isA<LinkIssue>()),
    );
  });

  test('discovery parses supported multi-protocol agents and rejects unknown or relative paths', () {
    final result = parseDiscovery(
      'home\t/home/test\n'
      'Antigravity\t/bin/agy\tacp\n'
      'Codex\t/usr/local/bin/codex\tcodex_jsonl\n'
      'ClaudeCode\t/usr/local/bin/claude\tclaude_stream_json\n'
      'OpenClaw\t/opt/homebrew/bin/openclaw\tacp\n'
      'UnknownTool\t/bin/unknown\tacp\n'
      'Hermes\trelative\tacp\n',
    );
    expect(
      result.map((x) => (x.title, x.protocol)),
      [
        ('Antigravity', BackendProtocol.acp),
        ('Codex', BackendProtocol.codexJsonl),
        ('Claude Code', BackendProtocol.claudeStreamJson),
        ('OpenClaw', BackendProtocol.acp),
      ],
    );
    expect(result.every((x) => x.cwd == '/home/test'), isTrue);
    expect(parseDiscovery('Antigravity\t/bin/agy\n'), isEmpty);
  });

  test('JSONL tolerates packet splitting with multibyte text', () async {
    final bytes = Uint8List.fromList(
      utf8.encode('{"jsonrpc":"2.0","text":"你好"}\n{"jsonrpc":"2.0","id":5}\n'),
    );
    final source = Stream<Uint8List>.fromIterable(
      bytes.map((b) => Uint8List.fromList([b])),
    );
    final values = await acpFrames(source).toList();
    expect(values.first['text'], '你好');
    expect(values.last['id'], 5);
  });

  test('invalid, partial and oversized frames are rejected', () async {
    for (final value in [
      '{}\n',
      '{"jsonrpc":"2.0"}',
      List.filled(2097153, 'x').join(),
    ]) {
      await expectLater(
        acpFrames(Stream.value(Uint8List.fromList(utf8.encode(value)))),
        emitsError(isA<FormatException>()),
      );
    }
  });
}
