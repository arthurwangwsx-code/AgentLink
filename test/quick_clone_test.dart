import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/custom_agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/ui/settings/pages/agents_backends_page.dart';
import 'package:agent_chat_flutter/ui/settings/pages/custom_agents_page.dart';
import 'package:agent_chat_flutter/ui/settings/pages/host_connection_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemSecureBackend implements SecureKeyValueBackend {
  final Map<String, String> map = {};

  @override
  Future<String?> read(String key) async => map[key];

  @override
  Future<void> write(String key, String value) async => map[key] = value;

  @override
  Future<void> delete(String key) async => map.remove(key);
}

void main() {
  const host = HostProfile(
    '100.64.0.28',
    22,
    'demo',
    'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    TransportKind.ssh,
    'Mac Mini',
    SshAuthMethod.password,
    true,
    '/Users/demo/work',
  );
  const codex = AgentProfile(
    'Codex',
    '/usr/local/bin/codex',
    '/Users/demo/work',
    ['exec', '--json'],
    BackendProtocol.codexJsonl,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Quick Clone Model Helpers', () {
    test('CustomAgentConfig.cloneFromAgent builds fresh sibling config from discovered Agent', () {
      final cloned = CustomAgentConfig.cloneFromAgent(
        hostKey: host.hostKey,
        source: codex,
        suffix: '副本',
        newId: 'ca_clone_1',
      );
      expect(cloned.id, 'ca_clone_1');
      expect(cloned.hostKey, host.hostKey);
      expect(cloned.title, 'Codex (副本)');
      expect(cloned.protocol, BackendProtocol.codexJsonl);
      expect(cloned.commandLine, '/usr/local/bin/codex exec --json');
      expect(cloned.cwd, '/Users/demo/work');
    });

    test('CustomAgentConfig.cloneAsNew generates distinct id and deep-copies envVars', () {
      const original = CustomAgentConfig(
        id: 'ca_orig',
        hostKey: 'demo@100.64.0.28:22',
        title: 'Hermes',
        protocol: BackendProtocol.acp,
        commandLine: 'hermes acp',
        cwd: '/repo/a',
        envVars: {'FOO': 'bar'},
      );
      final copy = original.cloneAsNew(suffix: 'Copy', newId: 'ca_copy');
      expect(copy.id, isNot(original.id));
      expect(copy.title, 'Hermes (Copy)');
      expect(copy.commandLine, 'hermes acp');
      expect(copy.cwd, '/repo/a');
      expect(copy.envVars, {'FOO': 'bar'});
    });
  });

  group('Quick Clone Host & Clone-and-Create Agent UI Flows', () {
    testWidgets(
      'HostConnectionPage clones saved host config but not credentials',
      (tester) async {
        final backend = _MemSecureBackend();
        final creds = SecureCredentialsStore(backend: backend);
        await creds.save(host.hostKey, const AuthCredential.password('pw-123'));

        final conn = ConnectionController(secureCredentials: creds);
        addTearDown(conn.dispose);
        await conn.prefs.saveHosts([host]);
        await conn.loadHosts();

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HostConnectionPage(
              connection: conn,
              chatRunning: false,
              onOpenAgent: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('cloneHost_${host.hostKey}')));
        await tester.pumpAndSettle();

        expect(find.text('Mac Mini (副本)'), findsOneWidget);
        expect(find.textContaining('已复制主机配置到表单'), findsOneWidget);
        expect(
          tester
              .widgetList<EditableText>(find.byType(EditableText))
              .any((field) => field.controller.text == 'pw-123'),
          isFalse,
        );
      },
    );

    testWidgets(
      'AgentsBackendsPage clones discovered Agent and opens immediately via Save & connect',
      (tester) async {
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        conn.verifiedHost = host;
        conn.candidates.add(codex);

        AgentProfile? openedAgent;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AgentsBackendsPage(
              connection: conn,
              chatRunning: false,
              onOpenAgent: (a) => openedAgent = a,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap quick clone button on Codex row.
        await tester.tap(
          find.byKey(const Key('cloneAgent_Codex_/usr/local/bin/codex')),
        );
        await tester.pumpAndSettle();

        expect(find.text('复制并创建 Agent'), findsOneWidget);
        expect(find.text('Codex (副本)'), findsOneWidget);

        // Update directory and tap Save & connect!
        await tester.enterText(
          find.byKey(const Key('customAgentCwd')),
          '/Users/demo/backend',
        );
        final saveConnectBtn = find.byKey(
          const Key('saveAndConnectAgentButton'),
        );
        await tester.ensureVisible(saveConnectBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveConnectBtn);
        await tester.pumpAndSettle();

        final savedCustom = conn.customAgentsForHost(host.hostKey);
        expect(savedCustom, hasLength(1));
        expect(savedCustom.first.title, 'Codex (副本)');
        expect(savedCustom.first.cwd, '/Users/demo/backend');
        expect(openedAgent?.title, 'Codex (副本)');
        expect(openedAgent?.cwd, '/Users/demo/backend');
      },
    );

    testWidgets(
      'CustomAgentsPage clones an existing custom Agent into a sibling entry',
      (tester) async {
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        conn.verifiedHost = host;
        await conn.saveCustomAgent(
          CustomAgentConfig(
            id: 'ca_hermes',
            hostKey: host.hostKey,
            title: 'Hermes',
            protocol: BackendProtocol.acp,
            commandLine: '/usr/local/bin/hermes acp',
            cwd: '/Users/demo/work',
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CustomAgentsPage(connection: conn, onOpenAgent: (_) {}),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('cloneCustomAgent_ca_hermes')));
        await tester.pumpAndSettle();
        expect(find.text('Hermes (副本)'), findsOneWidget);

        final saveBtn = find.byKey(const Key('saveCustomAgentButton'));
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(conn.customAgentsForHost(host.hostKey), hasLength(2));
      },
    );
  });
}
