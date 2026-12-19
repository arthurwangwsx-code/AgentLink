import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/remote/remote_fs_service.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/terminal_controller.dart';
import 'package:agent_chat_flutter/state/workspace_controller.dart';
import 'package:agent_chat_flutter/state/workstation_prefs_controller.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/storage/redactor.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/transport_registry.dart';
import 'package:agent_chat_flutter/ui/chat/render/stream_repair.dart';
import 'package:agent_chat_flutter/ui/chat/share/local_export_sheet.dart';
import 'package:agent_chat_flutter/ui/shell/adaptive_layout.dart';
import 'package:agent_chat_flutter/ui/terminal/terminal_keys.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePtyChannel implements PtyChannel {
  final _stdout = StreamController<Uint8List>();
  final _stderr = StreamController<Uint8List>();
  final _done = Completer<void>();
  final List<String> written = [];
  int lastCols = 0;
  int lastRows = 0;
  bool closed = false;

  void emitStdout(String text) =>
      _stdout.add(Uint8List.fromList(utf8.encode(text)));

  @override
  Stream<Uint8List> get stdout => _stdout.stream;

  @override
  Stream<Uint8List> get stderr => _stderr.stream;

  @override
  Future<void> get done => _done.future;

  @override
  int? get exitCode => 0;

  @override
  void resize(int cols, int rows) {
    lastCols = cols;
    lastRows = rows;
  }

  @override
  void write(Uint8List data) {
    written.add(utf8.decode(data, allowMalformed: true));
  }

  @override
  Future<void> closeStdin() async {}

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (!_done.isCompleted) _done.complete();
    await _stdout.close();
    await _stderr.close();
  }
}

class _MockPtyTransport implements ChatTransport, PtyCapableTransport {
  final _lost = StreamController<String>.broadcast();
  final List<_FakePtyChannel> openedPtys = [];

  @override
  TransportKind get kind => TransportKind.ssh;

  @override
  Stream<String> get onConnectionLost => _lost.stream;

  @override
  Future<void> verifyHost(HostProfile host) async {}

  @override
  Future<LatencySnapshot> ensureConnected(
    HostProfile host,
    AuthCredential credential,
  ) async => LatencySnapshot(
    rttMs: 12,
    reusedConnection: false,
    measuredAt: DateTime.now(),
  );

  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async => _FakePtyChannel();

  @override
  Future<PtyChannel> openShellPty(
    HostProfile host,
    AuthCredential credential, {
    required int cols,
    required int rows,
  }) async {
    final pty = _FakePtyChannel()
      ..lastCols = cols
      ..lastRows = rows;
    openedPtys.add(pty);
    return pty;
  }

  @override
  Future<LatencySnapshot?> ping(HostProfile host) async => null;

  @override
  Future<void> probeAllNow() async {}

  @override
  LatencySnapshot? latestLatency(HostProfile host) => null;

  @override
  Future<void> disconnect(String hostKey) async {}

  @override
  Future<void> disconnectAll() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Wave A: Multi-Host, Workspaces & Remote FS', () {
    test('HostProfile supports optional displayLabel backward-compatibly', () {
      const plain = HostProfile('10.0.0.2', 22, 'dev', 'SHA256:abc');
      expect(plain.displayLabel, '10.0.0.2');
      final labeled = plain.withLabel('MacBook Pro');
      expect(labeled.displayLabel, 'MacBook Pro');
      final roundTrip = HostProfile.fromJson(labeled.toJson());
      expect(roundTrip, labeled);
      expect(roundTrip.displayLabel, 'MacBook Pro');
    });

    test('posixShellQuote safely escapes single quotes and metacharacters', () {
      expect(posixShellQuote("/tmp/a'b; rm -rf /"), "'/tmp/a'\\''b; rm -rf /'");
      expect(RemoteFsService.parentDirectoryOf('/Users/demo/proj'), '/Users/demo');
      expect(RemoteFsService.parentDirectoryOf('/Users'), '/');
      expect(
        RemoteFsService.relativePath('/Users/demo/proj', '/Users/demo/proj/lib/a.dart'),
        'lib/a.dart',
      );
    });

