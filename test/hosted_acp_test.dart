import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/acp_adapter.dart';
import 'package:agent_chat_flutter/backends/hosted_acp_runtime.dart';
import 'package:agent_chat_flutter/backends/codex_runtime.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/persistent_session.dart';
import 'package:agent_chat_flutter/state/remote_history_projection.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:flutter_test/flutter_test.dart';

class ReplayChannel implements TransportChannel {
  final output = StreamController<Uint8List>();
  final calls = <String>[];
  bool fail = false;
  bool busy = false;
  bool load = true;
  String id = 'sid';
  @override
  Stream<Uint8List> get stdout => output.stream;
  @override
  Stream<Uint8List> get stderr => const Stream.empty();
  @override
  Future<void> get done => output.done;
  @override
  int? get exitCode => null;
  @override
  Future<void> close() => output.close();
  @override
  Future<void> closeStdin() => close();
  void emit(Map value) => output.add(
    Uint8List.fromList(
      utf8.encode('${jsonEncode({'jsonrpc': '2.0', ...value})}\n'),
    ),
  );
  @override
  void write(Uint8List data) {
    final frame = jsonDecode(utf8.decode(data));
    final method = frame['method'];
    calls.add(method);
    final request = frame['id'];
    if (method == 'initialize') {
      emit({
        'id': request,
        'result': {
          'protocolVersion': 1,
          'agentCapabilities': {'loadSession': load},
        },
      });
      return;
    }
    if (method != 'session/load' || fail) {
      emit({
        'id': request,
        'error': {'code': -1},
      });
      return;
    }
    if (!busy) {
      for (final pair in [
        ('other', 'foreign'),
        ('sid', 'same'),
        ('sid', 'same'),
      ]) {
        for (final role in ['user', 'agent']) {
          emit({
            'method': 'session/update',
            'params': {
              'sessionId': pair.$1,
              'update': {
                'sessionUpdate': '${role}_message_chunk',
                'content': {'type': 'text', 'text': pair.$2},
              },
            },
          });
        }
      }
    }
    emit({
      'id': request,
      'result': {'sessionId': id, 'agentLinkBusy': busy},
    });
  }
}

void main() {
  test(
    'foreground import restores history without advertising survival',
    () async {
      final ch = ReplayChannel();
      final session = AcpSession(ch);
      await session.start('/tmp', resumeSessionId: 'sid');
      expect(projectRemoteHistory(session.importedHistory!), hasLength(4));
      expect(session, isNot(isA<PersistentAgentSession>()));
      expect(ch.calls, ['initialize', 'session/load']);
      await session.close();
    },
  );

  test('foreground preference survives serialization without a scope', () {
    const profile = AgentProfile('Antigravity', 'agy', '/work');
    final saved = AgentProfile.fromJson(
      profile.copyWith(foregroundOnly: true).toJson(),
    );
    expect(saved.foregroundOnly, isTrue);
    expect(saved.persistentSessions, isFalse);
    expect(saved.persistentScope, isEmpty);
  });
  test(
    'busy host blocks submission and ordered replay is idempotent',
    () async {
      final ch = ReplayChannel()..busy = true;
      final s = HostedAcpSession(ch, 'scope');
      await s.start('/tmp', resumeSessionId: 'sid');
      expect(s.remoteSnapshot!.state, RemoteExecutionState.running);
      await expectLater(s.send('bad', (_) {}), throwsA(anything));
      ch.busy = false;
      await Future.wait([s.refreshRemoteHistory(), s.refreshRemoteHistory()]);
      final messages = projectRemoteHistory(s.remoteSnapshot!);
      expect(messages.map((m) => m.body), List.filled(4, 'same'));
      expect(messages.first.remoteTurnId, isNot(messages.last.remoteTurnId));
      expect(mergeRemoteHistory(messages, s.remoteSnapshot!), hasLength(4));
      expect(ch.calls, ['initialize', 'session/load', 'session/load']);
      await s.close();
    },
  );
  test(
    'unavailable load, missing thread and changed ID never start replacements',
    () async {
      for (final ch in [
        ReplayChannel()..load = false,
        ReplayChannel()..fail = true,
        ReplayChannel()..id = 'wrong',
      ]) {
        final s = HostedAcpSession(ch, 'scope');
        await expectLater(
          s.start('/tmp', resumeSessionId: 'sid'),
          throwsA(anything),
        );
        expect(ch.calls, isNot(contains('session/new')));
        expect(s.remoteSnapshot, isNull);
        await s.close();
      }
    },
  );
  test(
    'pinned host and profile scope validated before launching either provider',
    () {
      const host = HostProfile('localhost', 22, 'qa', 'pin');
      const other = HostProfile('localhost', 22, 'qa', 'other');
      const agy = AgentProfile('Agent', 'agy', '/work');
      expect(
        HostedAcpRuntime.supports(agy.copyWith(executable: 'other')),
        isFalse,
      );
      final bound = agy.copyWith(
        persistentScope: HostedAcpRuntime.scope(host, agy),
      );
      expect(
        () => HostedAcpRuntime.command(other, bound, 'unused'),
        throwsA(anything),
      );
      expect(
        () => HostedAcpRuntime.command(
          host,
          bound.copyWith(executable: 'agy2'),
          'unused',
        ),
        throwsA(anything),
      );
      const provider = NativeCodexRuntimeProvider();
      const cli = AgentProfile(
        'Codex',
        'codex2',
        '/work',
        [],
        BackendProtocol.codexJsonl,
      );
      final dedicated = cli.copyWith(
        persistentScope: provider.dedicatedScope(host, cli),
      );
      expect(() => provider.proxyCommand(other, dedicated), throwsA(anything));
      expect(
        () => provider.proxyCommand(
          host,
          dedicated.copyWith(executable: 'codex'),
        ),
        throwsA(anything),
      );
    },
  );
}
