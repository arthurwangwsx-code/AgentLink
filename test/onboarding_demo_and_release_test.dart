import 'package:flutter/services.dart';
import 'dart:io';

import 'package:agent_chat_flutter/demo/demo_sandbox.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:agent_chat_flutter/storage/archive_store.dart';
import 'package:agent_chat_flutter/ui/onboarding/quick_start_guide_page.dart';
import 'package:agent_chat_flutter/ui/settings/pages/about_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryArchiveStore extends ArchiveStore {
  _InMemoryArchiveStore() : super(File('/dev/null'));

  @override
  Future<Map<String, dynamic>?> read() async => null;

  @override
  Future<void> write(Map<String, dynamic> data) async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Offline Interactive Demo Sandbox', () {
    test(
      'enterDemoMode seeds multi-host sandbox, streams rich replies, and exitDemoMode cleans up without persisting',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('acf_demo_test');
        addTearDown(() async => tmpDir.delete(recursive: true));
        final archiveFile = File('${tmpDir.path}/history.json');

        final conn = ConnectionController();
        addTearDown(conn.dispose);
        final chat = ChatController(
          connection: conn,
          archiveStore: ArchiveStore(archiveFile),
        );
        addTearDown(chat.dispose);

        chat.enterDemoMode(stepDelay: Duration.zero);
        expect(conn.isDemoMode, isTrue);
        expect(conn.connectedHostCount, 2);
        expect(conn.savedHosts.containsKey(DemoSandbox.demoHostMac.hostKey), isTrue);
        expect(conn.savedHosts.containsKey(DemoSandbox.demoHostGpu.hostKey), isTrue);
        expect(chat.conversations.length, 2);
        expect(chat.isActiveConversationOnline, isTrue);

        // Send a message in Demo Mode -> streams text, thinking, tools & diff.
        await chat.sendMessage('Review lib/main.dart');
        final reply = chat.entries.last;
        expect(reply.isUser, isFalse);
        expect(reply.body, contains('Demo Mac Studio'));
        expect(reply.body, contains('Review lib/main.dart'));
        expect(reply.thinking, isNotEmpty);
        expect(reply.toolCalls, isNotEmpty);
        expect(reply.diffs, isNotEmpty);

        // Model switching works live inside Demo Mode.
        await conn.setModel('claude-4-5-sonnet');
        expect(conn.currentCapabilities.currentModelId, 'claude-4-5-sonnet');

        // Persisting during demo mode never writes demo chats to disk.
        chat.persistNow();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final persisted = await ArchiveStore(archiveFile).read();
        expect((persisted?['chats'] as Map? ?? const {}), isEmpty);

        // Exiting demo mode cleanly removes all temporary demo hosts & chats.
        chat.exitDemoMode();
        expect(conn.isDemoMode, isFalse);
        expect(conn.savedHosts, isEmpty);
        expect(chat.conversations, isEmpty);
        expect(conn.verifiedHost, isNull);
      },
    );
  });

  group('Onboarding Wizard, Setup Guide & Compliance UI', () {
    testWidgets(
      'First launch shows OnboardingPage and Start Demo enters Interactive Demo Mode',
      (tester) async {
        final messenger = tester.binding.defaultBinaryMessenger;
        for (final channel in const [
          MethodChannel('agent_chat/live_activity'),
          MethodChannel('agent_chat/notifications'),
        ]) {
          messenger.setMockMethodCallHandler(
            channel,
            (call) async => call.method == 'isSupported' ? false : null,
          );
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        }
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        final chat = ChatController(
          connection: conn,
          archiveStore: _InMemoryArchiveStore(),
        );
        addTearDown(chat.dispose);
        final locale = LocaleController();
        addTearDown(locale.dispose);
        await locale.setLocaleCode('zh');

        await tester.pumpWidget(
          AgentChatApp(
            connectionController: conn,
            chatController: chat,
            localeController: locale,
            enableFirstLaunchOnboarding: true,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(find.text('把你电脑上的 AI Agent 装进口袋'), findsOneWidget);

        // Step 1 -> Step 2 -> Step 3
        await tester.tap(find.byKey(const Key('onboardingNext')));
        await tester.pumpAndSettle();
        expect(find.text('多主机管理、并发对话与顺滑手势'), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboardingNext')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('onboardingStartDemo')), findsOneWidget);

        // Tap Try Interactive Demo
        await tester.tap(find.byKey(const Key('onboardingStartDemo')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('demoModeBanner')), findsOneWidget);
        expect(find.text('交互演示模式（离线沙盒）'), findsOneWidget);

        // Exit demo returns cleanly to normal offline chat.
        await tester.tap(find.byKey(const Key('exitDemoBannerButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('demoModeBanner')), findsNothing);
      },
    );

    testWidgets(
      'QuickStartGuidePage opens directly on Connection Doctor and highlights current error',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: QuickStartGuidePage(initialErrorStage: 'authentication'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('连接排障助手'), findsOneWidget);
        expect(find.byKey(const Key('doctorCard_auth')), findsOneWidget);
        expect(find.text('当前问题'), findsOneWidget);
      },
    );

    testWidgets('AboutPage navigates to Terms of Service and shows v0.3.4 changelog', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AboutPage(),
        ),
      );
      await tester.pumpAndSettle();

      final termsRow = find.byKey(const Key('aboutTerms'));
      await tester.ensureVisible(termsRow);
      await tester.pumpAndSettle();
      await tester.tap(termsRow);
      await tester.pumpAndSettle();
      expect(find.text('用户协议'), findsOneWidget);
      expect(find.text('纯客户端私有直连工具'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      final changelogRow = find.byKey(const Key('aboutChangelog'));
      await tester.ensureVisible(changelogRow);
      await tester.pumpAndSettle();
      await tester.tap(changelogRow);
      await tester.pumpAndSettle();
      expect(find.text('v0.3.4 (8)'), findsOneWidget);
    });
  });

  group('Store Release Platform Compliance Static Checks', () {
    test('iOS Info.plist and PrivacyInfo.xcprivacy declare required App Store keys', () {
      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains('NSLocalNetworkUsageDescription'));
      expect(infoPlist, contains('NSMicrophoneUsageDescription'));
      expect(infoPlist, contains('NSSpeechRecognitionUsageDescription'));
      expect(infoPlist, contains('ITSAppUsesNonExemptEncryption'));

      final privacy = File('ios/Runner/PrivacyInfo.xcprivacy');
      expect(privacy.existsSync(), isTrue);
      final privacyXml = privacy.readAsStringSync();
      expect(privacyXml, contains('NSPrivacyTracking'));
      expect(privacyXml, contains('NSPrivacyAccessedAPICategoryUserDefaults'));
      expect(privacyXml, contains('CA92.1'));
    });

    test('Android manifest and release config declare store permissions and optional features', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android.permission.ACCESS_NETWORK_STATE'));
      expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
      expect(manifest, contains('android.permission.RECORD_AUDIO'));
      expect(manifest, contains('android:required="false"'));

      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('isMinifyEnabled = true'));
      expect(gradle, contains('key.properties'));
      expect(File('android/app/proguard-rules.pro').existsSync(), isTrue);
      expect(File('docs/STORE_RELEASE_CHECKLIST.md').existsSync(), isTrue);
    });
  });
}