    test('RemoteFsService parses JSON and POSIX TSV directory listings', () {
      final jsonRaw = jsonEncode([
        {'name': 'lib', 'path': '/p/lib', 'dir': true, 'size': 0, 'mtime': 1},
        {
          'name': 'README.md',
          'path': '/p/README.md',
          'dir': false,
          'size': 2048,
          'mtime': 2,
        },
      ]);
      final parsedJson = RemoteFsService.parseDirectoryOutput(jsonRaw, '/p');
      expect(parsedJson.length, 2);
      expect(parsedJson.first.isDirectory, isTrue);
      expect(parsedJson.last.isMarkdown, isTrue);
      expect(parsedJson.last.formattedSize, '2.0 KB');

      const tsv = 'D\t0\tsrc\nF\t512\tlogo.png\n';
      final parsedTsv = RemoteFsService.parseDirectoryOutput(tsv, '/work');
      expect(parsedTsv.length, 2);
      expect(parsedTsv[0].path, '/work/src');
      expect(parsedTsv[1].isImage, isTrue);
    });

    test('WorkspaceController persists workspaces per host and respects pins', () async {
      final conn = ConnectionController();
      final ws = WorkspaceController(connection: conn);
      await ws.load();

      final first = await ws.addOrSelectWorkspace(
        hostKey: 'h1:22/u',
        remotePath: '/srv/alpha/',
        displayName: 'Alpha',
      );
      final second = await ws.addOrSelectWorkspace(
        hostKey: 'h1:22/u',
        remotePath: '/srv/beta',
      );
      await ws.togglePin(first.id);
      await ws.renameWorkspace(second.id, 'Beta App');

      final list = ws.workspacesForHost('h1:22/u');
      expect(list.first.id, first.id); // pinned comes first
      expect(list.last.effectiveTitle, 'Beta App');

      final reloaded = WorkspaceController(connection: conn);
      await reloaded.load();
      expect(reloaded.workspacesForHost('h1:22/u').length, 2);

      await ws.removeWorkspace(first.id);
      expect(ws.workspacesForHost('h1:22/u').length, 1);
      conn.dispose();
    });
  });

  group('Wave B: Integrated SSH PTY Terminal', () {
    test('withTerminalModifiers encodes Ctrl & Alt C0/ESC sequences', () {
      expect(withTerminalModifiers('c', ctrl: true), '\x03');
      expect(withTerminalModifiers('D', ctrl: true), '\x04');
      expect(withTerminalModifiers('x', alt: true), '\x1bx');
      expect(withTerminalModifiers('a', ctrl: true, alt: true), '\x1b\x01');
    });

    test('TerminalModifiers armed resets on consume while locked persists', () {
      final mods = TerminalModifiers();
      mods.tap(TerminalExtraKey.ctrl);
      expect(mods.ctrl, ModifierMode.armed);
      expect(mods.consume(), (ctrl: true, alt: false));
      expect(mods.ctrl, ModifierMode.off);

      mods.lock(TerminalExtraKey.alt);
      expect(mods.consume(), (ctrl: false, alt: true));
      expect(mods.alt, ModifierMode.locked);
      mods.clear();
      expect(mods.any, isFalse);
    });

    test('WorkspaceTerminalController opens, writes, resizes, and closes PTY tabs', () async {
      final mockTransport = _MockPtyTransport();
      final conn = ConnectionController(
        transports: TransportRegistry(transports: {TransportKind.ssh: mockTransport}),
      );
      conn.verifiedHost = const HostProfile('10.0.0.9', 22, 'demo', 'SHA256:xyz');
      conn.setPasswordInMemory('secret');

      final term = WorkspaceTerminalController(connection: conn);
      final tab = await term.ensureTab(scopeKey: 'chat-1', cwd: '/srv/app');
      expect(tab, isNotNull);
      expect(tab!.isConnected, isTrue);
      expect(mockTransport.openedPtys.length, 1);
      expect(mockTransport.openedPtys.first.written.first, contains('/srv/app'));

      final channel = mockTransport.openedPtys.first;
      for(final byte in utf8.encode('中文')) {
        channel._stdout.add(Uint8List.fromList([byte]));
      }
      await Future<void>.delayed(Duration.zero);
      expect(tab.terminal.buffer.getText(),contains('中文'));
      expect(tab.id.length, 24);
      tab.resize(120, 40);
      expect(mockTransport.openedPtys.first.lastCols, 120);
      expect(mockTransport.openedPtys.first.lastRows, 40);

      final restored = WorkspaceTerminalController(connection: conn);
      final resumed = await restored.ensureTab(scopeKey: 'chat-1', cwd: '/');
      expect(resumed!.id, tab.id);
      expect(resumed.cwd, '/srv/app');
      restored.dispose();
      await term.closeTab('chat-1', tab.id);
      expect(mockTransport.openedPtys.first.closed, isTrue);
      expect(term.tabsForScope('chat-1'), isEmpty);

      term.dispose();
      conn.dispose();
    });
  });

  group('Wave C: Session Management, Branching & Archive v5', () {
    test('ArchiveStore reads v3 and writes v5 with pins, folders, and versions', () async {
      final tempDir = await Directory.systemTemp.createTemp('acf_v4_');
      try {
        final store = ArchiveStore(File('${tempDir.path}/history.json'));
        final msg = ChatMessage(false, 'First draft');
        msg.ensureVersionsInitialized();
        msg.body = 'Second draft';
        msg.versions.add(msg.snapshotCurrentVersion());
        msg.activeVersionIndex = 1;

        final conv = ConversationRecord(
          id: 'c1',
          title: 'Refactor auth',
          route: 'r1',
          isPinned: true,
          folderId: 'f1',
          entries: [ChatMessage(true, 'Help refactor'), msg],
        );
        await store.write({
          'version': ArchiveStore.currentVersion,
          'selected': 'c1',
          'chats': {'c1': conv.toJson()},
        });

        final raw = await store.read();
        expect(raw?['version'], 5);
        final restored = ConversationRecord.fromJson(
          'c1',
          (raw!['chats'] as Map<String, dynamic>)['c1'] as Map<String, dynamic>,
        );
        expect(restored.isPinned, isTrue);
        expect(restored.folderId, 'f1');
        expect(restored.entries[1].versionCount, 2);
        restored.entries[1].applyVersion(0);
        expect(restored.entries[1].body, 'First draft');
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('ChatController supports pin, archive undo, search body, folders, and fork', () async {
      final conn = ConnectionController();
      final chat = ChatController(connection: conn);
      const host = HostProfile('10.0.0.2', 22, 'demo', 'SHA256:aaa');
      const agent = AgentProfile('Codex', '/usr/bin/codex', '/proj');

      chat.newConversation(host, agent);
      final c1 = chat.activeConversation!;
      c1.entries.addAll([
        ChatMessage(true, 'How does Tailscale DERP work?'),
        ChatMessage(false, 'DERP relays encrypted WireGuard packets.'),
        ChatMessage(true, 'Show config'),
        ChatMessage(false, 'Here is the JSON config.'),
      ]);
      final folder = await chat.createFolder('Networking');
      chat.moveConversationToFolder(c1.id, folder.id);
      chat.togglePinConversation(c1.id);

      // Search matches message body
      expect(
        chat.filteredConversations(query: 'wireguard').map((c) => c.id),
        contains(c1.id),
      );
      expect(
        chat.filteredConversations(folderId: folder.id).length,
        1,
      );

      // Fork from turn index 1 (first Q&A pair)
      final forkedId = chat.forkConversationFrom(1);
      expect(forkedId, isNotNull);
      expect(chat.conversations[forkedId]!.entries.length, 2);
      expect(c1.entries.length, 4);

      // Archive + Undo restore
      chat.archiveConversation(c1.id);
      expect(chat.sortedConversations.any((c) => c.id == c1.id), isFalse);
      expect(chat.archivedConversations.any((c) => c.id == c1.id), isTrue);
      chat.unarchiveConversation(c1.id);
      expect(chat.sortedConversations.any((c) => c.id == c1.id), isTrue);

      chat.dispose();
      conn.dispose();
    });
  });

  group('Wave D: Stream Repair, Redaction, Export, Adaptive Layout & Alerts', () {
    test('StreamingMarkdownRepair closes trailing bold/code/links/fences cleanly', () {
      expect(repairStreamingMarkdown('Hello **wor'), 'Hello **wor**');
      expect(repairStreamingMarkdown('Run `flutter te'), 'Run `flutter te`');
      expect(
        repairStreamingMarkdown('See [docs](https://exa'),
        'See [docs](https://exa)',
      );
      expect(
        repairStreamingMarkdown('Look ![pic](https://img'),
        'Look ',
      );
      expect(
        repairStreamingMarkdown('```dart\nvoid main() {}'),
        '```dart\nvoid main() {}\n```',
      );
      // Partial fence opener held back until newline
      expect(repairStreamingMarkdown('Intro\n\n```dar'), 'Intro');
    });

    test('SecretRedactor masks keys, tokens, URL credentials, private keys & home paths', () {
      const sample =
          'Using sk-1234567890abcdef and Bearer eyJhbGciOiJIUzI1NiJ9.abc '
          'at https://alice:s3cr3t@example.com in /Users/alice/repo and /home/bob/app\n'
          '-----BEGIN OPENSSH PRIVATE KEY-----\nabc123\n-----END OPENSSH PRIVATE KEY-----';
      final clean = SecretRedactor.redact(sample);
      expect(clean, isNot(contains('sk-1234567890abcdef')));
      expect(clean, isNot(contains('s3cr3t')));
      expect(clean, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(clean, isNot(contains('abc123')));
      expect(clean, contains('~/repo'));
      expect(clean, contains('~/app'));
      expect(clean, contains('[REDACTED PRIVATE KEY]'));
    });

    test('Local export builders respect thinking/tools toggles and redact secrets', () {
      final msg = ChatMessage(
        false,
        'Token is sk-secret1234567890 in /Users/dev/code',
        thinking: 'Checking internal state',
        toolCalls: [
          const ToolCallState(
            id: '1',
            verb: 'read_file',
            summary: '/Users/dev/code/main.dart',
          ),
        ],
      );
      final md = buildRedactedMarkdownExport(
        title: 'Test',
        messages: [msg],
        includeThinking: false,
        includeTools: true,
      );
      expect(md, isNot(contains('Checking internal state')));
      expect(md, contains('read_file'));
      expect(md, isNot(contains('sk-secret1234567890')));
      expect(md, contains('~/code'));

      final html = buildRedactedHtmlExport(title: 'Test', messages: [msg]);
      expect(html, contains('<!DOCTYPE html>'));
      expect(html, isNot(contains('sk-secret1234567890')));
    });

    test('WindowClass & AdaptiveLayoutPlan match phone/landscape/tablet geometry', () {
      expect(WindowClass.of(390, 844), WindowClass.compact);
      // Landscape phone is wide but short -> compact
      expect(WindowClass.of(915, 412), WindowClass.compact);
      expect(WindowClass.of(700, 800), WindowClass.medium);
      expect(WindowClass.of(1024, 768), WindowClass.expanded);

      final tightExpanded = AdaptiveLayoutPlan.compute(
        const Size(960, 768),
        sidebarExpanded: true,
        inspectorOpen: true,
      );
      expect(tightExpanded.leftPane, LeftPaneMode.rail);

      final wideExpanded = AdaptiveLayoutPlan.compute(
        const Size(1280, 800),
        sidebarExpanded: true,
        inspectorOpen: true,
      );
      expect(wideExpanded.leftPane, LeftPaneMode.persistentSidebar);
    });

    test('WorkstationPrefsController dispatches redacted notification only when backgrounded', () async {
      final sent = <(String, String, String)>[];
      final prefs = WorkstationPrefsController(
        dispatchOverride: (title, body, id) async {
          sent.add((title, body, id));
        },
      );
      await prefs.load();

      // Foreground -> no notification
      await prefs.notifyIfBackgrounded(
        title: 'Chat',
        body: 'Done sk-1234567890abcdef',
        conversationId: 'c1',
      );
      expect(sent, isEmpty);

      // Background + enabled -> redacted notification
      prefs.setAppInBackground(true);
      await prefs.notifyIfBackgrounded(
        title: 'Chat',
        body: 'Done sk-1234567890abcdef',
        conversationId: 'c1',
      );
      expect(sent.length, 1);
      expect(sent.first.$2, isNot(contains('sk-1234567890abcdef')));

      // Disabled -> suppressed
      await prefs.setNotificationsEnabled(false);
      await prefs.notifyIfBackgrounded(
        title: 'Chat',
        body: 'Second',
        conversationId: 'c1',
      );
      expect(sent.length, 1);
    });
  });
}
