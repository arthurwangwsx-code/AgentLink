import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/remote_session_scanner.dart';
import 'package:agent_chat_flutter/core/errors.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/remote/remote_agent_inventory_service.dart';
import 'package:agent_chat_flutter/remote/remote_git_service.dart';
import 'package:agent_chat_flutter/state/command_policy_engine.dart';
import 'package:agent_chat_flutter/state/prompt_templates_controller.dart';
import 'package:agent_chat_flutter/state/pull_request_service.dart';
import 'package:agent_chat_flutter/state/voice_controller.dart';
import 'package:agent_chat_flutter/storage/encrypted_backup.dart';
import 'package:agent_chat_flutter/transport/http_ws/gateway_transport.dart';
import 'package:agent_chat_flutter/transport/ssh/endpoint_racer.dart';
import 'package:agent_chat_flutter/transport/ssh/key_generator.dart';
import 'package:agent_chat_flutter/transport/ssh/local_forwarder.dart';
import 'package:agent_chat_flutter/ui/chat/dock/task_timeline_dock.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EchoTunnelStream implements TunnelStream {
  final _ctrl = StreamController<Uint8List>();
  bool closed = false;

  @override
  Stream<Uint8List> get stream => _ctrl.stream;

  @override
  void write(Uint8List data) {
    if (!closed) {
      _ctrl.add(Uint8List.fromList(utf8.encode('echo:${utf8.decode(data)}')));
    }
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _ctrl.close();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 1: EndpointRacer & CommandPolicyEngine', () {
    test('EndpointRacer returns fastest endpoint and disposes slower winner', () async {
      final disposed = <String>[];
      final endpoints = const [
        HostEndpoint(host: '192.168.1.9', port: 22, label: 'LAN'),
        HostEndpoint(host: '100.64.0.9', port: 22, label: 'Tailscale'),
      ];

      final res = await EndpointRacer.race<String>(
        endpoints: endpoints,
        stagger: const Duration(milliseconds: 10),
        open: (ep, _) async {
          if (ep.host.startsWith('192.')) {
            await Future<void>.delayed(const Duration(milliseconds: 120));
            return 'slow-lan';
          }
          await Future<void>.delayed(const Duration(milliseconds: 15));
          return 'fast-tailscale';
        },
        dispose: disposed.add,
      );

      expect(res.connection, 'fast-tailscale');
      expect(res.endpoint.host, '100.64.0.9');
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(disposed, contains('slow-lan'));
    });

    test('EndpointRacer falls back when first endpoint fails and throws if all fail', () async {
      final endpoints = const [
        HostEndpoint(host: '192.168.1.9', port: 22),
        HostEndpoint(host: '100.64.0.9', port: 22),
      ];

      final res = await EndpointRacer.race<String>(
        endpoints: endpoints,
        stagger: const Duration(milliseconds: 5),
        open: (ep, _) async {
          if (ep.host.startsWith('192.')) throw const SocketException('down');
          return 'ok';
        },
        dispose: (_) {},
      );
      expect(res.connection, 'ok');

      await expectLater(
        EndpointRacer.race<String>(
          endpoints: endpoints,
          stagger: const Duration(milliseconds: 5),
          open: (_, _) async => throw const SocketException('down'),
          dispose: (_) {},
        ),
        throwsA(isA<LinkIssue>()),
      );
    });

    test('CommandPolicyEngine hard guardrails cannot be bypassed by auto-approve', () {
      final engine = CommandPolicyEngine();

      final rmRoot = engine.evaluate(
        'rm -rf /',
        strictDeny: false,
        chatAutoApprove: true,
      );
      expect(rmRoot.action, CommandRuleAction.deny);
      expect(rmRoot.source, 'guardrail');

      final forcePush = engine.evaluate(
        'git push origin main --force',
        strictDeny: false,
        chatAutoApprove: true,
      );
      expect(forcePush.action, CommandRuleAction.ask);
      expect(forcePush.source, 'guardrail');

      final sudoCmd = engine.evaluate(
        'sudo systemctl restart ssh',
        strictDeny: false,
        chatAutoApprove: true,
      );
      expect(sudoCmd.action, CommandRuleAction.ask);
      expect(sudoCmd.source, 'guardrail');
    });

    test('CommandPolicyEngine read-only allowlist rejects shell chaining & redacts audit', () async {
      final engine = CommandPolicyEngine();
      await engine.setAutoAllowReadOnly(true);

      final safe = engine.evaluate(
        'git status',
        strictDeny: false,
        chatAutoApprove: false,
      );
      expect(safe.action, CommandRuleAction.allow);
      expect(safe.source, 'readonly');

      final chained = engine.evaluate(
        'git status && echo pwned',
        strictDeny: false,
        chatAutoApprove: false,
      );
      expect(chained.action, CommandRuleAction.ask);

      final fixture = 'sk-${List.filled(24, "x").join()}';
      await engine.recordAudit(
        command: 'curl -H "Authorization: Bearer $fixture" https://example.com',
        decision: CommandRuleAction.allow,
        source: 'user',
      );
      expect(engine.auditLog, hasLength(1));
      expect(engine.auditLog.first.commandSummary, isNot(contains(fixture)));
    });
  });

  group('Phase 2: Ed25519 KeyGen, LocalPortForwarder, Gateway SSE & Remote Scanner', () {
    test('SshKeyGenerator.generateEd25519 produces PEM accepted by dartssh2', () async {
      final pair = await SshKeyGenerator.generateEd25519(comment: 'test@phone');
      expect(pair.privateKeyOpenSshPem, contains('BEGIN OPENSSH PRIVATE KEY'));
      expect(pair.publicKeyAuthorizedLine, startsWith('ssh-ed25519 '));
      expect(pair.publicKeyAuthorizedLine, endsWith(' test@phone'));
      expect(pair.installOneLiner, contains('authorized_keys'));

      final parsed = SSHKeyPair.fromPem(pair.privateKeyOpenSshPem);
      expect(parsed, hasLength(1));
      expect(parsed.first.type, 'ssh-ed25519');
    });

    test('LocalPortForwarder tunnels loopback TCP bytes and closes cleanly', () async {
      final tunnels = <_EchoTunnelStream>[];
      final forwarder = await LocalPortForwarder.bind(
        remotePort: 3000,
        openRemote: () async {
          final t = _EchoTunnelStream();
          tunnels.add(t);
          return t;
        },
      );
      try {
        expect(forwarder.localPort, greaterThan(0));
        final client = await Socket.connect(
          InternetAddress.loopbackIPv4,
          forwarder.localPort,
        );
        final replyCompleter = Completer<String>();
        client.listen((chunk) {
          if (!replyCompleter.isCompleted) {
            replyCompleter.complete(utf8.decode(chunk));
          }
        });
        client.add(utf8.encode('ping'));
        final reply = await replyCompleter.future.timeout(
          const Duration(seconds: 3),
        );
        expect(reply, 'echo:ping');
        await client.close();
      } finally {
        await forwarder.close();
      }
      expect(forwarder.isClosed, isTrue);
      expect(tunnels.first.closed, isTrue);
    });

    test('DirectGatewayClient parses OpenAI and Anthropic SSE deltas', () {
      final openAi = DirectGatewayClient.parseSseEventLine(
        'data: {"choices":[{"delta":{"content":"Hello","reasoning_content":"Step 1"}}]}',
        protocol: GatewayProtocol.openAiChat,
      );
      expect(openAi.text, 'Hello');
      expect(openAi.thinking, 'Step 1');

      final anthropicText = DirectGatewayClient.parseSseEventLine(
        'data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"World"}}',
        protocol: GatewayProtocol.anthropicMessages,
      );
      expect(anthropicText.text, 'World');
      expect(anthropicText.thinking, isEmpty);

      final anthropicThink = DirectGatewayClient.parseSseEventLine(
        'data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"Analyzing"}}',
        protocol: GatewayProtocol.anthropicMessages,
      );
      expect(anthropicThink.thinking, 'Analyzing');

      final done = DirectGatewayClient.parseSseEventLine(
        'data: [DONE]',
        protocol: GatewayProtocol.openAiChat,
      );
      expect(done.text, isEmpty);
    });

    test('RemoteSessionScanner parses Codex and Claude session entries', () {
      const jsonOut =
          '[{"id":"s1","proto":"codex_jsonl","title":"Fix build","cwd":"/work/app","ts":1700000000000,"src":"Codex"},'
          '{"id":"s2","proto":"claude_stream_json","title":"Refactor API","cwd":"/work/api","ts":1700000005000,"src":"Claude Code"}]';
      final sessions = RemoteSessionScanner.parseScannerOutput(jsonOut);
      expect(sessions, hasLength(2));
      expect(sessions[0].protocol, BackendProtocol.codexJsonl);
      expect(sessions[1].protocol, BackendProtocol.claudeStreamJson);
      expect(sessions[1].cwd, '/work/api');
    });
  });

  group('Phase 3 & 4: Task Timeline, Prompt Templates, Git, PR & Inventory', () {
    test('extractTaskStepsFromMarkdown parses statuses and renders TaskTimelineBar', () {
      const md = '''
Plan:
- [x] Inspect codebase
- [~] Implement endpoint racer
- [ ] Run tests
- [!] Verify physical device
''';
      final steps = extractTaskStepsFromMarkdown(md);
      expect(steps, hasLength(4));
      expect(steps[0].status, TaskStepStatus.done);
      expect(steps[1].status, TaskStepStatus.inProgress);
      expect(steps[2].status, TaskStepStatus.pending);
      expect(steps[3].status, TaskStepStatus.blocked);
    });

    testWidgets('TaskTimelineBar displays active step and progress ratio', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TaskTimelineBar(
              steps: const [
                TaskStepItem(title: 'Step 1', status: TaskStepStatus.done),
                TaskStepItem(title: 'Step 2', status: TaskStepStatus.inProgress),
              ],
              onTap: () => tapped = true,
            ),
          ),
        ),
      );
      expect(find.text('Step 2'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('taskTimelineBar')));
      expect(tapped, isTrue);
    });

    test('PromptTemplate expands workspace and selection placeholders', () {
      const tpl = PromptTemplate(
        id: 't1',
        slashName: 'review',
        title: 'Review',
        body: 'Check {workspace} focusing on {selection}.',
      );
      expect(
        tpl.expand(workspace: '/repo/app', selection: 'auth.dart'),
        'Check /repo/app focusing on auth.dart.',
      );
    });

    test('RemoteGitService parses git status output and GitHub slugs', () {
      const raw = '''
## feature/v1...origin/feature/v1
 M lib/main.dart
?? test/v1_workstation_test.dart
__REMOTE__git@github.com:octo-org/agent-chat.git
''';
      final st = RemoteGitService.parseGitStatusOutput(raw);
      expect(st.isGitRepo, isTrue);
      expect(st.branch, 'feature/v1');
      expect(st.files, hasLength(2));
      expect(st.files[0].path, 'lib/main.dart');
      expect(st.files[1].isUntracked, isTrue);

      final sshSlug = RemoteGitService.parseGitHubSlug(st.remoteUrl);
      expect(sshSlug?.owner, 'octo-org');
      expect(sshSlug?.repo, 'agent-chat');

      final httpsSlug = RemoteGitService.parseGitHubSlug(
        'https://github.com/octo-org/agent-chat',
      );
      expect(httpsSlug?.owner, 'octo-org');
      expect(httpsSlug?.repo, 'agent-chat');

      expect(
        RemoteGitService.parseGitStatusOutput('__NOT_GIT__').isGitRepo,
        isFalse,
      );
    });

    test('PullRequestService parses GitHub check runs', () {
      const checksJson = '''
{
  "check_runs": [
    {"name": "analyze", "conclusion": "success"},
    {"name": "lint", "conclusion": "skipped"},
    {"name": "unit-tests", "conclusion": "failure"}
  ]
}
''';
      final res = PullRequestService.parseCheckRunsJson(checksJson);
      expect(res.total, 3);
      expect(res.passed, 2);
      expect(res.failing, ['unit-tests']);
    });

    test('RemoteAgentInventoryService parses MCP, skills, commands, versions', () {
      const jsonOut =
          '{"mcps":["github","filesystem"],"skills":["ispec"],"commands":["deploy"],"versions":{"codex":"0.9.1","claude":"1.2.3"}}';
      final inv = RemoteAgentInventoryService.parseInventoryJson(jsonOut);
      expect(inv.mcpServers, ['github', 'filesystem']);
      expect(inv.skills, ['ispec']);
      expect(inv.workflowCommands, ['deploy']);
      expect(inv.cliVersions['codex'], '0.9.1');
    });
  });

  group('Phase 5: VoiceCleaner & EncryptedBackupCodec', () {
    test('VoiceController.cleanTextForSpeech strips code fences, URLs, and markdown', () {
      const md = '''
### Summary
Check [docs](https://example.com/a) and run:
```dart
void main() {}
```
**Done!**
''';
      final cleaned = VoiceController.cleanTextForSpeech(md);
      expect(cleaned, isNot(contains('void main')));
      expect(cleaned, isNot(contains('https://')));
      expect(cleaned, contains('Summary'));
      expect(cleaned, contains('Done!'));
    });

    test('EncryptedBackupCodec round-trips payload and rejects wrong passphrase', () async {
      final payload = {
        'version': 1,
        'hosts': [
          {'host': '100.64.0.1', 'user': 'demo', 'port': 22},
        ],
        'conversations': [
          {'id': 'c1', 'title': 'Demo'},
        ],
      };
      final encrypted = await EncryptedBackupCodec.encrypt(
        payload: payload,
        passphrase: 'correct-horse-battery',
      );
      expect(encrypted, contains('"magic":"ACFBAK"'));
      expect(encrypted, isNot(contains('100.64.0.1')));

      final restored = await EncryptedBackupCodec.decrypt(
        rawArchive: encrypted,
        passphrase: 'correct-horse-battery',
      );
      expect((restored['hosts'] as List).first['host'], '100.64.0.1');
      expect((restored['conversations'] as List).first['title'], 'Demo');

      await expectLater(
        EncryptedBackupCodec.decrypt(
          rawArchive: encrypted,
          passphrase: 'wrong-passphrase',
        ),
        throwsA(anything),
      );
    });
  });
}
