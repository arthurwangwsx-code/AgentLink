import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/host_profile.dart';
import '../domain/agent_profile.dart';
import '../transport/chat_transport.dart';
import 'host_runtime.dart';
import 'codex_adapter.dart';

typedef RemoteEntry = ({
  String id,
  String title,
  String cwd,
  bool managed,
  bool dedicated,
});
typedef HistoryPage = ({List<RemoteEntry> entries, String? cursor});

/// Listing is independent of task execution. Providers never start a chat.
abstract interface class HistoryProvider {
  Future<HistoryPage> list(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    AgentProfile agent,
    String? cursor,
  );
}

class NativeHistory implements HistoryProvider {
  const NativeHistory();
  static final providers = <BackendProtocol, HistoryProvider>{
    BackendProtocol.acp: const NativeHistory(),
    BackendProtocol.codexJsonl: const NativeHistory(),
  };
  @override
  Future<HistoryPage> list(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    AgentProfile agent,
    String? cursor,
  ) async {
    final codex = agent.protocol == BackendProtocol.codexJsonl;
    final dedicated = <String>{};
    final managed = <String, String>{};
    if (cursor == null) {
      try {
        final cmd = await HostRuntime.ensure(transport, host, auth);
        final rows = await HostRuntime.request(
          transport,
          host,
          auth,
          '$cmd catalog ${HostRuntime.account(host, agent)} list',
        );
        for (final row in rows as List) {
          if (row['provider'] == 'private') dedicated.add(row['id'] as String);
          managed[row['id'] as String] = row['cwd'] as String? ?? agent.cwd;
        }
      } catch (_) {
        /* Native history is still useful without a deployment. */
      }
    }
    final entries = <RemoteEntry>[];
    final command = buildAgentExecCommand(
      cwd: agent.cwd,
      executable: agent.executable,
      args: codex
          ? [...normalizeProtocolArgs(agent.protocol, agent.args), 'app-server']
          : agent.args,
      extraPath: host.extraPath,
      envVars: {...host.envVars, ...agent.envVars},
    );
    final ch = await transport.openCommand(host, auth, command);
    final errors = ch.stderr.listen((_) {}, onError: (Object _) {});
    final stream = StreamIterator(jsonlObjects(ch.stdout));
    void write(Map value) => ch.write(
      Uint8List.fromList(
        utf8.encode('${jsonEncode({'jsonrpc': '2.0', ...value})}\n'),
      ),
    );
    Future<Map> call(int id, String method, Map params) async {
      write({'id': id, 'method': method, 'params': params});
      while (await stream.moveNext().timeout(const Duration(seconds: 15))) {
        final frame = stream.current;
        if (frame['method'] != null) {
          if (frame['id'] != null) {
            write({
              'id': frame['id'],
              'error': {'code': -32601, 'message': 'unsupported'},
            });
          }
          continue;
        }
        if (frame['id'] == id && frame['result'] is Map) {
          return frame['result'] as Map;
        }
        if (frame['id'] == id) break;
      }
      throw const LinkIssue('protocol');
    }

    String? next;
    try {
      await call(
        1,
        'initialize',
        codex
            ? {
                'clientInfo': {'name': 'agentlink', 'version': '2'},
              }
            : {'protocolVersion': 1, 'clientCapabilities': {}},
      );
      if (codex) write({'method': 'initialized'});
      final page = await call(2, codex ? 'thread/list' : 'session/list', {
        'cursor': ?cursor,
        if (codex) 'limit': 50,
      });
      next = page['nextCursor'] as String?;
      for (final r in page[codex ? 'data' : 'sessions'] as List) {
        final id = r[codex ? 'id' : 'sessionId'];
        if (id is! String ||
            id.isEmpty ||
            id.length > 1024 ||
            controlCharsPattern.hasMatch(id)) {
          continue;
        }
        final title = (r['title'] ?? r['name'] ?? r['preview'] ?? id)
            .toString();
        final path = r['cwd'];
        entries.add((
          id: id,
          title: title.isEmpty ? id : title,
          cwd: path is String && isValidAbsolutePosixPath(path)
              ? path
              : agent.cwd,
          managed: managed.remove(id) != null,
          dedicated: dedicated.contains(id),
        ));
      }
    } catch (_) {
      if (managed.isEmpty) rethrow;
    } finally {
      await stream.cancel();
      await errors.cancel();
      await ch.close();
    }
    for (final e in managed.entries) {
      entries.insert(0, (
        id: e.key,
        title: e.key,
        cwd: e.value,
        managed: true,
        dedicated: dedicated.contains(e.key),
      ));
    }
    return (entries: entries, cursor: next);
  }
}
