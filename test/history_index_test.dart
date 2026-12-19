import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agent_chat_flutter/storage/history_index.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/persistent_session.dart';
import 'package:agent_chat_flutter/backends/native_history.dart';
import 'package:agent_chat_flutter/state/remote_history_projection.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';

import 'persistent_sessions_test.dart' show RpcFixture, PreparationTransport;

const h = HostProfile('localhost', 22, 'fixture', 'pin');
const entry = (
  id: 's',
  title: 'thread',
  cwd: '/tmp',
  managed: false,
  dedicated: false,
);
const auth = AuthCredential.password('fixture');
const profile = AgentProfile(
  'Code',
  'codex',
  '/tmp',
  [],
  BackendProtocol.codexJsonl,
);

class _Wire extends RpcFixture {
  bool mismatch = false;
  @override
  void write(Uint8List bytes) {
    final m = jsonDecode(utf8.decode(bytes));
    methods.add(m['method']);
    if (m['id'] == null) return;
    final id = mismatch ? 'another' : 's';
    if (m['method'] == 'session/load') {
      for (final kind in ['user_message_chunk', 'agent_message_chunk']) {
        emit({
          'method': 'session/update',
          'params': {
            'sessionId': id,
            'update': {
              'sessionUpdate': kind,
              'content': {
                'type': 'text',
                'text': kind.startsWith('user') ? 'question' : 'answer',
              },
            },
          },
        });
      }
    }
    emit({
      'id': m['id'],
      'result': {
        if (m['method'] == 'initialize')
          'agentCapabilities': {'loadSession': true},
        if (m['method'] == 'thread/read')
          'thread': {
            'id': id,
            'turns': [
              {
                'id': 't',
                'items': [
                  {
                    'type': 'userMessage',
                    'content': [
                      {'type': 'text', 'text': 'question'},
                    ],
                  },
                  {'type': 'agentMessage', 'text': 'answer'},
                ],
              },
            ],
          },
      },
    });
  }
}

class _Transport extends PreparationTransport {
  _Transport(super.channel);
  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async => channel;
}

class _FailedStore extends ArchiveStore {
  _FailedStore(super.file);
  @override
  Future<void> write(Map<String, dynamic> snapshot) async =>
      throw const FileSystemException('fixture failure');
}

class _Connection extends ConnectionController {
  @override
  Future<bool> ensureHostConnected(String hostKey, {bool focus = true}) async =>
      !focus;
  @override
  AuthCredential credentialForMatchingPool(HostProfile target) => auth;
}

class _Reader extends NativeHistory {
  @override
  Future<RemoteSessionSnapshot> read(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
    RemoteEntry e,
  ) => super.read(_Transport(_Wire()), host, credential, agent, e);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SQLite literal Chinese and punctuation queries, filters, replacement and deletion', () {
    final index = HistoryIndex();
    addTearDown(index.close);
    final c = ConversationRecord(
      id: 'c',
      title: 'external',
      hostKey: 'h',
      agentTitle: 'A',
      route: 'r',
      isArchived: true,
      entries: [ChatMessage(true, '测试数据 "ABC" %_')],
    );
    for (final q in ['数据', '测试数据', '"abc"', '%_', 'EXTERnal']) {
      expect(index.match([c], q), {'c'});
    }
    expect(index.match([c], '数据', archived: false), isEmpty);
    expect(index.match([c], '数据', agent: 'B'), isEmpty);
    expect(
      index.match([c], '数据', host: 'h', agent: 'A', since: c.updatedAtMs),
      {'c'},
    );
    c.entries.first.body = 'replaced';
    expect(index.match([c], '测试数据'), isEmpty);
    expect(index.match([c], 'replaced'), {'c'});
    expect(index.match([], 'replaced'), isEmpty);
  });
  for (final a in [profile, const AgentProfile('ACP', 'opencode', '/tmp')]) {
    test(
      '${a.title} loads external history without starting a turn and rejects unrelated IDs',
      () async {
        final wire = _Wire();
        final s = await const NativeHistory().read(
          _Transport(wire),
          h,
          auth,
          a,
          entry,
        );
        expect(projectRemoteHistory(s).map((m) => m.body), [
          'question',
          'answer',
        ]);
        expect(
          wire.methods,
          a == profile
              ? ['initialize', 'initialized', 'thread/read']
              : ['initialize', 'session/load'],
        );
        expect(wire.closed, true);
        final bad = _Wire()..mismatch = true;
        await expectLater(
          const NativeHistory().read(_Transport(bad), h, auth, a, entry),
          throwsA(anything),
        );
        expect(bad.closed, true);
      },
    );
  }
  test('import and refresh without focus, reopen offline and search archived transcript', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/chats.json');
    final conn = _Connection()..savedHosts[h.hostKey] = h;
    addTearDown(conn.dispose);
    final old = NativeHistory.providers[profile.protocol]!;
    NativeHistory.providers[profile.protocol] = _Reader();
    addTearDown(() => NativeHistory.providers[profile.protocol] = old);
    final chat = ChatController(
      connection: conn,
      archiveStore: ArchiveStore(file),
    );
    addTearDown(chat.dispose);
    final failed = ChatController(
      connection: conn,
      archiveStore: _FailedStore(file),
    );
    addTearDown(failed.dispose);
    await expectLater(
      failed.loadTranscript(h, profile, entry, valid: () => true),
      throwsA(isA<FileSystemException>()),
    );
    expect(failed.archiveIssue, true);
    expect(failed.conversations, isEmpty);
    final original = chat.activeId;
    final id = await chat.loadTranscript(h, profile, entry, valid: () => true);
    expect(await chat.loadTranscript(h, profile, entry, valid: () => true), id);
    expect(chat.activeId, original);
    expect(chat.conversations[id]!.entries.length, 2);
    final offline = ChatController(
      connection: conn,
      archiveStore: ArchiveStore(file),
    );
    addTearDown(offline.dispose);
    await offline.loadArchive();
    expect(offline.historyHits('answer').single['id'], id);
    expect(offline.historyHits('answer', archived: false), isEmpty);
    expect(
      offline.conversations[id]!.historyOrigin,
      chat.historyScope(h, profile),
    );
  });
}
