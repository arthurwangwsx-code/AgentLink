import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/host_profile.dart';
import '../domain/agent_profile.dart';
import '../transport/chat_transport.dart';
import 'acp_adapter.dart' show AcpReplay;
import '../domain/persistent_session.dart';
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

/// Read a complete transcript without joining, authenticating a new account,
/// sending a prompt, or accepting requests from the remote process.
abstract interface class TranscriptReader {
  Future<RemoteSessionSnapshot> read(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    AgentProfile agent,
    RemoteEntry entry,
  );
}

class NativeHistory implements HistoryProvider, TranscriptReader {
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
    return (await _query(transport, host, auth, agent, cursor, null)).page!;
  }

  @override
  Future<RemoteSessionSnapshot> read(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    AgentProfile agent,
    RemoteEntry entry,
  ) async {
    if (entry.id.isEmpty ||
        entry.id.length > 1024 ||
        controlCharsPattern.hasMatch(entry.id) ||
        !isValidAbsolutePosixPath(entry.cwd) ||
        entry.dedicated) {
      throw const LinkIssue('protocol');
    }
    return (await _query(transport, host, auth, agent, null, entry)).snapshot!;
  }

  Future<({HistoryPage? page, RemoteSessionSnapshot? snapshot})> _query(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    AgentProfile agent,
    String? cursor,
    RemoteEntry? entry,
  ) async {
    if (!const {
      BackendProtocol.acp,
      BackendProtocol.codexJsonl,
    }.contains(agent.protocol)) {
      throw const LinkIssue('protocol');
    }
    final codex = agent.protocol == BackendProtocol.codexJsonl;
    final dedicated = <String>{};
    final managed = <String, String>{};
    if (entry == null && cursor == null) {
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
    final stream = StreamIterator(
      jsonlObjects(ch.stdout, maxBytes: 16 * 1024 * 1024),
    );
    final replay = AcpReplay();
    final elapsed = Stopwatch()..start();
    void write(Map value) => ch.write(
      Uint8List.fromList(
        utf8.encode('${jsonEncode({'jsonrpc': '2.0', ...value})}\n'),
      ),
    );
    Future<Map> call(int id, String method, Map params) async {
      write({'id': id, 'method': method, 'params': params});
      while (await stream.moveNext().timeout(const Duration(seconds: 15))) {
        if (elapsed.elapsed.inSeconds > 45) throw const LinkIssue('protocol');
        final frame = stream.current;
        if (entry != null &&
            !codex &&
            id == 2 &&
            frame['method'] == 'session/update' &&
            frame['id'] == null) {
          final params = frame['params'];
          if (params is! Map ||
              params['sessionId'] != entry.id ||
              params['update'] is! Map) {
            throw const LinkIssue('protocol');
          }
          replay.add(params['update']);
          continue;
        }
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
      final init = await call(
        1,
        'initialize',
        codex
            ? {
                'clientInfo': {'name': 'agentlink', 'version': '2'},
              }
            : {'protocolVersion': 1, 'clientCapabilities': {}},
      );
      if (codex) write({'method': 'initialized'});
      if (entry != null) {
        List<Map<String, dynamic>> turns;
        if (codex) {
          final response = await call(2, 'thread/read', {
            'threadId': entry.id,
            'includeTurns': true,
          });
          final thread = response['thread'];
          if (thread is! Map ||
              thread['id'] != entry.id ||
              thread['turns'] is! List) {
            throw const LinkIssue('protocol');
          }
          turns = (thread['turns'] as List)
              .map((v) => Map<String, dynamic>.from(v as Map))
              .toList();
        } else {
          final caps = init['agentCapabilities'];
          if (caps is! Map || caps['loadSession'] != true) {
            throw const LinkIssue('protocol');
          }
          final result = await call(2, 'session/load', {
            'sessionId': entry.id,
            'cwd': entry.cwd,
            'mcpServers': [],
          });
          if (result['sessionId'] != null && result['sessionId'] != entry.id) {
            throw const LinkIssue('protocol');
          }
          turns = replay.finish();
        }
        return (
          page: null,
          snapshot: RemoteSessionSnapshot(
            sessionId: entry.id,
            state: RemoteExecutionState.idle,
            turns: turns,
          ),
        );
      }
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
    return (page: (entries: entries, cursor: next), snapshot: null);
  }
}
