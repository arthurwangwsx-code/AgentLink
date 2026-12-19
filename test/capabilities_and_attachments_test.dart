import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_chat_flutter/attachments/image_processor.dart';
import 'package:agent_chat_flutter/attachments/image_sniffer.dart';
import 'package:agent_chat_flutter/backends/acp_adapter.dart';
import 'package:agent_chat_flutter/backends/claude_code_adapter.dart';
import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/backends/remote_file_staging.dart';
import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/stream_events.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/transport/ssh/ssh_connection_pool.dart';
import 'package:agent_chat_flutter/ui/chat/blocks/diff_viewer_page.dart';
import 'package:agent_chat_flutter/ui/chat/blocks/interactive_cards.dart';
import 'package:agent_chat_flutter/ui/chat/blocks/tool_rows.dart';
import 'package:agent_chat_flutter/ui/chat/reply_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

class _PipeChannel implements TransportChannel {
  final _stdout = StreamController<Uint8List>();
  final _stderr = StreamController<Uint8List>();
  final _done = Completer<void>();
  final List<String> lines = [];
  final BytesBuilder rawWritten = BytesBuilder(copy: false);
  final void Function(String line, _PipeChannel self)? onLine;
  final void Function(_PipeChannel self)? onStdinClosed;
  final int? code;
  final _buf = StringBuffer();
  bool closed = false;

  _PipeChannel({this.onLine, this.onStdinClosed, this.code = 0});

  @override
  Stream<Uint8List> get stdout => _stdout.stream;
  @override
  Stream<Uint8List> get stderr => _stderr.stream;
  @override
  Future<void> get done => _done.future;
  @override
  int? get exitCode => code;

  void emit(String text) {
    if (!closed && !_stdout.isClosed) {
      _stdout.add(Uint8List.fromList(utf8.encode(text)));
    }
  }

  @override
  void write(Uint8List data) {
    rawWritten.add(data);
    _buf.write(utf8.decode(data, allowMalformed: true));
    final raw = _buf.toString();
    final parts = raw.split('\n');
    _buf.clear();
    _buf.write(parts.removeLast());
    for (final line in parts) {
      lines.add(line);
      onLine?.call(line, this);
    }
  }

  @override
  Future<void> closeStdin() async {
    onStdinClosed?.call(this);
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _stdout.close();
    await _stderr.close();
    if (!_done.isCompleted) _done.complete();
  }
}

class _TestTransport implements ChatTransport {
  final List<String> commands = [];
  final _PipeChannel Function(String command) onOpen;
  final _lost = StreamController<String>.broadcast();

  _TestTransport(this.onOpen);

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
  ) async {
    commands.add(command);
    return onOpen(command);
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

class _FailingPingClient implements ManagedSshClient {
  final _done = Completer<void>();
  bool _closed = false;
  int pingAttempts = 0;

  @override
  bool get isClosed => _closed;
  @override
  Future<void> get done => _done.future;
  @override
  Future<TransportChannel> execute(String command, Duration timeout) async =>
      _PipeChannel();
  @override
  Future<void> ping(Duration timeout) async {
    pingAttempts++;
    throw TimeoutException('ping timed out');
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (!_done.isCompleted) _done.complete();
  }
}

Widget _localizedWrap(Widget child) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: Scaffold(body: child),
);

