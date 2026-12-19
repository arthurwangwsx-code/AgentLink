import 'package:flutter/material.dart';

import '../../domain/attachment_models.dart';
import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../../state/interface_prefs_controller.dart';
import '../chat/dock/task_timeline_dock.dart';
import 'builtin_panes.dart';

/// Deterministic local context footprint computed from a [ConversationRecord]
/// so the Context & Overview panes stay informative even before a backend emits
/// exact token telemetry.
class ConversationContextMetrics {
  final int turns;
  final int userMessages;
  final int assistantMessages;
  final int totalCharacters;
  final int estimatedTokens;
  final int totalToolCalls;
  final int totalElapsedMs;
  final List<FileDiffSummary> diffs;
  final int totalAddedLines;
  final int totalRemovedLines;
  final List<MessageAttachmentRef> attachments;
  final List<TaskStepItem> taskSteps;
  final int envVarKeyCount;

  const ConversationContextMetrics({
    this.turns = 0,
    this.userMessages = 0,
    this.assistantMessages = 0,
    this.totalCharacters = 0,
    this.estimatedTokens = 0,
    this.totalToolCalls = 0,
    this.totalElapsedMs = 0,
    this.diffs = const [],
    this.totalAddedLines = 0,
    this.totalRemovedLines = 0,
    this.attachments = const [],
    this.taskSteps = const [],
    this.envVarKeyCount = 0,
  });

  static const empty = ConversationContextMetrics();

  factory ConversationContextMetrics.fromConversation(
    ConversationRecord? conv,
  ) {
    if (conv == null) return empty;
    var userCount = 0;
    var assistantCount = 0;
    var chars = 0;
    final attachments = <MessageAttachmentRef>[];
    final latestSteps = <TaskStepItem>[];

    for (final entry in conv.entries) {
      if (entry.isUser) {
        userCount++;
      } else {
        assistantCount++;
        final steps = extractTaskStepsFromMarkdown(entry.body);
        if (steps.isNotEmpty) {
          latestSteps
            ..clear()
            ..addAll(steps);
        }
      }
      chars += entry.body.length + entry.thinking.length;
      for (final tool in entry.toolCalls) {
        chars += tool.summary.length;
        if (tool.argsJson != null) chars += tool.argsJson!.length;
        if (tool.output != null) chars += tool.output!.length;
      }
      attachments.addAll(entry.attachments);
    }

    final diffs = conv.allDiffs;
    var added = 0;
    var removed = 0;
    for (final d in diffs) {
      added += d.addedLines;
      removed += d.removedLines;
    }

    return ConversationContextMetrics(
      turns: userCount,
      userMessages: userCount,
      assistantMessages: assistantCount,
      totalCharacters: chars,
      estimatedTokens: chars == 0 ? 0 : (chars / 4).ceil(),
      totalToolCalls: conv.totalToolCalls,
      totalElapsedMs: conv.totalElapsedMs,
      diffs: diffs,
      totalAddedLines: added,
      totalRemovedLines: removed,
      attachments: List.unmodifiable(attachments),
      taskSteps: List.unmodifiable(latestSteps),
      envVarKeyCount: conv.agentEnvVars.length,
    );
  }

  int get totalMessages => userMessages + assistantMessages;
}

/// Shared runtime snapshot passed to every registered pane, overview section,
/// and tool action inside the right-side panel.
class ChatSidePanelContext {
  final ConnectionController connection;
  final ChatController chat;
  final ConversationRecord? conversation;
  final ConversationContextMetrics metrics;
  final InterfacePrefsController? interfacePrefs;
  final List<QuickPanelItem> quickItems;
  final String activeCwd;
  final String selectedPaneId;
  final bool isCompactDrawer;

  final ValueChanged<String> onSelectPane;
  final VoidCallback? onClose;
  final ValueChanged<QuickPanelItem>? onSelectQuickItem;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenGit;
  final VoidCallback? onOpenHandoff;
  final VoidCallback? onOpenExport;
  final VoidCallback? onOpenUsage;
  final VoidCallback? onOpenRemoteSessions;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onCompactContext;
  final VoidCallback? onNewChat;
  final Future<void> Function(BuildContext context, ConversationRecord conv)?
  onRenameConversation;

  const ChatSidePanelContext({
    required this.connection,
    required this.chat,
    required this.conversation,
    required this.metrics,
    this.interfacePrefs,
    this.quickItems = const [],
    required this.activeCwd,
    required this.selectedPaneId,
    this.isCompactDrawer = true,
    required this.onSelectPane,
    this.onClose,
    this.onSelectQuickItem,
    this.onOpenFiles,
    this.onOpenTerminal,
    this.onOpenGit,
    this.onOpenHandoff,
    this.onOpenExport,
    this.onOpenUsage,
    this.onOpenRemoteSessions,
    this.onOpenInventory,
    this.onOpenSettings,
    this.onCompactContext,
    this.onNewChat,
    this.onRenameConversation,
  });

  bool get hasConversation => conversation != null;

  bool get isRunning =>
      conversation != null && chat.isConversationRunning(conversation!.id);

  String? get effectiveModelId => chat.local
      ? conversation?.modelId
      : connection.currentCapabilities.currentModelId ?? conversation?.modelId;

  String? get effectiveEffortId => chat.local
      ? null
      : connection.currentCapabilities.currentEffortId ??
            conversation?.effortId;

  bool get canCompact =>
      conversation != null &&
      chat.isActiveConversationOnline &&
      !chat.running &&
      onCompactContext != null;
}

