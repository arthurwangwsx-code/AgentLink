import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:agent_chat_flutter/state/system_permissions_controller.dart';
import 'package:agent_chat_flutter/state/task_alert_coordinator.dart';
import 'package:agent_chat_flutter/state/task_alert_prefs_controller.dart';
import 'package:agent_chat_flutter/state/theme_controller.dart';
import 'package:agent_chat_flutter/state/workstation_prefs_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TaskAlertPrefsController & legacy migration', () {
    test('migrates legacy turnNotificationsEnabled=false and syncs with WorkstationPrefsController', () async {
      SharedPreferences.setMockInitialValues({
        'turnNotificationsEnabled': false,
      });

      final alertPrefs = TaskAlertPrefsController();
      final ws = WorkstationPrefsController(alertPrefs: alertPrefs);
      addTearDown(ws.dispose);
      addTearDown(alertPrefs.dispose);

      await ws.load();

      expect(alertPrefs.notificationsEnabled, isFalse);
      expect(ws.notificationsEnabled, isFalse);

      await ws.setNotificationsEnabled(true);
      expect(alertPrefs.notificationsEnabled, isTrue);

      await alertPrefs.setMinCompletedDurationSec(15);
      await alertPrefs.setNotificationPrivacyMode(
        NotificationPrivacyMode.statusOnly,
      );
      await alertPrefs.setLiveActivityDetailMode(
        LiveActivityDetailMode.statusOnly,
      );
      await alertPrefs.setLiveActivityDismissalPolicy(
        LiveActivityDismissalPolicy.immediate,
      );

      final reloaded = TaskAlertPrefsController();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.notificationsEnabled, isTrue);
      expect(reloaded.minCompletedDurationSec, 15);
      expect(
        reloaded.notificationPrivacyMode,
        NotificationPrivacyMode.statusOnly,
      );
      expect(reloaded.liveActivityDetailMode, LiveActivityDetailMode.statusOnly);
      expect(
        reloaded.liveActivityDismissalPolicy,
        LiveActivityDismissalPolicy.immediate,
      );
    });
  });

  group('SystemPermissionsController liveActivities status', () {
    const permChannel = MethodChannel('agent_chat/permissions');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permChannel, null);
    });

    test('parses notifications, liveActivities and microphone statuses', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permChannel, (call) async {
            if (call.method == 'checkAll') {
              return {
                'notifications': 'granted',
                'liveActivities': 'denied',
                'microphone': 'permanentlyDenied',
              };
            }
            return null;
          });

      final ctrl = SystemPermissionsController();
      addTearDown(ctrl.dispose);
      await ctrl.refresh();

      expect(ctrl.notifications, OsPermissionStatus.granted);
      expect(ctrl.liveActivities, OsPermissionStatus.denied);
      expect(ctrl.microphone, OsPermissionStatus.permanentlyDenied);
      expect(
        SystemPermissionsController.parseStatus('unsupported'),
        OsPermissionStatus.unsupported,
      );
    });
  });

  group('TaskAlertCoordinator notifications & Live Activities', () {
    test('enforces duration filter, redaction, privacy mode, timeSensitive events and cancellation', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = TaskAlertPrefsController();
      addTearDown(prefs.dispose);
      await prefs.load();

      var now = DateTime(2026, 12, 19, 1, 0, 0);
      final notifications = <LocalNotificationPayload>[];
      final cancelled = <String>[];

      final coord = TaskAlertCoordinator(
        prefs: prefs,
        clock: () => now,
        notifyOverride: (p) async => notifications.add(p),
        cancelOverride: (id) async => cancelled.add(id),
        liveUpdateOverride: (_) async {},
        liveEndOverride: (_, _) async {},
      );
      addTearDown(coord.dispose);

      final convA = ConversationRecord(
        id: 'conv-a',
        title: 'Build API',
        route: 'route-a',
      );
      final convB = ConversationRecord(
        id: 'conv-b',
        title: 'Deploy Fix',
        route: 'route-b',
      );

      coord.setActiveConversation('conv-a');
      coord.setAppInBackground(true);

      // Short completion (< 5s default) is suppressed
      coord.handleTurnStarted(convA);
      await coord.handleTurnFinished(convA, 'Quick reply', 2000);
      expect(notifications, isEmpty);

      // Long completion (>= 5s) dispatches redacted notification
      coord.handleTurnStarted(convA);
      await coord.handleTurnFinished(
        convA,
        'Done with token sk-1234567890abcdefghijklmnop',
        12000,
      );
      expect(notifications, hasLength(1));
      expect(notifications.last.conversationId, 'conv-a');
      expect(notifications.last.interruptionLevel, 'active');
      expect(notifications.last.body, isNot(contains('sk-1234567890')));

      // Foreground with another active chat -> approval & question fire with timeSensitive
      coord.setAppInBackground(false);
      coord.setActiveConversation('conv-a');
      await coord.handlePermissionRequested(
        convB,
        const PendingPermission(
          requestId: 'req-1',
          title: 'Run rm -rf build',
          commandOrPath: 'rm -rf build',
        ),
      );
      expect(notifications, hasLength(2));
      expect(notifications.last.conversationId, 'conv-b');
      expect(notifications.last.interruptionLevel, 'timeSensitive');
      expect(notifications.last.presentInForeground, isTrue);

      await coord.handleQuestionRequested(
        convB,
        const PendingQuestion(requestId: 'q-1', prompt: 'Pick target branch?'),
      );
      expect(notifications, hasLength(3));
      expect(notifications.last.eventType, TaskAlertEventType.question);

      // Interaction resolved cancels stale notifications for conv-b
      await coord.handleInteractionResolved(convB, 'q-1');
      expect(cancelled, contains('conv-b'));

      // Privacy statusOnly hides sensitive body/title
      await prefs.setNotificationPrivacyMode(
        NotificationPrivacyMode.statusOnly,
      );
      coord.setAppInBackground(true);
      await coord.handleTurnFailed(convB, 'SSH secret failure detail');
      expect(notifications, hasLength(4));
      expect(notifications.last.eventType, TaskAlertEventType.failure);
      expect(notifications.last.body, isNot(contains('SSH secret')));
    });

    test('aggregates concurrent tasks with attention priority, throttling, and dismissal policy', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = TaskAlertPrefsController();
      addTearDown(prefs.dispose);
      await prefs.load();

      var now = DateTime(2026, 12, 19, 1, 0, 0);
      final updates = <LiveActivityPayload>[];
      final ends = <(LiveActivityPayload?, int?)>[];
      final reconciles = <bool>[];

      final coord = TaskAlertCoordinator(
        prefs: prefs,
        clock: () => now,
        throttleInterval: const Duration(milliseconds: 1000),
        notifyOverride: (_) async {},
        liveUpdateOverride: (p) async => updates.add(p),
        liveEndOverride: (p, sec) async => ends.add((p, sec)),
        liveReconcileOverride: (hasRunning) async => reconciles.add(hasRunning),
      );
      addTearDown(coord.dispose);

      // Orphan reconcile when idle
      await coord.reconcileLiveActivities();
      expect(reconciles, [false]);

      final convA = ConversationRecord(
        id: 'conv-a',
        title: 'Refactor UI',
        route: 'route-a',
      );
      final convB = ConversationRecord(
        id: 'conv-b',
        title: 'Run Migration',
        route: 'route-b',
      );

      coord.setActiveConversation('conv-a');
      coord.handleTurnStarted(convA);
      expect(updates, hasLength(1));
      expect(updates.last.conversationId, 'conv-a');
      expect(updates.last.activeCount, 1);

      // Tool update within 200ms is throttled (not pushed immediately)
      now = now.add(const Duration(milliseconds: 200));
      coord.handleToolCallUpdated(
        convA,
        const ToolCallState(
          id: 't1',
          verb: 'Bash',
          summary: 'flutter test',
          status: ToolCallStatus.running,
        ),
      );
      expect(updates, hasLength(1));

      // Second task enters waitingApproval -> immediately takes focus + activeCount=2
      now = now.add(const Duration(milliseconds: 100));
      await coord.handlePermissionRequested(
        convB,
        const PendingPermission(
          requestId: 'p1',
          title: 'Approve migration',
          commandOrPath: 'migrate up',
        ),
      );
      expect(updates, hasLength(2));
      expect(updates.last.conversationId, 'conv-b');
      expect(updates.last.phase, TaskLivePhase.waitingApproval);
      expect(updates.last.activeCount, 2);
      expect(updates.last.attentionCount, 1);

      // Finishing convB keeps Live Activity alive for convA
      now = now.add(const Duration(seconds: 2));
      await coord.handleTurnFinished(convB, 'Done', 2000);
      expect(ends, isEmpty);
      expect(updates.last.conversationId, 'conv-a');
      expect(updates.last.activeCount, 1);

      // Privacy mode statusOnly masks title and detail
      await prefs.setLiveActivityDetailMode(LiveActivityDetailMode.statusOnly);
      expect(updates.last.detail, isEmpty);
      expect(updates.last.title, isNot(contains('Refactor UI')));

      // Finishing final task ends Live Activity with 30s default dismissal policy
      now = now.add(const Duration(seconds: 3));
      await coord.handleTurnFinished(convA, 'All set', 5000);
      expect(ends, hasLength(1));
      expect(ends.last.$1?.phase, TaskLivePhase.completed);
      expect(ends.last.$2, 30);

      // Turning off liveActivityEnabled ends immediately
      coord.handleTurnStarted(convA);
      await prefs.setLiveActivityEnabled(false);
      expect(ends.last.$2, 0);
    });
  });

  group('General & Notifications/Live Activity settings pages', () {
    testWidgets('Settings home exposes General and Notifications & Live Activity and resets general defaults safely', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final connection = ConnectionController();
      final chat = ChatController(connection: connection);
      final theme = ThemeController(initialMode: ThemeMode.dark);
      final locale = LocaleController(initialLocale: const Locale('en'));

      await tester.pumpWidget(
        AgentChatApp(
          connectionController: connection,
          chatController: chat,
          themeController: theme,
          localeController: locale,
        ),
      );
      await tester.pumpAndSettle();

      // Seed a saved host and a conversation that MUST survive general reset.
      const host = HostProfile(
        '100.64.0.42',
        22,
        'dev',
        'SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB',
      );
      connection.savedHosts[host.hostKey] = host;
      chat.conversations['keep-me'] = ConversationRecord(
        id: 'keep-me',
        title: 'Keep History',
        route: 'route-keep',
      );

      // Open Settings home
      await tester.tap(find.byKey(const Key('chatMore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settingsHeaderAction')));
      await tester.pumpAndSettle();

      // Verify both new top-level entries exist
      final generalEntry = find.byKey(const Key('settingsEntry_general'));
      await tester.scrollUntilVisible(generalEntry, 150);
      expect(generalEntry, findsOneWidget);

      final notifEntry = find.byKey(
        const Key('settingsEntry_notificationsLiveActivity'),
      );
      await tester.scrollUntilVisible(notifEntry, 150);
      expect(notifEntry, findsOneWidget);

      // Open Notifications & Live Activity page and toggle master notification switch
      await tester.ensureVisible(notifEntry);
      await tester.pumpAndSettle();
      await tester.tap(notifEntry);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('notifPerm_notifications')), findsOneWidget);
      expect(find.byKey(const Key('notifPerm_liveActivities')), findsOneWidget);
      final masterSwitch = find.byKey(const Key('notif_master_switch'));
      await tester.scrollUntilVisible(masterSwitch, 150);
      await tester.tap(masterSwitch);
      await tester.pumpAndSettle();

      final spAfterToggle = await SharedPreferences.getInstance();
      expect(spAfterToggle.getBool('turnNotificationsEnabled'), isFalse);

      // Go back and open General Settings page
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(generalEntry, -150);
      await tester.ensureVisible(generalEntry);
      await tester.pumpAndSettle();
      await tester.tap(generalEntry);
      await tester.pumpAndSettle();

      // Reset general defaults and confirm
      final resetRow = find.byKey(const Key('general_reset_defaults_row'));
      await tester.scrollUntilVisible(resetRow, 180);
      await tester.ensureVisible(resetRow);
      await tester.pumpAndSettle();
      await tester.tap(resetRow);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('general_reset_confirm_btn')));
      await tester.pumpAndSettle();

      // Theme & notification prefs reset to defaults, while host & chat remain intact
      expect(theme.themeMode, ThemeMode.system);
      expect(connection.savedHosts.containsKey(host.hostKey), isTrue);
      expect(chat.conversations.containsKey('keep-me'), isTrue);
      final spAfterReset = await SharedPreferences.getInstance();
      expect(spAfterReset.getBool('turnNotificationsEnabled'), isTrue);
    });
  });
}