void main() {
  final host = HostProfile(
    '100.64.0.10',
    22,
    'tester',
    'SHA256:${List.filled(43, 'D').join()}',
  );
  const cred = AuthCredential.password('pw');

  test('ACP configOptions expose models/thought_level, switch dynamically, and send native image blocks', () async {
    late _PipeChannel ch;
    final transport = _TestTransport((_) {
      ch = _PipeChannel(
        onLine: (line, self) {
          final msg = jsonDecode(line) as Map<String, dynamic>;
          final method = msg['method'];
          if (method == 'initialize') {
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {
                  'protocolVersion': 1,
                  'agentCapabilities': {
                    'promptCapabilities': {'image': true},
                  },
                },
              })}\n',
            );
          } else if (method == 'session/new') {
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {
                  'sessionId': 'acp-1',
                  'configOptions': [
                    {
                      'id': 'model',
                      'category': 'model',
                      'type': 'select',
                      'currentValue': 'gemini-pro',
                      'options': [
                        {'value': 'gemini-pro', 'name': 'Gemini Pro'},
                        {'value': 'gemini-flash', 'name': 'Gemini Flash'},
                      ],
                    },
                    {
                      'id': 'thought',
                      'category': 'thought_level',
                      'type': 'select',
                      'currentValue': 'medium',
                      'options': [
                        {'value': 'low', 'name': 'Low'},
                        {'value': 'medium', 'name': 'Medium'},
                        {'value': 'high', 'name': 'High'},
                      ],
                    },
                  ],
                },
              })}\n',
            );
          } else if (method == 'session/set_config_option') {
            final params = msg['params'] as Map<String, dynamic>;
            final nextModel = params['configId'] == 'model'
                ? params['value']
                : 'gemini-pro';
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {
                  'configOptions': [
                    {
                      'id': 'model',
                      'category': 'model',
                      'type': 'select',
                      'currentValue': nextModel,
                      'options': [
                        {'value': 'gemini-pro', 'name': 'Gemini Pro'},
                        {'value': 'gemini-flash', 'name': 'Gemini Flash'},
                      ],
                    },
                    {
                      'id': 'thought',
                      'category': 'thought_level',
                      'type': 'select',
                      'currentValue': 'high',
                      'options': [
                        {'value': 'low', 'name': 'Low'},
                        {'value': 'high', 'name': 'High'},
                      ],
                    },
                  ],
                },
              })}\n',
            );
          } else if (method == 'session/prompt') {
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'stopReason': 'end_turn'},
              })}\n',
            );
          }
        },
      );
      return ch;
    });

    final session = await const AcpAdapter().open(
      transport: transport,
      host: host,
      credential: cred,
      agent: const AgentProfile('Antigravity', '/bin/agy', '/work'),
    );

    expect(session.capabilities.images.supported, isTrue);
    expect(session.capabilities.models.map((m) => m.id), [
      'gemini-pro',
      'gemini-flash',
    ]);
    expect(session.capabilities.currentEffortId, 'medium');

    final updated = await session.setModel('gemini-flash');
    expect(updated.currentModelId, 'gemini-flash');
    expect(updated.efforts.map((e) => e.id), ['low', 'high']);

    await session.sendTurn(
      AgentTurnInput(
        text: 'Describe image',
        inlineImages: [
          PreparedImage(
            name: 'pic.png',
            mimeType: 'image/png',
            bytes: Uint8List.fromList([1, 2, 3]),
            width: 10,
            height: 10,
          ),
        ],
      ),
    );
    expect(
      ch.lines.any(
        (l) =>
            l.contains('"type":"image"') &&
            l.contains('"mimeType":"image/png"'),
      ),
      isTrue,
    );
    await session.close();
  });

  test('CodexAdapter uses app-server model/list + inline data URLs and falls back to exec when unavailable', () async {
    late _PipeChannel ch;
    final transport = _TestTransport((cmd) {
      ch = _PipeChannel(
        onLine: (line, self) {
          final msg = jsonDecode(line) as Map<String, dynamic>;
          final m = msg['method'];
          if (m == 'initialize') {
            self.emit(
              '${jsonEncode({'jsonrpc': '2.0', 'id': msg['id'], 'result': {}})}\n',
            );
          } else if (m == 'model/list') {
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {
                  'data': [
                    {
                      'id': 'gpt-5-codex',
                      'displayName': 'GPT-5 Codex',
                      'isDefault': true,
                      'defaultReasoningEffort': 'medium',
                      'supportedReasoningEfforts': [
                        {'reasoningEffort': 'low'},
                        {'reasoningEffort': 'medium'},
                        {'reasoningEffort': 'high'},
                      ],
                    },
                  ],
                },
              })}\n',
            );
          } else if (m == 'thread/start') {
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'threadId': 'thr_app1'},
              })}\n',
            );
          } else if (m == 'turn/start') {
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'id': msg['id'],
                'result': {'turnId': 't1'},
              })}\n',
            );
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'method': 'item/agentMessage/delta',
                'params': {'delta': 'OK'},
              })}\n',
            );
            self.emit(
              '${jsonEncode({
                'jsonrpc': '2.0',
                'method': 'turn/completed',
                'params': {'status': 'end_turn'},
              })}\n',
            );
          }
        },
      );
      return ch;
    });

    final session = await const CodexAdapter(preferAppServer: true).open(
      transport: transport,
      host: host,
      credential: cred,
      agent: const AgentProfile(
        'Codex',
        '/bin/codex',
        '/work',
        [],
        BackendProtocol.codexJsonl,
      ),
    );
    expect(session, isA<CodexAppServerSession>());
    expect(session.capabilities.models.single.id, 'gpt-5-codex');
    expect(session.capabilities.activeEfforts.map((e) => e.id), [
      'low',
      'medium',
      'high',
    ]);

    final buf = StringBuffer();
    await session.sendTurn(
      AgentTurnInput(
        text: 'Check',
        inlineImages: [
          PreparedImage(
            name: 'a.png',
            mimeType: 'image/png',
            bytes: Uint8List.fromList([9, 8, 7]),
            width: 8,
            height: 8,
          ),
        ],
      ),
      onDelta: buf.write,
    );
    expect(buf.toString(), 'OK');
    expect(ch.lines.any((l) => l.contains('data:image/png;base64,')), isTrue);
    await session.close();

    // Fallback when app-server fails immediately.
    final fallbackTransport = _TestTransport((cmd) {
      final p = _PipeChannel();
      if (cmd.contains('app-server')) {
        unawaited(p.close());
      }
      return p;
    });
    final fallback = await const CodexAdapter(preferAppServer: true).open(
      transport: fallbackTransport,
      host: host,
      credential: cred,
      agent: const AgentProfile(
        'Codex',
        '/bin/codex',
        '/work',
        [],
        BackendProtocol.codexJsonl,
      ),
    );
    expect(fallback, isA<CodexSession>());
    await fallback.close();
  });

  test('ClaudeCodeAdapter sends stream-json image blocks with --model and --effort', () async {
    late _PipeChannel ch;
    final transport = _TestTransport((cmd) {
      ch = _PipeChannel(
        onStdinClosed: (self) {
          self.emit(
            '{"type":"system","session_id":"c-1","model":"claude-sonnet"}\n',
          );
          self.emit('{"type":"result","result":"Seen image"}\n');
          unawaited(self.close());
        },
      );
      return ch;
    });

    final session = await const ClaudeCodeAdapter().open(
      transport: transport,
      host: host,
      credential: cred,
      agent: const AgentProfile(
        'Claude',
        '/bin/claude',
        '/work',
        [],
        BackendProtocol.claudeStreamJson,
      ),
      defaults: const BackendDefaults(modelId: 'claude-opus', effortId: 'high'),
    );

    final out = StringBuffer();
    await session.sendTurn(
      AgentTurnInput(
        text: 'Inspect',
        inlineImages: [
          PreparedImage(
            name: 'x.jpg',
            mimeType: 'image/jpeg',
            bytes: Uint8List.fromList([1, 2, 3]),
            width: 10,
            height: 10,
          ),
        ],
      ),
      onDelta: out.write,
    );
    expect(out.toString(), 'Seen image');
    expect(
      transport.commands.single,
      contains("'--input-format' 'stream-json'"),
    );
    expect(transport.commands.single, contains("'--model' 'claude-opus'"));
    expect(transport.commands.single, contains("'--effort' 'high'"));
    expect(ch.lines.single, contains('"media_type":"image/jpeg"'));
    await session.close();
  });

  test('ImageSniffer rejects spoofed extensions and ImageProcessor resizes real images in Isolate', () async {
    expect(
      sniffImageMimeType(Uint8List.fromList(utf8.encode('not-a-png'))),
      isNull,
    );
    final rawImg = img.Image(width: 900, height: 600);
    img.fill(rawImg, color: img.ColorRgb8(40, 120, 220));
    final pngBytes = Uint8List.fromList(img.encodePng(rawImg));
    expect(sniffImageMimeType(pngBytes), 'image/png');

    final prepared = await ImageProcessor.prepareImages(
      [(name: 'photo.png', bytes: pngBytes, localPath: null)],
      const ImageCapabilities(
        supported: true,
        maxImageBytes: 256 * 1024,
        maxMessageImageBytes: 512 * 1024,
        maxDimension: 600,
      ),
    );
    expect(prepared.single.width, lessThanOrEqualTo(600));
    expect(prepared.single.bytes.length, lessThanOrEqualTo(256 * 1024));

    await expectLater(
      ImageProcessor.prepareImages([
        (
          name: 'fake.png',
          bytes: Uint8List.fromList([0, 1, 2]),
          localPath: null,
        ),
      ], const ImageCapabilities(supported: true)),
      throwsA(predicate<LinkIssue>((e) => e.stage == 'invalidImage')),
    );
  });

  test('RemoteFileStaging sanitizes traversal names and uploads chunks without SFTP', () async {
    expect(sanitizeLeafFileName('../../etc/passwd'), 'passwd');
    expect(sanitizeLeafFileName('..'), 'attachment.bin');

    late _PipeChannel ch;
    final transport = _TestTransport((cmd) {
      ch = _PipeChannel(
        onStdinClosed: (self) {
          self.emit('/work/.agent-chat/uploads/report.txt\n');
          unawaited(self.close());
        },
      );
      return ch;
    });

    final staged = await const RemoteFileStaging().stageBytes(
      transport: transport,
      host: host,
      credential: cred,
      cwd: '/work',
      fileName: '../secret/report.txt',
      bytes: Uint8List.fromList(utf8.encode('hello world')),
    );
    expect(staged.name, 'report.txt');
    expect(staged.remotePath, '/work/.agent-chat/uploads/report.txt');
    expect(utf8.decode(ch.rawWritten.takeBytes()), 'hello world');

    final parsed = splitAttachedFileLines(
      'Please read this\n\nAttached file: /work/.agent-chat/uploads/report.txt',
    );
    expect(parsed.cleanText, 'Please read this');
    expect(parsed.paths, ['/work/.agent-chat/uploads/report.txt']);
  });

  test('RemoteFileStaging rejects traversal, nested paths and unconfirmed exit codes', () async {
    const valid = '/work/.agent-chat/uploads/report.txt';
    for (final (path, code) in <(String, int?)>[
      ('/work/.agent-chat/uploads/../report.txt', 0),
      ('/work/.agent-chat/uploads/folder/report.txt', 0),
      ('/work/.agent-chat/uploads/', 0),
      ('/work-sibling/.agent-chat/uploads/report.txt', 0),
      (valid, 1),
      (valid, null),
    ]) {
      late _PipeChannel channel;
      final t = _TestTransport(
        (_) => channel = _PipeChannel(
          code: code,
          onStdinClosed: (self) {
            self.emit('$path\n');
            unawaited(self.close());
          },
        ),
      );
      await expectLater(
        const RemoteFileStaging().stageBytes(
          transport: t,
          host: host,
          credential: cred,
          cwd: '/work',
          fileName: 'report.txt',
          bytes: Uint8List(3),
        ),
        throwsA(isA<LinkIssue>().having((e) => e.stage, 'stage', 'fileUpload')),
      );
      expect(channel.closed, isTrue);
    }
  });

  test('RemoteFileStaging normalizes workspace slash and preserves a chunked payload', () async {
    late _PipeChannel channel;
    final t = _TestTransport(
      (_) => channel = _PipeChannel(
        onStdinClosed: (self) {
          self.emit('/work/.agent-chat/uploads/report-2.txt\n');
          unawaited(self.close());
        },
      ),
    );
    final bytes = Uint8List.fromList(List.generate(70000, (i) => i % 251));
    final staged = await const RemoteFileStaging().stageBytes(
      transport: t,
      host: host,
      credential: cred,
      cwd: '/work/',
      fileName: 'report.txt',
      bytes: bytes,
      isImage: true,
      localCachePath: '/tmp/fixture',
    );
    expect(staged.remotePath, '/work/.agent-chat/uploads/report-2.txt');
    expect(staged.sizeBytes, bytes.length);
    expect(staged.isImage, isTrue);
    expect(staged.localCachePath, '/tmp/fixture');
    expect(channel.rawWritten.takeBytes(), bytes);
  });

  test('SshConnectionPool active ping evicts connection after 2 consecutive misses', () async {
    late _FailingPingClient client;
    final pool = SshConnectionPool(
      connector: (_, _, _, _) async {
        client = _FailingPingClient();
        return client;
      },
      enableActivePingTimer: false,
    );
    addTearDown(pool.dispose);

    final lost = <String>[];
    final sub = pool.onConnectionLost.listen(lost.add);
    addTearDown(sub.cancel);

    await pool.acquire(host, cred);
    expect(pool.activeConnectionCount, 1);

    await pool.probeAllNow(limit: const Duration(milliseconds: 50));
    expect(pool.activeConnectionCount, 1);
    expect(lost, isEmpty);

    await pool.probeAllNow(limit: const Duration(milliseconds: 50));
    await Future<void>.delayed(Duration.zero);
    expect(pool.activeConnectionCount, 0);
    expect(lost, [host.hostKey]);
    expect(client.pingAttempts, 2);
  });

  test('splitMarkdownChunks isolates long text outside fenced code blocks', () {
    final para = List.filled(1200, 'a').join();
    final doc = '$para\n\n```dart\nfinal x = 1;\n\nfinal y = 2;\n```\n\n$para';
    final chunks = splitMarkdownChunks(doc, targetChars: 1000);
    expect(chunks.length, greaterThanOrEqualTo(2));
    // Fenced code block must remain intact in a single chunk.
    expect(
      chunks.any(
        (c) => c.contains('```dart') && c.contains('final y = 2;\n```'),
      ),
      isTrue,
    );
  });

  testWidgets(
    'TurnProcessSection folds completed steps, groups 3+ tools, and ApprovalCard/ChangeCard work',
    (tester) async {
      PermissionDecision? decision;
      await tester.pumpWidget(
        _localizedWrap(
          ListView(
            children: [
              const TurnProcessSection(
                thinking: 'Checking architecture\nSecond line',
                toolCalls: [
                  ToolCallState(
                    id: '1',
                    verb: 'Read',
                    summary: 'a.dart',
                    status: ToolCallStatus.completed,
                  ),
                  ToolCallState(
                    id: '2',
                    verb: 'Read',
                    summary: 'b.dart',
                    status: ToolCallStatus.completed,
                  ),
                  ToolCallState(
                    id: '3',
                    verb: 'Edit',
                    summary: 'c.dart',
                    status: ToolCallStatus.completed,
                  ),
                ],
                streaming: false,
              ),
              ApprovalCard(
                request: const PendingPermission(
                  requestId: 'r1',
                  title: 'Run tests?',
                  commandOrPath: 'flutter test',
                ),
                onDecision: (d) => decision = d,
              ),
              const ChangeCard(
                diffs: [
                  FileDiffSummary(
                    path: 'lib/main.dart',
                    addedLines: 4,
                    removedLines: 1,
                    unifiedDiff: '@@ -1 +1 @@\n-old\n+new',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('turnProcessToggle')), findsOneWidget);
      await tester.tap(find.byKey(const Key('turnProcessToggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('toolGroupRow')), findsOneWidget);

      await tester.tap(find.byKey(const Key('permAllowOnce')));
      expect(decision, PermissionDecision.allowOnce);

      await tester.tap(find.byKey(const Key('changeCard')));
      await tester.pumpAndSettle();
      expect(find.text('Changes'), findsOneWidget);
    },
  );

  testWidgets(
    'PermissionPolicyPage inside Settings Hub toggles strict read-only and persists',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        AgentChatApp(
          localeController: LocaleController(initialLocale: const Locale('en')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chatMore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settingsHeaderAction')));
      await tester.pumpAndSettle();
      final policy = find.byKey(const Key('settingsEntry_securityPermissions'));
      await tester.ensureVisible(policy);
      await tester.pumpAndSettle();
      await tester.tap(policy);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('permPolicy_strict_deny')));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('permissionPolicy'), 'strict_deny');
    },
  );
}
