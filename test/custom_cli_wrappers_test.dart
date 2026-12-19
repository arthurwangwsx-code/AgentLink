import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/acp_adapter.dart';
import 'package:agent_chat_flutter/backends/claude_code_adapter.dart';
import 'package:agent_chat_flutter/backends/codex_adapter.dart';
import 'package:agent_chat_flutter/backends/discovery_registry.dart';
import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/core/shell_quote.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/connection_metrics.dart';
import 'package:agent_chat_flutter/domain/custom_agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/transport/chat_transport.dart';
import 'package:agent_chat_flutter/ui/settings/pages/custom_agents_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubChannel implements TransportChannel {
  final _stdout = StreamController<Uint8List>();
  final _stderr = StreamController<Uint8List>();
  final _done = Completer<void>();
  final void Function(String line, _StubChannel self)? onLine;
  final void Function(_StubChannel self)? onStdinClosed;
  final _buf = StringBuffer();
  bool closed = false;

  _StubChannel({this.onLine, this.onStdinClosed});

  @override
  Stream<Uint8List> get stdout => _stdout.stream;
  @override
  Stream<Uint8List> get stderr => _stderr.stream;
  @override
  Future<void> get done => _done.future;
  @override
  int? get exitCode => 0;

  void emitStdout(String text) {
    if (!closed && !_stdout.isClosed) {
      _stdout.add(Uint8List.fromList(utf8.encode(text)));
    }
  }

  void finish() {
    unawaited(close());
  }

  @override
  void write(Uint8List data) {
    _buf.write(utf8.decode(data));
    final parts = _buf.toString().split('\n');
    _buf
      ..clear()
      ..write(parts.removeLast());
    for (final line in parts) {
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

class _CapturingTransport implements ChatTransport {
  final List<String> commands = [];
  final _StubChannel Function(String command) handler;
  final _lost = StreamController<String>.broadcast();

  _CapturingTransport(this.handler);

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
    rttMs: 10,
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
    return handler(command);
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
  const host = HostProfile(
    '100.64.0.28',
    22,
    'demo',
    'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    TransportKind.ssh,
    'Mac Studio',
    SshAuthMethod.password,
    true,
    '/Users/demo/work',
    '/opt/custom/bin',
    {'HOST_FLAG': '1'},
  );
  const cred = AuthCredential.password('pw');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Safe Bare CLI Commands & Arg Normalization', () {
    test('buildAgentExecCommand accepts bare wrapper names & injects PATH + envVars while rejecting unsafe inputs', () {
      final bareCmd = buildAgentExecCommand(
        cwd: '/Users/demo/work',
        executable: 'codex2',
        args: const ['app-server'],
        extraPath: '/opt/custom/bin',
        envVars: const {'CODEX_HOME': '/Users/demo/.codex-demo'},
      );
      expect(bareCmd, contains(r'$HOME/.local/bin'));
      expect(bareCmd, contains("export PATH='/opt/custom/bin':\"\$PATH\""));
      expect(
        bareCmd,
        contains("export CODEX_HOME='/Users/demo/.codex-demo'"),
      );
      expect(
        bareCmd,
        endsWith("cd '/Users/demo/work' && exec 'codex2' 'app-server'"),
      );

      // Rejects relative paths with slashes and shell injection attempts.
      for (final bad in ['../codex2', 'bin/codex2', 'codex2;rm', 'codex 2']) {
        expect(
          () => buildAgentExecCommand(
            cwd: '/Users/demo/work',
            executable: bad,
            args: const [],
          ),
          throwsA(isA<LinkIssue>()),
        );
      }
    });

    test('normalizeProtocolArgs strips redundant adapter-managed flags but keeps custom wrapper flags', () {
      expect(
        normalizeProtocolArgs(BackendProtocol.codexJsonl, const [
          'exec',
          '--json',
          '--skip-git-repo-check',
          '-',
        ]),
        isEmpty,
      );
      expect(
        normalizeProtocolArgs(BackendProtocol.codexJsonl, const [
          '--profile',
          'account2',
          'exec',
          '--json',
        ]),
        const ['--profile', 'account2'],
      );
      expect(
        normalizeProtocolArgs(BackendProtocol.claudeStreamJson, const [
          '-p',
          '--output-format',
          'stream-json',
          '--verbose',
          '--model',
          'sonnet',
        ]),
        const ['--model', 'sonnet'],
      );
    });

    test('CustomAgentConfig.toAgentProfile preserves envVars, configId, and normalized args', () {
      const cfg = CustomAgentConfig(
        id: 'ca_codex2',
        hostKey: '100.64.0.28:22/demo',
        title: 'Codex 2',
        protocol: BackendProtocol.codexJsonl,
        commandLine: 'codex2 exec --json',
        cwd: '/Users/demo/work',
        envVars: {'CODEX_HOME': '/Users/demo/.codex-demo'},
      );
      final profile = cfg.toAgentProfile();
      expect(profile.executable, 'codex2');
      expect(profile.args, isEmpty);
      expect(profile.envVars, {'CODEX_HOME': '/Users/demo/.codex-demo'});
      expect(profile.configId, 'ca_codex2');
      expect(() => profile.validatePaths(), returnsNormally);
    });
  });

  group('Adapters with Custom CLI Wrappers & Env Isolation', () {
    test('CodexAdapter launches codex2 app-server without duplicating exec --json and injects env', () async {
      final transport = _CapturingTransport((cmd) {
        return _StubChannel(
          onLine: (line, self) {
            final msg = jsonDecode(line) as Map<String, dynamic>;
            final method = msg['method'];
            if (method == 'initialize') {
              self.emitStdout(
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': msg['id'],
                  'result': {'codexHome': '/Users/demo/.codex-demo'},
                })}\n',
              );
            } else if (method == 'model/list') {
              self.emitStdout(
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': msg['id'],
                  'result': {'data': []},
                })}\n',
              );
            } else if (method == 'thread/start') {
              self.emitStdout(
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': msg['id'],
                  'result': {'threadId': 'thr_c2'},
                })}\n',
              );
            }
          },
        );
      });

      final agent = const AgentProfile(
        'Codex 2',
        'codex2',
        '/Users/demo/work',
        ['exec', '--json'],
        BackendProtocol.codexJsonl,
        {'CODEX_HOME': '/Users/demo/.codex-demo'},
        'ca_c2',
      );
      final session = await const CodexAdapter(
        preferAppServer: true,
      ).open(transport: transport, host: host, credential: cred, agent: agent);
      expect(session.remoteSessionId, 'thr_c2');
      expect(transport.commands, hasLength(1));
      final launched = transport.commands.first;
      expect(launched, contains("exec 'codex2' 'app-server'"));
      expect(launched, isNot(contains("'exec' '--json' 'app-server'")));
      expect(
        launched,
        contains("export CODEX_HOME='/Users/demo/.codex-demo'"),
      );
      expect(launched, contains("export HOST_FLAG='1'"));
      await session.close();
    });

    test('ClaudeCodeAdapter and AcpAdapter inject host + agent envVars and support bare wrapper CLIs', () async {
      final claudeTransport = _CapturingTransport((cmd) {
        return _StubChannel(
          onStdinClosed: (self) {
            self.emitStdout('{"type":"system","session_id":"cld_acc2"}\n');
            self.emitStdout(
              '{"type":"assistant","message":{"content":[{"type":"text","text":"OK2"}]}}\n',
            );
            self.finish();
          },
        );
      });
      final claudeSession = await const ClaudeCodeAdapter().open(
        transport: claudeTransport,
        host: host,
        credential: cred,
        agent: const AgentProfile(
          'Claude 2',
          'claude2',
          '/Users/demo/work',
          ['-p', '--output-format', 'stream-json', '--verbose'],
          BackendProtocol.claudeStreamJson,
          {'CLAUDE_CONFIG_DIR': '/Users/demo/.claude-2'},
        ),
      );
      final out = StringBuffer();
      await claudeSession.send('ping', out.write);
      expect(out.toString(), 'OK2');
      expect(
        claudeTransport.commands.first,
        contains("export CLAUDE_CONFIG_DIR='/Users/demo/.claude-2'"),
      );
      expect(
        claudeTransport.commands.first,
        contains(
          "exec 'claude2' '-p' '--output-format' 'stream-json' '--verbose'",
        ),
      );
      await claudeSession.close();

      final acpTransport = _CapturingTransport((cmd) {
        return _StubChannel(
          onLine: (line, self) {
            final msg = jsonDecode(line) as Map<String, dynamic>;
            if (msg['method'] == 'initialize') {
              self.emitStdout(
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': msg['id'],
                  'result': {'protocolVersion': 1},
                })}\n',
              );
            } else if (msg['method'] == 'session/new') {
              self.emitStdout(
                '${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': msg['id'],
                  'result': {'sessionId': 'acp_2'},
                })}\n',
              );
            }
          },
        );
      });
      final acpSession = await const AcpAdapter().open(
        transport: acpTransport,
        host: host,
        credential: cred,
        agent: const AgentProfile(
          'AGY 2',
          'agy2',
          '/Users/demo/work',
          ['acp'],
          BackendProtocol.acp,
          {'AGY_PROFILE': 'work'},
        ),
      );
      expect(
        acpTransport.commands.first,
        contains("export AGY_PROFILE='work'"),
      );
      expect(acpTransport.commands.first, contains("exec 'agy2' 'acp'"));
      await acpSession.close();
    });

    test('AcpAdapter supports DSH session/resume and parses nested model/effort configOptions', () async {
      final methods = <String>[];
      final dshTransport = _CapturingTransport((cmd) {
        return _StubChannel(
          onLine: (line, self) {
            final msg = jsonDecode(line) as Map<String, dynamic>;
            final method = msg['method']?.toString() ?? '';
            methods.add(method);
            if (method == 'initialize') {
              self.emitStdout(
                '${jsonEncode({'jsonrpc': '2.0', 'id': msg['id'], 'result': {'protocolVersion': 1, 'agentCapabilities': {'promptCapabilities': {'image': false}, 'sessionCapabilities': {'resume': {}}}}})}\n',
              );
            } else if (method == 'session/resume') {
              self.emitStdout(
                '${jsonEncode({'jsonrpc': '2.0', 'id': msg['id'], 'result': {'configOptions': [{'id': 'model', 'category': 'model', 'type': 'select', 'currentValue': '["deepseek-official","deepseek-v4-flash"]', 'options': [{'group': 'deepseek-official', 'name': 'DeepSeek API', 'options': [{'value': '["deepseek-official","deepseek-v4-flash"]', 'name': 'deepseek-v4-flash'}]}]}, {'id': 'reasoning_effort', 'category': 'thought_level', 'type': 'select', 'currentValue': 'high', 'options': [{'value': 'low', 'name': 'Low'}, {'value': 'high', 'name': 'High'}]}]}})}\n',
              );
            }
          },
        );
      });

      final session = await const AcpAdapter().open(
        transport: dshTransport,
        host: host,
        credential: cred,
        agent: const AgentProfile(
          'DSH',
          '/Users/demo/.local/bin/dsh',
          '/Users/demo/work',
          ['acp'],
          BackendProtocol.acp,
        ),
        resumeSessionId: 'dsh-sess-77',
      );
      expect(methods, ['initialize', 'session/resume']);
      expect(session.remoteSessionId, 'dsh-sess-77');
      expect(session.capabilities.models.single.label, 'deepseek-v4-flash');
      expect(session.capabilities.currentEffortId, 'high');
      expect(session.capabilities.images.supported, isFalse);
      await session.close();
    });
  });

  group('Discovery & Multi-Account Isolation', () {
    test('parseDiscovery recognizes DSH and numbered wrappers like codex2, dsh2, and claude2 without false positives', () {
      final parsed = parseDiscovery(
        'home\t/Users/demo\n'
        'DSH\t/Users/demo/.local/bin/dsh\tacp\n'
        'DSH#2\t/Users/demo/.local/bin/dsh2\tacp\n'
        'Codex\t/Users/demo/.local/bin/codex\tcodex_jsonl\n'
        'Codex#2\t/Users/demo/.local/bin/codex2\tcodex_jsonl\n'
        'ClaudeCode#2\t/Users/demo/.local/bin/claude2\tclaude_stream_json\n'
        'Unknown#2\t/Users/demo/.local/bin/unknown2\tacp\n',
      );
      expect(parsed.map((a) => (a.title, a.executable, a.protocol)), [
        ('DSH', '/Users/demo/.local/bin/dsh', BackendProtocol.acp),
        ('DSH 2', '/Users/demo/.local/bin/dsh2', BackendProtocol.acp),
        ('Codex', '/Users/demo/.local/bin/codex', BackendProtocol.codexJsonl),
        ('Codex 2', '/Users/demo/.local/bin/codex2', BackendProtocol.codexJsonl),
        (
          'Claude Code 2',
          '/Users/demo/.local/bin/claude2',
          BackendProtocol.claudeStreamJson,
        ),
      ]);
    });

    test('Live local discovery script finds /Users/demo/.local/bin/codex2 and /Users/demo/.local/bin/dsh when installed', () async {
      final hasCodex2 = File('/Users/demo/.local/bin/codex2').existsSync();
      final hasDsh = File('/Users/demo/.local/bin/dsh').existsSync();
      if (!hasCodex2 && !hasDsh) return;
      final res = await Process.run('/bin/sh', ['-c', discoverCommand]);
      expect(res.exitCode, 0);
      final discovered = parseDiscovery(res.stdout.toString());
      if (hasCodex2) {
        expect(
          discovered.any(
            (a) =>
                a.title == 'Codex 2' &&
                a.executable == '/Users/demo/.local/bin/codex2' &&
                a.protocol == BackendProtocol.codexJsonl,
          ),
          isTrue,
        );
      }
      if (hasDsh) {
        expect(
          discovered.any(
            (a) =>
                a.title == 'DSH' &&
                a.executable == '/Users/demo/.local/bin/dsh' &&
                a.protocol == BackendProtocol.acp &&
                a.args.length == 1 &&
                a.args.first == 'acp',
          ),
          isTrue,
        );
      }
    });

    test('Multi-account routes keep account identity without archiving environment values', () {
      const acc1 = AgentProfile(
        'Codex Account 1',
        '/Users/demo/.local/bin/codex',
        '/Users/demo/work',
        [],
        BackendProtocol.codexJsonl,
        {'CODEX_HOME': '/Users/demo/.codex'},
        'ca_acc1',
      );
      const acc2 = AgentProfile(
        'Codex Account 2',
        '/Users/demo/.local/bin/codex',
        '/Users/demo/work',
        [],
        BackendProtocol.codexJsonl,
        {'CODEX_HOME': '/Users/demo/.codex-demo'},
        'ca_acc2',
      );
      expect(
        ConnectionController.backendIdFor(acc1),
        isNot(ConnectionController.backendIdFor(acc2)),
      );

      final conn = ConnectionController();
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);
      expect(chat.routeKey(host, acc1), isNot(chat.routeKey(host, acc2)));

      chat.openForAgent(host, acc2);
      final rec = chat.activeConversation!;
      final restored = ConversationRecord.fromJson(rec.id, rec.toJson());
      expect(rec.toJson().containsKey('agentEnvVars'), isFalse);
      expect(rec.route, isNot(contains('/Users/demo/.codex-demo')));
      expect(restored.agentEnvVars, isEmpty);
      expect(restored.requiresAgentEnvironment, isTrue);
      expect(restored.agentConfigId, 'ca_acc2');

      conn.candidates.addAll([acc1, acc2]);
      expect(
        conn.resolveBestAutoConnectAgent(
          preferredExecutable: acc2.executable,
          preferredCwd: acc2.cwd,
          preferredConfigId: 'ca_acc2',
        ),
        same(acc2),
      );
      conn.candidates.remove(acc2);
      expect(
        conn.resolveBestAutoConnectAgent(
          preferredExecutable: acc2.executable,
          preferredCwd: acc2.cwd,
          preferredConfigId: 'ca_acc2',
        ),
        isNull,
      );
    });

    testWidgets(
      'CustomAgentsPage creates a bare codex2 wrapper with envVars and launches cleanly',
      (tester) async {
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        conn.verifiedHost = host;

        AgentProfile? opened;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CustomAgentsPage(
              connection: conn,
              onOpenAgent: (a) => opened = a,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('addCustomAgentButton')));
        await tester.pumpAndSettle();

        // Tap built-in "Codex 2" preset chip.
        await tester.tap(find.text('Codex 2'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('customAgentEnv')),
          'CODEX_HOME=/Users/demo/.codex-demo',
        );
        final saveConnect = find.byKey(const Key('saveAndConnectAgentButton'));
        await tester.ensureVisible(saveConnect);
        await tester.pumpAndSettle();
        await tester.tap(saveConnect);
        await tester.pumpAndSettle();

        expect(opened, isNotNull);
        expect(opened!.title, 'Codex 2');
        expect(opened!.executable, 'codex2');
        expect(opened!.protocol, BackendProtocol.codexJsonl);
        expect(opened!.args, isEmpty);
        expect(opened!.envVars, {'CODEX_HOME': '/Users/demo/.codex-demo'});
      },
    );
  });
}