/// Extensible top-level tab pane hosted inside [ChatSidePanel].
class ChatSidePanelPaneSpec {
  final String id;
  final int order;
  final IconData icon;
  final String Function(AppLocalizations l10n) labelBuilder;
  final String? Function(ChatSidePanelContext ctx)? badgeBuilder;
  final bool Function(ChatSidePanelContext ctx)? isAvailable;
  final Widget Function(BuildContext context, ChatSidePanelContext ctx) builder;

  const ChatSidePanelPaneSpec({
    required this.id,
    this.order = 100,
    required this.icon,
    required this.labelBuilder,
    this.badgeBuilder,
    this.isAvailable,
    required this.builder,
  });
}

/// Extensible modular card/section rendered inside the Overview pane.
class ChatSidePanelSectionSpec {
  final String id;
  final int order;
  final bool Function(ChatSidePanelContext ctx)? isVisible;
  final Widget Function(BuildContext context, ChatSidePanelContext ctx) builder;

  const ChatSidePanelSectionSpec({
    required this.id,
    this.order = 100,
    this.isVisible,
    required this.builder,
  });
}

/// Extensible tool / plugin action rendered inside the Tools pane.
class ChatSidePanelActionSpec {
  final String id;
  final int order;
  final IconData icon;
  final String Function(AppLocalizations l10n) labelBuilder;
  final String? Function(AppLocalizations l10n, ChatSidePanelContext ctx)?
  subtitleBuilder;
  final bool Function(ChatSidePanelContext ctx)? isVisible;
  final void Function(BuildContext context, ChatSidePanelContext ctx) onTap;

  const ChatSidePanelActionSpec({
    required this.id,
    this.order = 100,
    required this.icon,
    required this.labelBuilder,
    this.subtitleBuilder,
    this.isVisible,
    required this.onTap,
  });
}

/// Immutable, composable registry powering the extensible right-side panel.
///
/// Mirrors [SettingsRegistry] and DSH Go's `ConversationPane`: new domain
/// features (e.g. MCP servers, Skills, Subagents, Memory, PR status) can plug
/// in either as top-level panes, overview cards, or tool actions without
/// touching the panel shell or gesture layer.
class ChatSidePanelRegistry {
  static const String overviewPaneId = 'overview';
  static const String contextPaneId = 'context';
  static const String changesPaneId = 'changes';
  static const String progressPaneId = 'progress';
  static const String toolsPaneId = 'tools';

  final List<ChatSidePanelPaneSpec> panes;
  final List<ChatSidePanelSectionSpec> overviewSections;
  final List<ChatSidePanelActionSpec> tools;

  const ChatSidePanelRegistry({
    required this.panes,
    required this.overviewSections,
    required this.tools,
  });

  factory ChatSidePanelRegistry.standard({
    List<ChatSidePanelPaneSpec> extraPanes = const [],
    List<ChatSidePanelSectionSpec> extraOverviewSections = const [],
    List<ChatSidePanelActionSpec> extraTools = const [],
  }) {
    final allOverviewSections = [
      ...buildStandardOverviewSections(),
      ...extraOverviewSections,
    ]..sort((a, b) => a.order.compareTo(b.order));

    final allTools = [...buildStandardPanelTools(), ...extraTools]
      ..sort((a, b) => a.order.compareTo(b.order));

    final allPanes = [
      ...buildStandardSidePanelPanes(
        overviewSections: allOverviewSections,
        tools: allTools,
      ),
      ...extraPanes,
    ]..sort((a, b) => a.order.compareTo(b.order));

    return ChatSidePanelRegistry(
      panes: List.unmodifiable(allPanes),
      overviewSections: List.unmodifiable(allOverviewSections),
      tools: List.unmodifiable(allTools),
    );
  }

  /// Creates a new registry with additional panes, overview sections, or tools.
  ChatSidePanelRegistry extend({
    List<ChatSidePanelPaneSpec> extraPanes = const [],
    List<ChatSidePanelSectionSpec> extraOverviewSections = const [],
    List<ChatSidePanelActionSpec> extraTools = const [],
  }) {
    final mergedSections = [...overviewSections, ...extraOverviewSections]
      ..sort((a, b) => a.order.compareTo(b.order));
    final mergedTools = [...tools, ...extraTools]
      ..sort((a, b) => a.order.compareTo(b.order));
    final nonBuiltinPanes = panes
        .where(
          (p) =>
              p.id != overviewPaneId &&
              p.id != contextPaneId &&
              p.id != changesPaneId &&
              p.id != progressPaneId &&
              p.id != toolsPaneId,
        )
        .toList();
    final mergedPanes = [
      ...buildStandardSidePanelPanes(
        overviewSections: mergedSections,
        tools: mergedTools,
      ),
      ...nonBuiltinPanes,
      ...extraPanes,
    ]..sort((a, b) => a.order.compareTo(b.order));

    return ChatSidePanelRegistry(
      panes: List.unmodifiable(mergedPanes),
      overviewSections: List.unmodifiable(mergedSections),
      tools: List.unmodifiable(mergedTools),
    );
  }

  List<ChatSidePanelPaneSpec> visiblePanes(ChatSidePanelContext ctx) => panes
      .where((p) => p.isAvailable == null || p.isAvailable!(ctx))
      .toList(growable: false);

  List<ChatSidePanelSectionSpec> visibleOverviewSections(
    ChatSidePanelContext ctx,
  ) => overviewSections
      .where((s) => s.isVisible == null || s.isVisible!(ctx))
      .toList(growable: false);

  List<ChatSidePanelActionSpec> visibleTools(ChatSidePanelContext ctx) => tools
      .where((t) => t.isVisible == null || t.isVisible!(ctx))
      .toList(growable: false);
}
