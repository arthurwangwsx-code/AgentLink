import 'dart:async';

import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/l10n/app_localizations.dart';
import 'package:agent_chat_flutter/main.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/interface_prefs_controller.dart';
import 'package:agent_chat_flutter/state/locale_controller.dart';
import 'package:agent_chat_flutter/ui/panel/chat_side_panel_registry.dart';
import 'package:agent_chat_flutter/ui/shell/quick_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubSession extends AgentSession {
  final _events = StreamController<AgentStreamEvent>.broadcast();
  bool closed = false;
  String? lastTurnText;

  @override
  String? get remoteSessionId => 'sess_abc123456789';

  @override
  AgentCapabilities get capabilities => const AgentCapabilities(
    currentModelId: 'gpt-5.4',
    currentEffortId: 'high',
  );

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  @override
  bool get isClosed => closed;

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    lastTurnText = input.text;
    onDelta?.call('Compacted summary.');
    return 'end_turn';
  }

  @override
  Future<bool> cancel() async => true;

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

  group('ConversationContextMetrics & ChatSidePanelRegistry', () {
    test('computes local context footprint, diffs, tasks, and env key count', () {
      final conv = ConversationRecord(
        id: 'c1',
        title: 'Refactor auth',
        route: 'h1::codex',
        agentEnvVars: const {'OPENAI_API_KEY': 'secret-value', 'FOO': 'bar'},
        entries: [
          ChatMessage(
            true,
            'Please refactor auth middleware.',
            attachments: const [
              MessageAttachmentRef(
                kind: AttachmentKind.file,
                name: 'spec.md',
                mimeType: 'text/markdown',
                remotePath: '/work/spec.md',
                sizeBytes: 512,
              ),
            ],
          ),
          ChatMessage(
            false,
            'Plan:\n- [x] Inspect auth\n- [~] Update handler\n- [ ] Run tests',
            thinking: 'Checking token validation flow',
            toolCalls: const [
              ToolCallState(
                id: 't1',
                verb: 'read',
                summary: 'lib/auth.dart',
                status: ToolCallStatus.completed,
                output: 'ok',
              ),
            ],
            diffs: const [
              FileDiffSummary(
                path: 'lib/auth.dart',
                addedLines: 14,
                removedLines: 5,
                unifiedDiff: '@@ -1,2 +1,3 @@',
              ),
            ],
            elapsedMs: 2400,
          ),
        ],
      );

      final m = ConversationContextMetrics.fromConversation(conv);
      expect(m.turns, 1);
      expect(m.userMessages, 1);
      expect(m.assistantMessages, 1);
      expect(m.totalMessages, 2);
      expect(m.totalCharacters, greaterThan(100));
      expect(m.estimatedTokens, (m.totalCharacters / 4).ceil());
      expect(m.totalToolCalls, 1);
      expect(m.totalElapsedMs, 2400);
      expect(m.diffs.length, 1);
      expect(m.totalAddedLines, 14);
      expect(m.totalRemovedLines, 5);
      expect(m.attachments.length, 1);
      expect(m.taskSteps.length, 3);
      expect(m.envVarKeyCount, 2);
    });

    test('registry supports dynamic visibility and fluent .extend(...) plugins', () {
      final conn = ConnectionController();
      addTearDown(conn.dispose);
      final chat = ChatController(connection: conn);
      addTearDown(chat.dispose);

      final base = ChatSidePanelRegistry.standard();
      final extended = base.extend(
        extraPanes: [
          ChatSidePanelPaneSpec(
            id: 'mcp_plugin',
            order: 25,
            icon: Icons.hub_outlined,
            labelBuilder: (_) => 'MCP',
            builder: (_, _) => const SizedBox.shrink(),
          ),
        ],
        extraOverviewSections: [
          ChatSidePanelSectionSpec(
            id: 'custom_card',
            order: 15,
            builder: (_, _) => const SizedBox.shrink(),
          ),
        ],
        extraTools: [
          ChatSidePanelActionSpec(
            id: 'custom_tool',
            order: 5,
            icon: Icons.bolt_rounded,
            labelBuilder: (_) => 'Run Probe',
            onTap: (_, _) {},
          ),
        ],
      );

      final conv = ConversationRecord(
        id: 'c1',
        title: 'Test',
        route: 'h1::dsh',
      );
      final ctx = ChatSidePanelContext(
        connection: conn,
        chat: chat,
        conversation: conv,
        metrics: ConversationContextMetrics.fromConversation(conv),
        activeCwd: '/work',
        selectedPaneId: ChatSidePanelRegistry.overviewPaneId,
        onSelectPane: (_) {},
      );

      final visibleIds = extended.visiblePanes(ctx).map((p) => p.id).toList();
      // changes & progress are hidden when empty; custom mcp_plugin sits at order 25
      expect(visibleIds, ['overview', 'context', 'mcp_plugin', 'tools']);
      expect(
        extended.visibleOverviewSections(ctx).map((s) => s.id),
        contains('custom_card'),
      );
      expect(extended.visibleTools(ctx).first.id, 'custom_tool');
    });
  });

  group('Right Context Drawer Gestures, Context Inspection & Extensibility', () {
    testWidgets(
      'full-canvas left swipe opens context drawer without breaking left drawer or horizontal scrollables',
      (tester) async {
        // 1. Inner horizontal Scrollable wins leftward drag over QuickPanelScaffold
        final scrollCtrl = ScrollController();
        addTearDown(scrollCtrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: QuickPanelScaffold(
              swipeEnabled: true,
              items: const [QuickPanelItem.settings],
              onSelectItem: (_) {},
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    height: 120,
                    child: SingleChildScrollView(
                      key: const Key('innerHorizontalCode'),
                      controller: scrollCtrl,
                      scrollDirection: Axis.horizontal,
                      child: const SizedBox(
                        width: 2400,
                        child: Text('Very wide code block line'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(
          find.byKey(const Key('innerHorizontalCode')),
          const Offset(-160, 0),
        );
        await tester.pumpAndSettle();
        expect(scrollCtrl.offset, greaterThan(0));
        expect(find.byKey(const Key('quickPanelSurface')), findsNothing);

        // 2. Full-canvas left swipe in AgentChatApp opens right drawer, and right swipe opens left drawer
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        final chat = ChatController(connection: conn);
        addTearDown(chat.dispose);

        await tester.pumpWidget(
          AgentChatApp(
            connectionController: conn,
            chatController: chat,
            localeController: LocaleController(
              initialLocale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Swipe left from center of screen (not only right 40px edge!)
        await tester.dragFrom(const Offset(420, 300), const Offset(-260, 0));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('quickPanelSurface')), findsOneWidget);
        expect(find.byKey(const Key('chatSidePanelRoot')), findsOneWidget);

        // Close right drawer
        await tester.tap(find.byKey(const Key('quickPanelScrim')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('quickPanelSurface')), findsNothing);

        // Swipe right from center-left still opens left ChatDrawer
        await tester.dragFrom(const Offset(180, 300), const Offset(260, 0));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('drawerSearch')), findsOneWidget);
      },
    );

    testWidgets(
      'displays live context usage, switches panes, compacts context, and updates on conversation switch',
      (tester) async {
        final conn = ConnectionController();
        addTearDown(conn.dispose);
        final chat = ChatController(connection: conn);
        addTearDown(chat.dispose);

        const host = HostProfile(
          '100.64.0.10',
          22,
          'demo',
          'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
          TransportKind.ssh,
          'Mac Studio',
        );
        const agent = AgentProfile(
          'DSH',
          'dsh',
          '/Users/demo/work/demo',
          ['acp'],
          BackendProtocol.acp,
        );
        conn.verifiedHost = host;
        conn.selectedAgent = agent;
        conn.phase = 'online';

        chat.newConversation(host, agent);
        final convA = chat.activeConversation!;
        convA.title = 'Migrate auth API';
        convA.remoteSessionId = 'sess_abc123456789';
        convA.modelId = 'gpt-5.4';
        convA.effortId = 'high';
        convA.latestUsage = const TokenUsageSnapshot(
          inputTokens: 18000,
          outputTokens: 4200,
          cachedTokens: 9000,
          contextUsed: 42000,
          contextWindow: 128000,
        );
        convA.entries.addAll([
          ChatMessage(true, 'Please migrate auth middleware.'),
          ChatMessage(
            false,
            'Checklist:\n- [x] Audit tokens\n- [~] Update routes',
            toolCalls: const [
              ToolCallState(
                id: 't1',
                verb: 'edit',
                summary: 'lib/auth.dart',
                status: ToolCallStatus.completed,
              ),
            ],
            diffs: const [
              FileDiffSummary(
                path: 'lib/auth.dart',
                addedLines: 12,
                removedLines: 3,
                unifiedDiff: '@@ -1 +1 @@',
              ),
            ],
            elapsedMs: 3200,
          ),
        ]);

        final session = _StubSession();
        conn.activeSession = session;
        chat.runtimes.runtimeFor(convA.id).bindSession(session, (_) {});

        await tester.pumpWidget(
          AgentChatApp(
            connectionController: conn,
            chatController: chat,
            localeController: LocaleController(
              initialLocale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Swipe left from center of chat to open the extensible right drawer
        await tester.dragFrom(const Offset(460, 300), const Offset(-260, 0));
        await tester.pumpAndSettle();

        // Overview pane shows title, context meter (33%), host, and dynamic pane tabs
        expect(find.text('Migrate auth API'), findsAtLeastNWidgets(1));
        expect(find.byKey(const Key('sidePanelContextMeter')), findsOneWidget);
        expect(find.textContaining('33%'), findsAtLeastNWidgets(1));
        expect(find.byKey(const Key('sidePanelTab_overview')), findsOneWidget);
        expect(find.byKey(const Key('sidePanelTab_context')), findsOneWidget);
        expect(find.byKey(const Key('sidePanelTab_changes')), findsOneWidget);
        expect(find.byKey(const Key('sidePanelTab_progress')), findsOneWidget);
        expect(find.byKey(const Key('sidePanelTab_tools')), findsOneWidget);

        // Switch to Context pane
        final contextTab = find.byKey(const Key('sidePanelTab_context'));
        await tester.ensureVisible(contextTab);
        await tester.tap(contextTab);
        await tester.pumpAndSettle();
        expect(find.text('42.0K / 128.0K'), findsOneWidget);
        expect(find.text('18.0K'), findsOneWidget);
        expect(find.text('4.2K'), findsOneWidget);
        expect(find.text('9.0K'), findsOneWidget);

        // Switch to Changes pane
        final changesTab = find.byKey(const Key('sidePanelTab_changes'));
        await tester.ensureVisible(changesTab);
        await tester.pumpAndSettle();
        await tester.tap(changesTab);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('sidePanelChangesList')),
            matching: find.text('lib/auth.dart'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('sidePanelChangesList')),
            matching: find.text('+12 -3'),
          ),
          findsAtLeastNWidgets(1),
        );

        // Switch to Progress pane
        final progressTab = find.byKey(const Key('sidePanelTab_progress'));
        await tester.ensureVisible(progressTab);
        await tester.pumpAndSettle();
        await tester.tap(progressTab);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('sidePanelProgressList')),
            matching: find.text('Audit tokens'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('sidePanelProgressList')),
            matching: find.text('Update routes'),
          ),
          findsOneWidget,
        );

        // Switch back to Context pane and trigger Compact Context
        await tester.ensureVisible(contextTab);
        await tester.pumpAndSettle();
        await tester.tap(contextTab);
        await tester.pumpAndSettle();
        final compactBtn = find.byKey(const Key('sidePanelCompactBtn'));
        await tester.scrollUntilVisible(
          compactBtn,
          180,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('sidePanelContextList')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(compactBtn);
        await tester.pumpAndSettle();
        expect(session.lastTurnText, contains('compact context'));

        // Create a fresh empty Conversation B -> dynamic Changes/Progress tabs disappear!
        chat.newConversation(host, agent);
        await tester.pumpAndSettle();
        await tester.dragFrom(const Offset(460, 300), const Offset(-260, 0));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sidePanelTab_changes')), findsNothing);
        expect(find.byKey(const Key('sidePanelTab_progress')), findsNothing);
      },
    );

    testWidgets(
      'extensibility: custom registered pane, overview section, and tool render cleanly',
      (tester) async {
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
        const agent = AgentProfile('Codex', 'codex', '/work');
        conn.verifiedHost = host;
        conn.selectedAgent = agent;
        chat.newConversation(host, agent);

        var customToolTapped = false;
        final customRegistry = ChatSidePanelRegistry.standard(
          extraOverviewSections: [
            ChatSidePanelSectionSpec(
              id: 'memory_card',
              order: 15,
              builder: (_, _) => const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Custom Memory Extension Card'),
              ),
            ),
          ],
          extraPanes: [
            ChatSidePanelPaneSpec(
              id: 'mcp_custom',
              order: 25,
              icon: Icons.hub_outlined,
              labelBuilder: (_) => 'MCP Live',
              badgeBuilder: (_) => '2',
              builder: (_, _) => const Center(
                child: Text('Custom MCP Pane Body'),
              ),
            ),
          ],
          extraTools: [
            ChatSidePanelActionSpec(
              id: 'custom_probe',
              order: 1,
              icon: Icons.bolt_rounded,
              labelBuilder: (_) => 'Custom Diagnostics',
              onTap: (_, _) => customToolTapped = true,
            ),
          ],
        );

        await tester.pumpWidget(
          AgentChatApp(
            connectionController: conn,
            chatController: chat,
            sidePanelRegistry: customRegistry,
            localeController: LocaleController(
              initialLocale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.dragFrom(const Offset(460, 300), const Offset(-260, 0));
        await tester.pumpAndSettle();

        // Custom overview card renders inside Overview
        expect(find.text('Custom Memory Extension Card'), findsOneWidget);

        // Custom pane tab appears and switches cleanly
        final customTab = find.byKey(const Key('sidePanelTab_mcp_custom'));
        await tester.ensureVisible(customTab);
        await tester.pumpAndSettle();
        await tester.tap(customTab);
        await tester.pumpAndSettle();
        expect(find.text('Custom MCP Pane Body'), findsOneWidget);

        // Custom tool appears in Tools pane and executes callback
        final toolsTab = find.byKey(const Key('sidePanelTab_tools'));
        await tester.ensureVisible(toolsTab);
        await tester.pumpAndSettle();
        await tester.tap(toolsTab);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sidePanelTool_custom_probe')));
        await tester.pumpAndSettle();
        expect(customToolTapped, isTrue);
      },
    );
  });
}
