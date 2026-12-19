import 'package:agent_chat_flutter/remote/shell_history.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/transport/ssh/ssh_connection_pool.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agent_chat_flutter/remote/remote_tools.dart';

void main() {
  test('history filters partial records, secrets and terminal escapes', () {
    expect(
      historyLines(
        'partial\n: 1:0;pwd\ntoken=private\nls\n\x1b[2J\npwd',
        HistorySource.zsh,
        truncated: true,
      ),
      ['pwd', 'ls'],
    );
    expect(historyLines('- cmd: echo hello\n  when: 1', HistorySource.fish), [
      'echo hello',
    ]);
  });
  test('host organization preserves identity across backup round trips', () {
    const host = HostProfile('alpha', 22, 'fixture', 'pin');
    final labeled = host.copyWith(group: 'Work', favorite: true);
    expect(labeled.hostKey, host.hostKey);
    expect(HostProfile.fromJson(labeled.toJson()), labeled);
    expect(HostProfile.fromJson(host.toJson()).favorite, isFalse);
  });
  test(
    'jump routes reject cycles and missing hosts without direct fallback',
    () {
      final pool = SshConnectionPool();
      const a = HostProfile('alpha', 22, 'fixture', 'a');
      final b = a.copyWith(host: 'beta', jumpHostKey: a.hostKey);
      final c = a.copyWith(host: 'gamma', jumpHostKey: b.hostKey);
      final saved = {a.hostKey: a, b.hostKey: b};
      pool.resolveJump = (k) => saved[k];
      expect(pool.route(c), [b, a]);
      saved[a.hostKey] = a.copyWith(jumpHostKey: b.hostKey);
      expect(() => pool.route(c), throwsStateError);
      saved.clear();
      expect(() => pool.route(c), throwsStateError);
    },
  );

  test('SFTP names stay in requested directory', () {
    expect(childPath('/', '资料 1.txt'), '/资料 1.txt');
    for (final name in ['', '..', '.', '../outside', 'a/b', '\x00']) {
      expect(() => childPath('/tmp', name), throwsFormatException);
    }
  });
  test('tunnels reject invalid ports and default to loopback', () {
    for (final kind in TunnelKind.values) {
      expect(
        () => TunnelSpec(kind, 65536, 'localhost', 443),
        throwsFormatException,
      );
      expect(
        TunnelSpec(kind, 8080, 'localhost', 443).label,
        contains('127.0.0.1:8080'),
      );
    }
    expect(
      () => TunnelSpec(TunnelKind.remote, 8000, '', 0),
      throwsFormatException,
    );
  });
}
