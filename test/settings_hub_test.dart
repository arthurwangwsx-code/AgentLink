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

    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    expect(find.text('Connections & Agents'), findsOneWidget);
    expect(find.text('Preferences'), findsOneWidget);
    expect(find.byKey(const Key('sshVerify')), findsNothing);

    await tester.scrollUntilVisible(find.text('About & Legal'), 200);
    expect(find.text('About & Legal'), findsOneWidget);

    final extEntry = find.byKey(const Key('settingsEntry_sshKeysPreview'));
    await tester.scrollUntilVisible(extEntry, 200);
    await tester.ensureVisible(extEntry);
    await tester.pumpAndSettle();
    await tester.tap(extEntry);
    await tester.pumpAndSettle();
    expect(find.text('Custom Extension Content'), findsOneWidget);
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

    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    final appearanceEntry = find.byKey(const Key('settingsEntry_appearance'));
    await tester.scrollUntilVisible(appearanceEntry, 200);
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
      '192.0.2.186',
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
      '192.0.2.186',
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

    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    final storageEntry = find.byKey(const Key('settingsEntry_dataStorage'));
    await tester.scrollUntilVisible(storageEntry, 300);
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

    await tester.tap(find.byKey(const Key('settingsHeaderAction')));
    await tester.pumpAndSettle();

    final aboutEntry = find.byKey(const Key('settingsEntry_about'));
    await tester.scrollUntilVisible(aboutEntry, 250);
    await tester.ensureVisible(aboutEntry);
    await tester.pumpAndSettle();
    await tester.tap(aboutEntry);
    await tester.pumpAndSettle();

    expect(find.textContaining(AppMetadata.fullVersion), findsOneWidget);
    expect(find.text('Support & compliance'), findsNothing);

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
      '192.0.2.214',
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
    expect(text, isNot(contains('192.0.2.214')));
    expect(text, isNot(contains('private-user')));
    expect(text, isNot(contains('SHA256:')));
  });
}
