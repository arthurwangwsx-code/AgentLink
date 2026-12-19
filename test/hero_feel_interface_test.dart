import 'dart:async';

import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/stream_events.dart';
import 'package:agent_chat_flutter/feel/feel_service.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/l10n/app_localizations_en.dart';
import 'package:agent_chat_flutter/l10n/app_localizations_zh.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/interface_prefs_controller.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:agent_chat_flutter/state/system_permissions_controller.dart';
import 'package:agent_chat_flutter/ui/chat/widgets/empty_actions.dart';
import 'package:agent_chat_flutter/ui/settings/pages/interface_settings_page.dart';
import 'package:agent_chat_flutter/ui/settings/pages/system_permissions_page.dart';
import 'package:agent_chat_flutter/ui/shell/quick_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ControlledFakeSession extends AgentSession {
  final _events = StreamController<AgentStreamEvent>.broadcast();
  final Completer<void> turnCompleter = Completer<void>();
  bool cancelled = false;
  bool closed = false;
  String? lastTurnText;
  void Function(String delta)? _onDelta;

  @override
  String? get remoteSessionId => null;

  @override
  AgentCapabilities get capabilities => AgentCapabilities.empty;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  @override
  bool get isClosed => closed;

  void emitDelta(String text) => _onDelta?.call(text);

  void emitEvent(AgentStreamEvent ev) => _events.add(ev);

  void finishTurn() {
    if (!turnCompleter.isCompleted) turnCompleter.complete();
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    lastTurnText = input.text;
    _onDelta = onDelta;
    await turnCompleter.future;
    return 'end_turn';
  }

  @override
  Future<bool> cancel() async {
    cancelled = true;
    finishTurn();
    return true;
  }

  @override
  Future<void> close() async {
    closed = true;
    await _events.close();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Concurrent Multi-Conversation Execution & Non-Blocking Nav', () {
    test('Conversation A keeps streaming while user creates & runs Conversation B', () async {
      final conn = ConnectionController();
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);

      const host = HostProfile(
        '100.64.0.10',
        22,
        'demo',
        'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      );
      const agent = AgentProfile('Codex', '/usr/local/bin/codex', '/work');
      conn.verifiedHost = host;
      conn.selectedAgent = agent;

      // Start Conversation A with Session A.
      chat.newConversation(host, agent);
      final convA = chat.activeId;
      final sessionA = _ControlledFakeSession();
      conn.activeSession = sessionA;
      chat.runtimes.runtimeFor(convA).bindSession(sessionA, (_) {});
      conn.phase = 'online';

      final futureA = chat.sendMessage('Run task A');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(chat.isConversationRunning(convA), isTrue);
      expect(chat.running, isTrue);

      // While A is running, create Conversation B and start a concurrent turn!
      chat.newConversation(host, agent);
      final convB = chat.activeId;
      expect(convB, isNot(convA));
      expect(chat.running, isFalse); // B is idle while A runs in background!
      expect(chat.anyRunning, isTrue);
      expect(chat.isConversationRunning(convA), isTrue);

      final sessionB = _ControlledFakeSession();
      conn.activeSession = sessionB;
      chat.runtimes.runtimeFor(convB).bindSession(sessionB, (_) {});
      final futureB = chat.sendMessage('Run task B');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(chat.isConversationRunning(convA), isTrue);
      expect(chat.isConversationRunning(convB), isTrue);
      expect(chat.runningCount, 2);

      // Stream independently into A (background) and B (foreground).
      sessionA.emitDelta('Result from A');
      sessionB.emitDelta('Result from B');

      // Finish A while user is focused on B -> marks A unread!
      sessionA.finishTurn();
      await futureA;
      expect(chat.isConversationRunning(convA), isFalse);
      expect(chat.isConversationRunning(convB), isTrue);
      expect(chat.hasUnreadReply(convA), isTrue);
      expect(chat.conversations[convA]!.entries.last.body, 'Result from A');

      // Stopping active conversation (B) cancels ONLY B.
      await chat.stopGeneration();
      await futureB;
      expect(sessionB.cancelled, isTrue);
      expect(sessionA.cancelled, isFalse);

      // Switching back to A clears its unread indicator.
      chat.selectConversation(convA);
      expect(chat.hasUnreadReply(convA), isFalse);
    });

    testWidgets('Left drawer, right QuickPanel & New Chat stay openable while running', (
      tester,
    ) async {
      final conn = ConnectionController();
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);

      const host = HostProfile(
        '100.64.0.10',
        22,
        'demo',
        'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      );
      const agent = AgentProfile('Codex', '/usr/local/bin/codex', '/work');
      conn.verifiedHost = host;
      conn.selectedAgent = agent;
      chat.newConversation(host, agent);
      final convA = chat.activeId;
      final sessionA = _ControlledFakeSession();
      conn.activeSession = sessionA;
      chat.runtimes.runtimeFor(convA).bindSession(sessionA, (_) {});
      conn.phase = 'online';

      await tester.pumpWidget(
        AgentChatApp(
          connectionController: conn,
          chatController: chat,
          localeController: LocaleController(initialLocale: const Locale('en')),
        ),
      );
      await tester.pumpAndSettle();

      // Start an active turn in A.
      final pendingTurn = chat.sendMessage('Long background task');
      await tester.pump();
      expect(chat.running, isTrue);

      // 1. Right-edge swipe opens QuickPanel even while A is running!
      await tester.dragFrom(const Offset(790, 300), const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quickPanelSurface')), findsOneWidget);
      await tester.tap(find.byKey(const Key('quickPanelScrim')));
      await tester.pumpAndSettle();

      // 2. New Chat button works while A is running!
      await tester.tap(find.byKey(const Key('chatMore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('newChatAction')));
      await tester.pumpAndSettle();
      expect(chat.activeId, isNot(convA));
      expect(chat.isConversationRunning(convA), isTrue);
      expect(chat.running, isFalse);

      // 3. Left drawer still opens while A runs in background (and renders live spinner)!
      await tester.tap(find.byKey(const Key('historyOpen')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('drawerSearch')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsAtLeastNWidgets(1));

      sessionA.finishTurn();
      await pendingTurn;
    });
  });

  group('StreamTexture, FeelService & InterfacePrefsController', () {
    test('StreamTexture classifies prose, paragraph breaks, and code blocks', () {
      final tex = StreamTexture();
      expect(tex.next('Hello'), isNull); // initial baseline
      expect(tex.next('Hello world'), StreamBeat.words);
      expect(tex.next('Hello world\n\nNext para'), StreamBeat.paragraph);
      expect(tex.next('Hello world\n\nNext para\n```dart\n'), StreamBeat.paragraph);
      expect(tex.next('Hello world\n\nNext para\n```dart\nvoid main() {}'), StreamBeat.code);
      expect(tex.next('Hello world\n\nNext para\n```dart\nvoid main() {}\n```'), StreamBeat.paragraph);
    });

    test('InterfacePrefsController persists all settings accurately', () async {
      final prefs = InterfacePrefsController();
      await prefs.setTableTint(TableTint.fill);
      await prefs.setQuickPanelSwipe(false);
      await prefs.setQuickPanelItems([QuickPanelItem.git, QuickPanelItem.settings]);
      await prefs.setShowCodeWorkView(false);
      await prefs.setStepDisplayMode(StepDisplayMode.compact);
      await prefs.setStepCollapseTiming(StepCollapseTiming.onNextMessage);
      await prefs.setCollapsedReplyScope(CollapsedReplyScope.finalOnly);
      await prefs.setTelemetryDetail(TelemetryDetail.compact);
      await prefs.setBusySendMode(BusySendMode.steer);
      await prefs.setLinkOpenMode(LinkOpenMode.externalBrowser);
      await prefs.setMaxConcurrentUploads(4);
      await prefs.setDefaultChatPermission(ChatPermissionPreset.fullAccess);

      final reloaded = InterfacePrefsController();
      await reloaded.load();
      expect(reloaded.tableTint, TableTint.fill);
      expect(reloaded.quickPanelSwipe, isFalse);
      expect(reloaded.quickPanelItems, [QuickPanelItem.git, QuickPanelItem.settings]);
      expect(reloaded.showCodeWorkView, isFalse);
      expect(reloaded.stepDisplayMode, StepDisplayMode.compact);
      expect(reloaded.stepCollapseTiming, StepCollapseTiming.onNextMessage);
      expect(reloaded.collapsedReplyScope, CollapsedReplyScope.finalOnly);
      expect(reloaded.telemetryDetail, TelemetryDetail.compact);
      expect(reloaded.busySendMode, BusySendMode.steer);
      expect(reloaded.linkOpenMode, LinkOpenMode.externalBrowser);
      expect(reloaded.maxConcurrentUploads, 4);
      expect(reloaded.defaultChatPermission, ChatPermissionPreset.fullAccess);
    });
  });

  group('Hero Greeting, Interface Page, System Permissions & QuickPanel', () {
    test('greetingForTime maps hours to localized greetings', () {
      final zh = AppLocalizationsZh();
      final en = AppLocalizationsEn();
      expect(greetingForTime(DateTime(2026, 1, 1, 8), zh), '早上好');
      expect(greetingForTime(DateTime(2026, 1, 1, 12), zh), '中午好');
      expect(greetingForTime(DateTime(2026, 1, 1, 15), zh), '下午好');
      expect(greetingForTime(DateTime(2026, 1, 1, 20), zh), '晚上好');
      expect(greetingForTime(DateTime(2026, 1, 1, 23), zh), '夜深了');
      expect(greetingForTime(DateTime(2026, 1, 1, 2), en), 'Late night');
    });

    testWidgets('InterfaceSettingsPage toggles feel, quick panel, and table tint', (
      tester,
    ) async {
      final prefs = InterfacePrefsController();
      final feel = FeelService();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: InterfaceSettingsPage(prefs: prefs, feel: feel),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('声音与触感'), findsOneWidget);
      await tester.tap(find.byKey(const Key('feel_stream_haptics')));
      await tester.pumpAndSettle();
      expect(feel.prefs.streamHaptics, isTrue);

      final fillTile = find.byKey(const Key('tableTint_fill'));
      await tester.scrollUntilVisible(fillTile, 250);
      await tester.ensureVisible(fillTile);
      await tester.pumpAndSettle();
      await tester.tap(fillTile);
      await tester.pumpAndSettle();
      expect(prefs.tableTint, TableTint.fill);
    });

    testWidgets('SystemPermissionsPage renders notification and microphone rows', (
      tester,
    ) async {
      final ctrl = SystemPermissionsController()
        ..notifications = OsPermissionStatus.granted
        ..microphone = OsPermissionStatus.denied;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SystemPermissionsPage(controller: ctrl),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('系统权限'), findsOneWidget);
      expect(find.text('允许通知'), findsOneWidget);
      expect(find.text('允许使用麦克风'), findsOneWidget);
      expect(find.text('已开启'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('sysPerm_microphone')),
          matching: find.text('未开启'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('QuickPanelScaffold opens on right-edge swipe and dispatches item', (
      tester,
    ) async {
      QuickPanelItem? picked;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: QuickPanelScaffold(
            swipeEnabled: true,
            items: const [QuickPanelItem.git, QuickPanelItem.settings],
            onSelectItem: (item) => picked = item,
            child: const Scaffold(body: Center(child: Text('Chat Area'))),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(790, 300), const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quickPanelItem_git')), findsOneWidget);
      await tester.tap(find.byKey(const Key('quickPanelItem_git')));
      await tester.pumpAndSettle();
      expect(picked, QuickPanelItem.git);
    });
  });
}
