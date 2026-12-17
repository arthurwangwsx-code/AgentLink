import 'package:agent_chat_flutter/backends/remote_env_prefix.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/custom_agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/ui/chat/render/ansi_text.dart';
import 'package:agent_chat_flutter/ui/chat/widgets/agent_handoff_sheet.dart';
import 'package:agent_chat_flutter/ui/chat/widgets/context_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemorySecureBackend implements SecureKeyValueBackend {
  final Map<String, String> store = {};

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> write(String key, String value) async => store[key] = value;

  @override
  Future<void> delete(String key) async => store.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Wave 1: SSH Auth Keys, Secure Credentials & Remote Env Prefix', () {
    test('HostProfile preserves authMethod, rememberCredentials, defaultCwd, extraPath & envVars', () {
      const host = HostProfile(
        '192.0.2.214',
        22,
        'ai',
        'SHA256:abc',
        TransportKind.ssh,
        'MacBook',
        SshAuthMethod.privateKey,
        true,
        '/home/demo/work',
        '/opt/homebrew/bin:/home/demo/.local/bin',
        {'NODE_ENV': 'development', 'OPENAI_BASE_URL': 'https://api.example'},
      );
      final restored = HostProfile.fromJson(host.toJson());
      expect(restored, host);
      expect(restored.authMethod, SshAuthMethod.privateKey);
      expect(restored.rememberCredentials, isTrue);
      expect(restored.defaultCwd, '/home/demo/work');
      expect(restored.envVars['NODE_ENV'], 'development');
    });

    test('SecureCredentialsStore saves, reads, and deletes password & privateKey credentials', () async {
      final backend = _InMemorySecureBackend();
      final store = SecureCredentialsStore(backend: backend);

      await store.save(
        'h1:22/u',
        const AuthCredential.privateKey(
          '-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----',
          passphrase: 'pass',
        ),
      );
      final readKey = await store.read('h1:22/u');
      expect(readKey, isNotNull);
      expect(readKey!.method, SshAuthMethod.privateKey);
      expect(readKey.privateKeyPem, contains('OPENSSH PRIVATE KEY'));
      expect(readKey.passphrase, 'pass');

      await store.delete('h1:22/u');
      expect(await store.read('h1:22/u'), isNull);
    });

    test('RemoteEnvPrefix validates variable names and strictly POSIX-quotes values', () {
      final parsed = parseEnvVarsBlock(
        '# comment\nGOOD_VAR=hello world\nBAD-NAME=nope\nQUOTED=a\'b;rm -rf /\n',
      );
      expect(parsed.keys, containsAll(['GOOD_VAR', 'QUOTED']));
      expect(parsed.containsKey('BAD-NAME'), isFalse);

      final prefix = buildRemoteEnvPrefix(
        extraPath: '/opt/homebrew/bin',
        envVars: parsed,
      );
      expect(prefix, contains(r'export PATH=' "'/opt/homebrew/bin'" r':"$PATH"'));
      expect(prefix, contains("export QUOTED='a'\\''b;rm -rf /'"));
      expect(prefix, isNot(contains('BAD-NAME')));
    });
  });

  group('Wave 2: Custom Agent Profiles & Per-Agent Default Policy', () {
    test('splitCommandLine and joinCommandLine handle quotes and spaces accurately', () {
      final parts = splitCommandLine('goose acp --model "claude sonnet" -v');
      expect(parts, ['goose', 'acp', '--model', 'claude sonnet', '-v']);
      expect(joinCommandLine(parts), 'goose acp --model "claude sonnet" -v');
    });

    test('CustomAgentConfig converts cleanly to AgentProfile and persists via ConnectionController', () async {
      final backend = _InMemorySecureBackend();
      final conn = ConnectionController(
        secureCredentials: SecureCredentialsStore(backend: backend),
      );
      const host = HostProfile('10.0.0.1', 22, 'dev', 'SHA256:xyz');
      conn.verifiedHost = host;

      const cfg = CustomAgentConfig(
        id: 'ca_1',
        hostKey: '10.0.0.1:22/dev',
        title: 'Goose ACP',
        protocol: BackendProtocol.acp,
        commandLine: '/usr/local/bin/goose acp --fast',
        cwd: '/srv/repo',
      );
      await conn.saveCustomAgent(cfg);
      expect(conn.customAgentsForHost(host.hostKey).length, 1);
      expect(
        conn.candidates.any(
          (a) => a.executable == '/usr/local/bin/goose' && a.args.contains('--fast'),
        ),
        isTrue,
      );

      // Pinned default policy prevents temporary switches from mutating defaults.
      const bid = 'acp:/usr/local/bin/goose';
      await conn.saveBackendConfig(
        host.hostKey,
        bid,
        const AgentBackendConfig(defaultPolicy: DefaultModelPolicy.pinnedDefault),
      );
      expect(
        conn.backendConfigFor(host.hostKey, bid).defaultPolicy,
        DefaultModelPolicy.pinnedDefault,
      );

      conn.dispose();
    });
  });

  group('Wave 3: Cross-Agent Handoff, ContextRing & Telemetry', () {
    test('buildAgentHandoffSummary summarizes goal, requests, tools, diffs and redacts secrets', () {
      final conv = ConversationRecord(
        id: 'c1',
        title: 'Fix auth token sk-1234567890abcdef',
        route: 'r1',
        cwd: '/Users/alice/app',
        entries: [
          ChatMessage(true, 'Please fix login in /Users/alice/app/auth.dart'),
          ChatMessage(
            false,
            'Updated token validation.',
            toolCalls: const [
              ToolCallState(
                id: 't1',
                verb: 'edit_file',
                summary: 'lib/auth.dart',
                status: ToolCallStatus.completed,
              ),
            ],
            diffs: const [
              FileDiffSummary(
                path: 'lib/auth.dart',
                addedLines: 12,
                removedLines: 4,
                unifiedDiff: '+fix',
              ),
            ],
          ),
        ],
      );

      final summary = buildAgentHandoffSummary(conv, sourceAgentName: 'Codex');
      expect(summary, contains('Codex'));
      expect(summary, isNot(contains('sk-1234567890abcdef')));
      expect(summary, contains('~/app/auth.dart'));
      expect(summary, contains('edit_file'));
      expect(summary, contains('lib/auth.dart'));
    });

    test('TokenUsageSnapshot & contextUsageTone compute accurate fractions and thresholds', () {
      const snap = TokenUsageSnapshot(
        inputTokens: 80000,
        outputTokens: 2000,
        cachedTokens: 25000,
        contextUsed: 180000,
        contextWindow: 200000,
      );
      expect(snap.contextFraction, closeTo(0.9, 0.001));
      expect(TokenUsageSnapshot.formatCount(180000), '180.0K');
      expect(TokenUsageSnapshot.formatCount(1500000), '1.5M');

      final scheme = ColorScheme.fromSeed(seedColor: Colors.blue);
      expect(contextUsageTone(scheme, 0.5), scheme.primary);
      expect(contextUsageTone(scheme, 0.75), Colors.amber.shade700);
      expect(contextUsageTone(scheme, 0.92), scheme.error);
    });

    test('ChatController handoffToAgent opens target agent conversation in same CWD', () {
      final conn = ConnectionController();
      final chat = ChatController(connection: conn);
      const host = HostProfile('10.0.0.2', 22, 'ai', 'SHA256:aaa');
      const codex = AgentProfile('Codex', '/usr/bin/codex', '/srv/project');
      const claude = AgentProfile(
        'Claude Code',
        '/usr/bin/claude',
        '/home/ai',
        [],
        BackendProtocol.claudeStreamJson,
      );

      chat.newConversation(host, codex);
      final draft = chat.handoffToAgent(host, claude, 'Handoff summary');
      expect(draft, 'Handoff summary');
      expect(chat.activeConversation?.cwd, '/srv/project');
      expect(chat.activeConversation?.protocol, BackendProtocol.claudeStreamJson);
      expect(chat.activeConversation?.draft, 'Handoff summary');

      chat.dispose();
      conn.dispose();
    });
  });

  group('Wave 4: ANSI Text Renderer & Answered Question Receipts', () {
    test('AnsiText parses SGR colors/bold and strips unknown CSI codes cleanly', () {
      const raw = '\x1B[1;32mPASS\x1B[0m \x1B[2Ktest ok \x1B[31mFAIL\x1B[0m';
      expect(AnsiText.strip(raw), 'PASS test ok FAIL');
      final span = AnsiText.parse(
        raw,
        baseStyle: const TextStyle(color: Colors.black),
        brightness: Brightness.light,
      );
      expect(span.children, isNotNull);
      expect(span.children!.length, greaterThanOrEqualTo(3));
      expect((span.children!.first as TextSpan).text, 'PASS');
      expect((span.children!.first as TextSpan).style?.fontWeight, FontWeight.w700);
    });

    test('ChatController answerQuestion records read-only AnsweredQuestionRecord receipt', () async {
      final conn = ConnectionController();
      final chat = ChatController(connection: conn);
      const host = HostProfile('10.0.0.2', 22, 'ai', 'SHA256:aaa');
      const agent = AgentProfile('Codex', '/usr/bin/codex', '/srv/project');

      chat.newConversation(host, agent);
      chat.activeConversation!.entries.addAll([
        ChatMessage(true, 'Deploy?'),
        ChatMessage(false, 'Which environment?'),
      ]);
      chat.pendingQuestion = const PendingQuestion(
        requestId: 'q1',
        prompt: 'Target environment?',
        options: [
          QuestionChoice(id: '1', label: 'Staging'),
          QuestionChoice(id: '2', label: 'Prod'),
        ],
      );

      await chat.answerQuestion(['Staging']);
      expect(chat.pendingQuestion, isNull);
      expect(chat.entries.last.answeredQuestions.length, 1);
      expect(chat.entries.last.answeredQuestions.first.answers, ['Staging']);

      chat.dispose();
      conn.dispose();
    });
  });
}
