import 'dart:convert';
import 'dart:io';

import 'package:agent_chat_flutter/core/app_metadata.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:agent_chat_flutter/state/theme_controller.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/ui/settings/pages/network_diagnostics_page.dart';
import 'package:agent_chat_flutter/ui/settings/settings_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('settings hub renders grouped entries and supports custom extension sections', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final registry = SettingsRegistry.standard(
      extraSections: [
        SettingsSectionSpec(
          id: 'extensions',
          titleBuilder: (_) => 'Extensions',
          entries: [
            SettingsEntrySpec(
              id: 'sshKeysPreview',
              icon: Icons.vpn_key_outlined,
              titleBuilder: (_) => 'SSH Keys',
              subtitleBuilder: (_, _, _) => 'Plugin test',
              pageBuilder: (_, _, {initialHost}) => Scaffold(
                appBar: AppBar(title: const Text('SSH Keys Page')),
                body: const Center(child: Text('Custom Extension Content')),
              ),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      AgentChatApp(
        localeController: LocaleController(initialLocale: const Locale('en')),
        settingsRegistry: registry,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chatMore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    expect(find.text('Agents & Hosts'), findsOneWidget);
    expect(find.text('Security & Alerts'), findsOneWidget);
    expect(find.byKey(const Key('settingsEntry_agentHub')), findsOneWidget);
    expect(
      find.byKey(const Key('settingsEntry_hostConnection')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settingsEntry_securityPermissions')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settingsEntry_notificationsLiveActivity')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('App & Data'), 150);
    expect(find.text('App & Data'), findsOneWidget);
    expect(find.byKey(const Key('settingsEntry_general')), findsOneWidget);
    expect(find.byKey(const Key('settingsEntry_dataBackup')), findsOneWidget);
    expect(find.byKey(const Key('settingsEntry_appearance')), findsNothing);
    expect(
      find.byKey(const Key('settingsEntry_shortcutsNotifications')),
      findsNothing,
    );
    expect(find.byKey(const Key('sshVerify')), findsNothing);

    await tester.scrollUntilVisible(find.text('About & Legal'), 200);
    expect(find.text('About & Legal'), findsOneWidget);
    expect(find.byKey(const Key('settingsEntry_helpAbout')), findsOneWidget);

    final extEntry = find.byKey(const Key('settingsEntry_sshKeysPreview'));
    await tester.scrollUntilVisible(extEntry, 200);
    await tester.ensureVisible(extEntry);
    await tester.pumpAndSettle();
    await tester.tap(extEntry);
    await tester.pumpAndSettle();
    expect(find.text('Custom Extension Content'), findsOneWidget);
  });

  test('SettingsRegistry.standard resolves all legacy secondary routes for deep links', () {
    final registry = SettingsRegistry.standard();
    expect(registry.sections.expand((s) => s.entries).length, 7);
    for (final route in SettingsRouteId.values) {
      if (route == SettingsRouteId.home) continue;
      expect(
        registry.findByRoute(route),
        isNotNull,
        reason: 'Missing secondary/primary route resolution for $route',
      );
    }
  });

  testWidgets('AgentHubPage switches between Local and saved hosts inline and links to quota/remote env', (
    tester,
  ) async {
    const hostA = HostProfile(
      '100.64.0.10',
      22,
      'alice',
      'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      TransportKind.ssh,
      'Mac mini',
    );
    const hostB = HostProfile(
      '100.64.0.20',
      22,
      'bob',
      'SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB',
      TransportKind.ssh,
      'Dev Box',
    );
    SharedPreferences.setMockInitialValues({
      'verifiedHosts': [jsonEncode(hostA.toJson()), jsonEncode(hostB.toJson())],
    });
    final connection = ConnectionController();
    final chat = ChatController(connection: connection);
    addTearDown(chat.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      AgentChatApp(
        connectionController: connection,
        chatController: chat,
        localeController: LocaleController(initialLocale: const Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chatMore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settingsEntry_agentHub')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agentHubHostChip_local')), findsOneWidget);
    expect(
      find.byKey(Key('agentHubHostChip_${hostA.hostKey}')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('agentHubHostChip_${hostB.hostKey}')),
      findsOneWidget,
    );

    // Switch inline to Host B without leaving Agent Hub
    await tester.tap(find.byKey(Key('agentHubHostChip_${hostB.hostKey}')));
    await tester.pumpAndSettle();
    expect(find.textContaining('bob@100.64.0.20'), findsOneWidget);

    // Switch inline to Local view
    await tester.tap(find.byKey(const Key('agentHubHostChip_local')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agentHub_localAssistants')), findsOneWidget);
    expect(find.byKey(const Key('agentHub_modelChannels')), findsOneWidget);
    expect(find.byKey(const Key('agentHub_toolHub')), findsOneWidget);
  });

  testWidgets('appearance secondary page switches ThemeMode and persists', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final themeController = ThemeController();
    await tester.pumpWidget(
      AgentChatApp(
        localeController: LocaleController(initialLocale: const Locale('en')),
        themeController: themeController,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chatMore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    final generalEntry = find.byKey(const Key('settingsEntry_general'));
    await tester.scrollUntilVisible(generalEntry, 200);
    await tester.ensureVisible(generalEntry);
    await tester.pumpAndSettle();
    await tester.tap(generalEntry);
    await tester.pumpAndSettle();

    final appearanceEntry = find.byKey(const Key('general_entry_appearance'));
    await tester.ensureVisible(appearanceEntry);
    await tester.pumpAndSettle();
    await tester.tap(appearanceEntry);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('themeOption_dark')));
    await tester.pumpAndSettle();

    expect(themeController.themeMode, ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('themeMode'), 'dark');
  });

  test('storage stats and clearAllConversations respect atomic archive and read-only guard', () async {
    final dir = await Directory.systemTemp.createTemp('settings-storage-unit');
    addTearDown(() async => dir.delete(recursive: true));

    final connection = ConnectionController();
    addTearDown(connection.dispose);
    final host = const HostProfile(
      '100.64.0.99',
      22,
      'alice',
      'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    );
    connection.savedHosts[host.hostKey] = host;

    final file = File('${dir.path}/history.json');
    final archive = ArchiveStore(file);
    final chat = ChatController(connection: connection, archiveStore: archive);
    addTearDown(chat.dispose);

    chat.openForAgent(host, const AgentProfile('Codex', '/bin/codex', '/work'));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final before = await chat.readStorageStats();
    expect(before.conversationCount, 1);
    expect(before.readOnlyProtected, isFalse);

    final cleared = await chat.clearAllConversations();
    expect(cleared, isTrue);
    expect(chat.conversations, isEmpty);
    expect(connection.savedHosts.containsKey(host.hostKey), isTrue);

    final reopened = await ArchiveStore(file).read();
    expect((reopened?['chats'] as Map), isEmpty);

    // Read-only protected archive must never be overwritten.
    archive.preserveExisting();
    final blocked = await chat.clearAllConversations();
    expect(blocked, isFalse);
  });

  testWidgets('data & storage page confirms clearing local conversations in UI', (
    tester,
  ) async {
    const host = HostProfile(
      '100.64.0.99',
      22,
      'alice',
      'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    );
    SharedPreferences.setMockInitialValues({
      'verifiedHosts': [jsonEncode(host.toJson())],
    });
    final connection = ConnectionController();
    final chat = ChatController(connection: connection);
    chat.openForAgent(host, const AgentProfile('Codex', '/bin/codex', '/work'));
    addTearDown(chat.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      AgentChatApp(
        connectionController: connection,
        chatController: chat,
        localeController: LocaleController(initialLocale: const Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chatMore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    final dataBackupEntry = find.byKey(const Key('settingsEntry_dataBackup'));
    await tester.scrollUntilVisible(dataBackupEntry, 300);
    await tester.ensureVisible(dataBackupEntry);
    await tester.pumpAndSettle();
    await tester.tap(dataBackupEntry);
    await tester.pumpAndSettle();

    final storageEntry = find.byKey(const Key('dataBackup_entry_storage'));
    await tester.ensureVisible(storageEntry);
    await tester.pumpAndSettle();
    await tester.tap(storageEntry);
    await tester.pumpAndSettle();

    expect(find.text('Data & Storage'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clearLocalHistory')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(chat.conversations, isEmpty);
    expect(connection.savedHosts.containsKey(host.hostKey), isTrue);
  });

  testWidgets('about page shows version and opens changelog and privacy pages', (
    tester,
  ) async {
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

    final helpAboutEntry = find.byKey(const Key('settingsEntry_helpAbout'));
    await tester.scrollUntilVisible(helpAboutEntry, 250);
    await tester.ensureVisible(helpAboutEntry);
    await tester.pumpAndSettle();
    await tester.tap(helpAboutEntry);
    await tester.pumpAndSettle();

    final aboutEntry = find.byKey(const Key('helpAbout_entry_about'));
    await tester.ensureVisible(aboutEntry);
    await tester.pumpAndSettle();
    await tester.tap(aboutEntry);
    await tester.pumpAndSettle();

    expect(find.textContaining(AppMetadata.fullVersion), findsOneWidget);
    await tester.scrollUntilVisible(find.text(AppMetadata.supportEmail), 200);
    expect(find.text(AppMetadata.supportEmail), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('aboutChangelog')), -200,
    );

    await tester.tap(find.byKey(const Key('aboutChangelog')));
    await tester.pumpAndSettle();
    expect(find.text('Release notes'), findsOneWidget);
    expect(find.text('v0.3.0 (3)'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('aboutPrivacy')));
    await tester.pumpAndSettle();
    expect(find.text('Privacy & security'), findsOneWidget);
    expect(find.text('Memory-only credentials'), findsOneWidget);
  });

  test('sanitized diagnostics never expose credentials, fingerprints, or hostnames', () {
    final connection = ConnectionController();
    addTearDown(connection.dispose);
    connection.setPasswordInMemory('super-secret-password');
    connection.verifiedHost = const HostProfile(
      '100.64.0.28',
      22,
      'private-user',
      'SHA256:ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ',
    );
    connection.phase = 'online';

    final text = buildSanitizedDiagnostics(
      connection: connection,
      platformName: 'android',
    );
    expect(text, contains('version=${AppMetadata.fullVersion}'));
    expect(text, contains('transport=ssh'));
    expect(text, contains('phase=online'));
    expect(text, isNot(contains('super-secret-password')));
    expect(text, isNot(contains('100.64.0.28')));
    expect(text, isNot(contains('private-user')));
    expect(text, isNot(contains('SHA256:')));
  });
}
