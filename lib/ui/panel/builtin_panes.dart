import '../../state/chat_controller.dart';

import 'package:adaptive_ui/adaptive_ui.dart';

import '../settings/pages/local_controls.dart';
import '../dashboard/quota_dashboard_page.dart';

import 'package:flutter/material.dart';

import '../chat/session_access.dart';

import 'package:flutter/services.dart';

import '../../domain/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/interface_prefs_controller.dart';
import '../chat/blocks/diff_viewer_page.dart';
import '../chat/dock/task_timeline_dock.dart';
import '../chat/model_effort_sheet.dart';
import '../chat/widgets/chat_permission_sheet.dart';
import '../chat/widgets/context_ring.dart';
import '../theme/app_theme.dart';
import 'chat_side_panel_registry.dart';
import 'panel_widgets.dart';

void _copyWithToast(BuildContext context, String value) {
  Clipboard.setData(ClipboardData(text: value));
  final l10n = AppLocalizations.of(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(l10n.sidePanelCopiedValue),
      duration: const Duration(milliseconds: 1400),
    ),
  );
}

String _shortFolderName(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty || trimmed == '/') return '/';
  final normalized = trimmed.endsWith('/')
      ? trimmed.substring(0, trimmed.length - 1)
      : trimmed;
  final idx = normalized.lastIndexOf('/');
  return idx >= 0 ? normalized.substring(idx + 1) : normalized;
}

String _formatElapsed(int totalMs) {
  if (totalMs <= 0) return '0s';
  final secs = totalMs / 1000;
  if (secs < 60) return '${secs.toStringAsFixed(1)}s';
  final mins = totalMs ~/ 60000;
  final remSec = (totalMs % 60000) ~/ 1000;
  return '${mins}m ${remSec}s';
}

Future<void> _showModePickerSheet(
  BuildContext context,
  ChatSidePanelContext panelCtx,
) async {
  final current = panelCtx.chat.activeChatMode;
  final chosen = await adaptiveSheet<ChatCollabMode>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) {
      final l10n = AppLocalizations.of(ctx);
      final colors = Theme.of(ctx).colorScheme;
      final options = [
        (ChatCollabMode.standard, Icons.build_outlined),
        (ChatCollabMode.plan, Icons.route_outlined),
        (ChatCollabMode.ask, Icons.help_outline_rounded),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.sidePanelModeLabel,
              style: Theme.of(ctx).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final (mode, icon) in options)
              ListTile(
                key: Key('sidePanelMode_${mode.name}'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: PlatformIcon(icon, size: UiMetrics.action),
                enabled:
                    mode != ChatCollabMode.plan ||
                    panelCtx.chat.controlsSnapshot.canPlan,
                title: Text(chatCollabModeLabel(l10n, mode)),
                trailing: mode == current
                    ? PlatformIcon(Icons.check_rounded, color: colors.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, mode),
              ),
          ],
        ),
      );
    },
  );
  if (chosen != null) {
    panelCtx.chat.setChatMode(chosen);
  }
}

/// Built-in modular sections rendered inside the Overview pane.
List<ChatSidePanelSectionSpec> buildStandardOverviewSections() => [
  ChatSidePanelSectionSpec(
    id: 'title',
    order: 10,
    isVisible: (ctx) => ctx.hasConversation,
    builder: (context, ctx) => _OverviewTitleSection(panelCtx: ctx),
  ),
  ChatSidePanelSectionSpec(
    id: 'metrics_and_context',
    order: 20,
    isVisible: (ctx) => ctx.hasConversation,
    builder: (context, ctx) => _OverviewMetricsSection(panelCtx: ctx),
  ),
  ChatSidePanelSectionSpec(
    id: 'runtime',
    order: 30,
    isVisible: (ctx) => ctx.hasConversation,
    builder: (context, ctx) => _OverviewRuntimeSection(panelCtx: ctx),
  ),
  ChatSidePanelSectionSpec(
    id: 'progress_preview',
    order: 40,
    isVisible: (ctx) => _hasProgressData(ctx),
    builder: (context, ctx) => _OverviewProgressPreview(panelCtx: ctx),
  ),
  ChatSidePanelSectionSpec(
    id: 'changes_preview',
    order: 50,
    isVisible: (ctx) => ctx.metrics.diffs.isNotEmpty,
    builder: (context, ctx) => _OverviewChangesPreview(panelCtx: ctx),
  ),
];

/// Built-in workspace tools & extension actions rendered in the Tools pane.
List<ChatSidePanelActionSpec> buildStandardPanelTools() => [
  ChatSidePanelActionSpec(
    id: 'files',
    order: 10,
    icon: Icons.folder_open_outlined,
    labelBuilder: (l10n) => l10n.workspaceFilesShort,
    subtitleBuilder: (_, ctx) => _shortFolderName(ctx.activeCwd),
    isVisible: (ctx) => ctx.onOpenFiles != null && ctx.connection.isSshVerified,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenFiles?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'git',
    order: 20,
    icon: Icons.call_split_rounded,
    labelBuilder: (l10n) => l10n.gitWorkspaceTitle,
    isVisible: (ctx) => ctx.onOpenGit != null && ctx.connection.isSshVerified,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenGit?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'terminal',
    order: 30,
    icon: Icons.terminal_rounded,
    labelBuilder: (l10n) => l10n.terminalTitle,
    isVisible: (ctx) =>
        ctx.onOpenTerminal != null && ctx.connection.isSshVerified,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenTerminal?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'inventory',
    order: 40,
    icon: Icons.extension_outlined,
    labelBuilder: (l10n) => l10n.quickItemInventory,
    isVisible: (ctx) =>
        ctx.onOpenInventory != null && ctx.connection.isSshVerified,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenInventory?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'remoteSessions',
    order: 50,
    icon: Icons.history_toggle_off_rounded,
    labelBuilder: (l10n) => l10n.remoteSessionsTitle,
    isVisible: (ctx) =>
        ctx.onOpenRemoteSessions != null && ctx.connection.isSshVerified,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenRemoteSessions?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'handoff',
    order: 60,
    icon: Icons.swap_calls_rounded,
    labelBuilder: (l10n) => l10n.handoffTitle,
    isVisible: (ctx) =>
        ctx.onOpenHandoff != null &&
        ctx.hasConversation &&
        ctx.connection.isSshVerified,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenHandoff?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'export',
    order: 70,
    icon: Icons.ios_share_rounded,
    labelBuilder: (l10n) => l10n.exportConversationAction,
    isVisible: (ctx) => ctx.onOpenExport != null && ctx.hasConversation,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenExport?.call();
    },
  ),
  ChatSidePanelActionSpec(
    id: 'settings',
    order: 90,
    icon: Icons.settings_outlined,
    labelBuilder: (l10n) => l10n.settingsTitle,
    isVisible: (ctx) => ctx.onOpenSettings != null,
    onTap: (_, ctx) {
      if (ctx.isCompactDrawer) ctx.onClose?.call();
      ctx.onOpenSettings?.call();
    },
  ),
];

bool _hasProgressData(ChatSidePanelContext ctx) =>
    ctx.metrics.taskSteps.isNotEmpty ||
    ctx.chat.queuedTurns.isNotEmpty ||
    ctx.chat.pendingPermission != null ||
    ctx.chat.pendingPlanReview != null;

/// Built-in top-level panes registered in [ChatSidePanelRegistry.standard].
List<ChatSidePanelPaneSpec> buildStandardSidePanelPanes({
  required List<ChatSidePanelSectionSpec> overviewSections,
  required List<ChatSidePanelActionSpec> tools,
}) => [
  ChatSidePanelPaneSpec(
    id: ChatSidePanelRegistry.overviewPaneId,
    order: 10,
    icon: Icons.info_outline_rounded,
    labelBuilder: (l10n) => l10n.sidePanelTabOverview,
    builder: (context, ctx) =>
        _OverviewPane(panelCtx: ctx, sections: overviewSections),
  ),
  ChatSidePanelPaneSpec(
    id: ChatSidePanelRegistry.contextPaneId,
    order: 20,
    icon: Icons.data_usage_rounded,
    labelBuilder: (l10n) => l10n.sidePanelTabContext,
    badgeBuilder: (ctx) {
      final frac = ctx.conversation?.latestUsage?.contextFraction;
      if (frac != null) return '${(frac * 100).round()}%';
      if (ctx.metrics.estimatedTokens > 0) {
        return '~${TokenUsageSnapshot.formatCount(ctx.metrics.estimatedTokens)}';
      }
      return null;
    },
    isAvailable: (ctx) => ctx.hasConversation,
    builder: (context, ctx) => _ContextPane(panelCtx: ctx),
  ),
  ChatSidePanelPaneSpec(
    id: ChatSidePanelRegistry.changesPaneId,
    order: 30,
    icon: Icons.difference_outlined,
    labelBuilder: (l10n) => l10n.sidePanelTabChanges,
    badgeBuilder: (ctx) =>
        ctx.metrics.diffs.isEmpty ? null : '${ctx.metrics.diffs.length}',
    isAvailable: (ctx) => ctx.metrics.diffs.isNotEmpty,
    builder: (context, ctx) => _ChangesPane(panelCtx: ctx),
  ),
  ChatSidePanelPaneSpec(
    id: ChatSidePanelRegistry.progressPaneId,
    order: 40,
    icon: Icons.checklist_rounded,
    labelBuilder: (l10n) => l10n.sidePanelTabProgress,
    badgeBuilder: (ctx) {
      final steps = ctx.metrics.taskSteps;
      if (steps.isNotEmpty) {
        final done = steps.where((s) => s.status == TaskStepStatus.done).length;
        return '$done/${steps.length}';
      }
      if (ctx.chat.queuedTurns.isNotEmpty) {
        return '${ctx.chat.queuedTurns.length}';
      }
      return null;
    },
    isAvailable: _hasProgressData,
    builder: (context, ctx) => _ProgressPane(panelCtx: ctx),
  ),
  ChatSidePanelPaneSpec(
    id: ChatSidePanelRegistry.toolsPaneId,
    order: 50,
    icon: Icons.widgets_outlined,
    labelBuilder: (l10n) => l10n.sidePanelTabTools,
    builder: (context, ctx) => _ToolsPane(panelCtx: ctx, tools: tools),
  ),
];

// -----------------------------------------------------------------------------
// Overview Pane & Modular Sections

class _OverviewPane extends StatelessWidget {
  final ChatSidePanelContext panelCtx;
  final List<ChatSidePanelSectionSpec> sections;

  const _OverviewPane({required this.panelCtx, required this.sections});

  @override
  Widget build(BuildContext context) {
    final visible = sections
        .where((s) => s.isVisible == null || s.isVisible!(panelCtx))
        .toList(growable: false);
    if (!panelCtx.hasConversation) {
      return _NoConversationView(panelCtx: panelCtx);
    }
    return ListView(
      key: const Key('sidePanelOverviewList'),
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      children: [
        for (final section in visible)
          KeyedSubtree(
            key: Key('sidePanelSection_${section.id}'),
            child: section.builder(context, panelCtx),
          ),
      ],
    );
  }
}

class _NoConversationView extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _NoConversationView({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 12),
        PlatformIcon(
          Icons.analytics_outlined,
          size: 32,
          color: colors.onSurfaceVariant,
        ),
        const SizedBox(height: 10),
        Text(
          l10n.sidePanelNoConversationHint,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
        if (panelCtx.onNewChat != null &&
            panelCtx.connection.verifiedHost != null &&
            panelCtx.connection.selectedAgent != null) ...[
          const SizedBox(height: 14),
          Center(
            child: FilledButton.tonalIcon(
              onPressed: () {
                panelCtx.onClose?.call();
                panelCtx.onNewChat?.call();
              },
              icon: const PlatformIcon(Icons.add_comment_outlined, size: 18),
              label: Text(l10n.newChat),
            ),
          ),
        ],
      ],
    );
  }
}

class _OverviewTitleSection extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _OverviewTitleSection({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final conv = panelCtx.conversation!;
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final statusText = panelCtx.isRunning
        ? l10n.sidePanelStatusRunning
        : l10n.sidePanelStatusIdle;
    final hostDisplay = conv.hostLabel?.isNotEmpty == true
        ? conv.hostLabel!
        : (conv.hostKey ??
              panelCtx.connection.verifiedHost?.displayLabel ??
              '-');
    final online = panelCtx.chat.isActiveConversationOnline;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
      child: InkWell(
        key: const Key('sidePanelTitleRename'),
        borderRadius: BorderRadius.circular(12),
        onTap: panelCtx.onRenameConversation == null
            ? null
            : () => panelCtx.onRenameConversation!(context, conv),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      conv.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (panelCtx.onRenameConversation != null)
                    PlatformIcon(
                      Icons.edit_outlined,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: panelCtx.isRunning
                          ? colors.primary
                          : online
                          ? Colors.green.shade500
                          : colors.outline,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${l10n.sidePanelTurnsSummary(panelCtx.metrics.turns, statusText)} · $hostDisplay',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewMetricsSection extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _OverviewMetricsSection({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final conv = panelCtx.conversation!;
    final m = panelCtx.metrics;
    return PanelCard(
      children: [
        PanelStatGrid(
          items: [
            PanelStatItem(
              key: const Key('sidePanelStatTurns'),
              value: '${m.turns}',
              label: l10n.turnsCountLabel,
            ),
            PanelStatItem(
              key: const Key('sidePanelStatTools'),
              value: '${m.totalToolCalls}',
              label: l10n.toolCallsCountLabel,
            ),
            PanelStatItem(
              key: const Key('sidePanelStatDiffs'),
              value: '${m.diffs.length}',
              label: l10n.changedFilesCountLabel,
              onTap: m.diffs.isEmpty
                  ? null
                  : () => panelCtx.onSelectPane(
                      ChatSidePanelRegistry.changesPaneId,
                    ),
            ),
            PanelStatItem(
              key: const Key('sidePanelStatElapsed'),
              value: _formatElapsed(m.totalElapsedMs),
              label: l10n.elapsedTimeLabel,
            ),
          ],
        ),
        Divider(
          height: 1,
          color: colors.outlineVariant.withValues(alpha: 0.28),
        ),
        PanelContextMeter(
          usage: conv.latestUsage,
          estimatedTokens: m.estimatedTokens,
          onTap: () =>
              panelCtx.onSelectPane(ChatSidePanelRegistry.contextPaneId),
        ),
      ],
    );
  }
}

class _OverviewRuntimeSection extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _OverviewRuntimeSection({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final conv = panelCtx.conversation!;
    final cwd = panelCtx.activeCwd;
    final hostDisplay = conv.hostLabel?.isNotEmpty == true
        ? conv.hostLabel!
        : (conv.hostKey ?? '-');
    final modelText = panelCtx.effectiveModelId ?? 'default';
    final effortText = panelCtx.effectiveEffortId;
    final modelValue = effortText != null && effortText.isNotEmpty
        ? '$modelText · $effortText'
        : modelText;
    final backendTitle = conv.agentTitle ?? '-';
    final protocolText = conv.isLocal
        ? localText(context, '本地 AI', 'Local AI')
        : protocolDisplayName(l10n, conv.protocol);
    final sessionId = conv.remoteSessionId;

    return PanelCard(
      title: l10n.sidePanelRuntimeHeader,
      children: [
        PanelKeyValueRow(
          key: const Key('sidePanelRowWorkspace'),
          icon: Icons.folder_outlined,
          label: l10n.workspaceLabel,
          value: _shortFolderName(cwd),
          subtitle: null,
          monospaceValue: true,
          onTap:
              panelCtx.onOpenFiles != null && panelCtx.connection.isSshVerified
              ? () {
                  if (panelCtx.isCompactDrawer) panelCtx.onClose?.call();
                  panelCtx.onOpenFiles?.call();
                }
              : () => _copyWithToast(context, cwd),
        ),
        Divider(
          height: 1,
          indent: 44,
          color: colors.outlineVariant.withValues(alpha: 0.25),
        ),
        PanelKeyValueRow(
          key: const Key('sidePanelRowHost'),
          icon: Icons.dns_outlined,
          label: l10n.hostLabel,
          value: conv.isLocal
              ? panelCtx.chat.toolScope?.host.displayLabel ?? '—'
              : hostDisplay,
        ),
        Divider(
          height: 1,
          indent: 44,
          color: colors.outlineVariant.withValues(alpha: 0.25),
        ),
        PanelKeyValueRow(
          key: const Key('sidePanelRowBackend'),
          icon: Icons.auto_awesome_outlined,
          label: l10n.backendLabel,
          value: '$backendTitle ($protocolText)',
          subtitle: conv.isLocal ? conv.hostLabel : null,
          monospaceValue: conv.executable != null,
        ),
        Divider(
          height: 1,
          indent: 44,
          color: colors.outlineVariant.withValues(alpha: 0.25),
        ),
        PanelKeyValueRow(
          key: const Key('sidePanelRowModel'),
          icon: Icons.tune_rounded,
          label: l10n.modelSheetTitle,
          value: modelValue,
          onTap: panelCtx.chat.local
              ? panelCtx.onOpenSettings
              : () => showModelEffortSheet(
                  context,
                  connection: panelCtx.connection,
                ),
        ),
        Divider(
          height: 1,
          indent: 44,
          color: colors.outlineVariant.withValues(alpha: 0.25),
        ),
        PanelKeyValueRow(
          key: const Key('sidePanelRowMode'),
          icon: Icons.build_outlined,
          label: l10n.sidePanelModeLabel,
          value: chatCollabModeLabel(l10n, panelCtx.chat.activeChatMode),
          onTap: conv.isLocal
              ? () => localTools(context, panelCtx.chat)
              : () => _showModePickerSheet(context, panelCtx),
        ),
        Divider(
          height: 1,
          indent: 44,
          color: colors.outlineVariant.withValues(alpha: 0.25),
        ),
        PanelKeyValueRow(
          key: const Key('sidePanelRowPermission'),
          icon: Icons.shield_outlined,
          label: l10n.sidePanelPermissionLabel,
          value: accessLabel(context, panelCtx.chat.controlsSnapshot.level),
          onTap: () => sessionAccess(context, panelCtx.chat),
        ),
        Material(
          color: Colors.transparent,
          child: ExpansionTile(
            title: Text(MaterialLocalizations.of(context).moreButtonTooltip),
            children: [
              PanelKeyValueRow(
                label: l10n.workspaceLabel,
                icon: Icons.folder_outlined,
                subtitle: cwd,
                onTap: () => _copyWithToast(context, cwd),
              ),
              if (conv.executable case final exe?)
                PanelKeyValueRow(
                  label: l10n.backendLabel,
                  icon: Icons.terminal_rounded,
                  subtitle: exe,
                  onTap: () => _copyWithToast(context, exe),
                ),
              if (sessionId != null && sessionId.isNotEmpty)
                PanelKeyValueRow(
                  key: const Key('sidePanelRowSessionId'),
                  icon: Icons.fingerprint_rounded,
                  label: l10n.sidePanelSessionIdLabel,
                  value: sessionId.length > 14
                      ? '${sessionId.substring(0, 14)}…'
                      : sessionId,
                  monospaceValue: true,
                  trailing: PlatformIcon(
                    Icons.copy_rounded,
                    size: 17,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => _copyWithToast(context, sessionId),
                ),
            ],
          ),
        ),
        if (panelCtx.onOpenHandoff != null &&
            panelCtx.connection.isSshVerified) ...[
          Divider(
            height: 1,
            indent: 44,
            color: colors.outlineVariant.withValues(alpha: 0.25),
          ),
          PanelKeyValueRow(
            key: const Key('sidePanelRowHandoff'),
            icon: Icons.swap_calls_rounded,
            label: l10n.handoffTitle,
            onTap: () {
              if (panelCtx.isCompactDrawer) panelCtx.onClose?.call();
              panelCtx.onOpenHandoff?.call();
            },
          ),
        ],
      ],
    );
  }
}

class _OverviewProgressPreview extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _OverviewProgressPreview({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final steps = panelCtx.metrics.taskSteps;
    final done = steps.where((s) => s.status == TaskStepStatus.done).length;
    final open = steps.where((s) => s.status != TaskStepStatus.done).toList();
    final queued = panelCtx.chat.queuedTurns;

    return PanelCard(
      title: l10n.sidePanelTabProgress,
      trailing: steps.isNotEmpty
          ? Text(
              '$done/${steps.length}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            )
          : null,
      onMore: () => panelCtx.onSelectPane(ChatSidePanelRegistry.progressPaneId),
      children: [
        if (steps.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: done / steps.length,
                minHeight: 5,
                color: done == steps.length
                    ? Colors.green.shade600
                    : colors.primary,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ),
          ),
          for (final step in open.take(3))
            PanelKeyValueRow(
              icon: step.status == TaskStepStatus.inProgress
                  ? Icons.timelapse_rounded
                  : step.status == TaskStepStatus.blocked
                  ? Icons.error_outline_rounded
                  : Icons.radio_button_unchecked_rounded,
              iconColor: step.status == TaskStepStatus.inProgress
                  ? colors.primary
                  : step.status == TaskStepStatus.blocked
                  ? colors.error
                  : colors.onSurfaceVariant,
              label: step.title,
            ),
        ],
        if (queued.isNotEmpty)
          PanelKeyValueRow(
            icon: Icons.queue_rounded,
            iconColor: colors.primary,
            label: l10n.sidePanelQueuedTurnsHeader(queued.length),
            onTap: () =>
                panelCtx.onSelectPane(ChatSidePanelRegistry.progressPaneId),
          ),
      ],
    );
  }
}

class _OverviewChangesPreview extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _OverviewChangesPreview({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final diffs = panelCtx.metrics.diffs;

    return PanelCard(
      title: l10n.sidePanelTabChanges,
      trailing: Text(
        '+${panelCtx.metrics.totalAddedLines} -${panelCtx.metrics.totalRemovedLines}',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: colors.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      onMore: () => panelCtx.onSelectPane(ChatSidePanelRegistry.changesPaneId),
      children: [
        for (final diff in diffs.take(3))
          PanelKeyValueRow(
            icon: Icons.difference_outlined,
            label: _shortFolderName(diff.path),
            subtitle: diff.path,
            value: '+${diff.addedLines} -${diff.removedLines}',
            monospaceValue: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DiffViewerPage(diffs: [diff]),
              ),
            ),
          ),
        if (diffs.length > 3)
          PanelKeyValueRow(
            icon: Icons.more_horiz_rounded,
            iconColor: colors.primary,
            label: l10n.sidePanelViewAllAction(diffs.length),
            onTap: () =>
                panelCtx.onSelectPane(ChatSidePanelRegistry.changesPaneId),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Context Pane (Deep-Dive into Context Window, Tokens & Local Footprint)

class _ContextPane extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _ContextPane({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final conv = panelCtx.conversation;
    if (conv == null) return _NoConversationView(panelCtx: panelCtx);

    final snap = conv.latestUsage;
    final frac = snap?.contextFraction;
    final tone = frac == null ? colors.primary : contextUsageTone(colors, frac);
    final m = panelCtx.metrics;
    final cachePct =
        snap != null && snap.inputTokens > 0 && snap.cachedTokens > 0
        ? ((snap.cachedTokens / snap.inputTokens) * 100).clamp(0, 100).round()
        : null;

    return ListView(
      key: const Key('sidePanelContextList'),
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      children: [
        // Hero context window & reported token breakdown
        PanelCard(
          title: l10n.usageSheetTitle,
          trailing: panelCtx.effectiveModelId != null
              ? Text(
                  panelCtx.effectiveModelId!,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: colors.onSurfaceVariant),
                )
              : null,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: ContextRing(
                      fraction: frac ?? 0.0,
                      child: Center(
                        child: Text(
                          frac != null ? '${(frac * 100).round()}%' : '—',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: frac != null
                                    ? tone
                                    : colors.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          frac != null && snap?.contextWindow != null
                              ? '${TokenUsageSnapshot.formatCount(snap!.contextUsed ?? snap.inputTokens)} / ${TokenUsageSnapshot.formatCount(snap.contextWindow!)}'
                              : l10n.contextWindowLabel,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          frac != null
                              ? (frac >= 0.85
                                    ? l10n.sidePanelContextHighWarning
                                    : cachePct != null
                                    ? l10n.sidePanelCacheHitLabel(cachePct)
                                    : l10n.contextWindowLabel)
                              : (m.estimatedTokens > 0
                                    ? l10n.sidePanelContextEstimateHint(
                                        TokenUsageSnapshot.formatCount(
                                          m.estimatedTokens,
                                        ),
                                      )
                                    : l10n.usageUnavailableHint),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: frac != null && frac >= 0.85
                                    ? tone
                                    : colors.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (snap != null) ...[
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.25),
              ),
              PanelStatGrid(
                items: [
                  PanelStatItem(
                    value: TokenUsageSnapshot.formatCount(snap.inputTokens),
                    label: l10n.inputTokensLabel,
                  ),
                  PanelStatItem(
                    value: TokenUsageSnapshot.formatCount(snap.outputTokens),
                    label: l10n.outputTokensLabel,
                  ),
                  PanelStatItem(
                    value: TokenUsageSnapshot.formatCount(snap.cachedTokens),
                    label: l10n.cachedTokensLabel,
                  ),
                  PanelStatItem(
                    value: TokenUsageSnapshot.formatCount(snap.totalTokens),
                    label: l10n.sidePanelTotalTokensLabel,
                  ),
                ],
              ),
            ],
          ],
        ),

        // Local footprint (always available across every protocol/backend)
        PanelCard(
          title: l10n.sidePanelContextSectionHeader,
          children: [
            PanelStatGrid(
              items: [
                PanelStatItem(
                  value: '${m.totalMessages}',
                  label: l10n.sidePanelMessagesCountLabel,
                ),
                PanelStatItem(
                  value: TokenUsageSnapshot.formatCount(m.totalCharacters),
                  label: l10n.sidePanelCharactersLabel,
                ),
                PanelStatItem(
                  value:
                      '~${TokenUsageSnapshot.formatCount(m.estimatedTokens)}',
                  label: l10n.sidePanelEstimatedTokensLabel,
                ),
                PanelStatItem(
                  value: '${m.attachments.length}',
                  label: l10n.sidePanelAttachmentsLabel,
                ),
              ],
            ),
            if (m.envVarKeyCount > 0) ...[
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.25),
              ),
              PanelKeyValueRow(
                icon: Icons.vpn_key_outlined,
                label: l10n.sidePanelEnvKeysLabel,
                value: '${m.envVarKeyCount}',
              ),
            ],
          ],
        ),

        // Context actions
        PanelCard(
          title: l10n.sidePanelContextActionsHeader,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.tonalIcon(
                    key: const Key('sidePanelCompactBtn'),
                    onPressed: panelCtx.canCompact
                        ? () {
                            if (panelCtx.isCompactDrawer) {
                              panelCtx.onClose?.call();
                            }
                            panelCtx.onCompactContext?.call();
                          }
                        : null,
                    icon: const PlatformIcon(Icons.compress_rounded, size: 18),
                    label: Text(l10n.compactContextAction),
                  ),
                  if (!panelCtx.canCompact) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.sidePanelCompactUnavailableHint,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.25),
            ),
            PanelKeyValueRow(
              icon: Icons.tune_rounded,
              label: l10n.modelSheetTitle,
              value: panelCtx.effectiveModelId ?? 'default',
              onTap: panelCtx.chat.local
                  ? panelCtx.onOpenSettings
                  : () => showModelEffortSheet(
                      context,
                      connection: panelCtx.connection,
                    ),
            ),
            if (panelCtx.onOpenHandoff != null &&
                panelCtx.connection.isSshVerified) ...[
              Divider(
                height: 1,
                indent: 44,
                color: colors.outlineVariant.withValues(alpha: 0.25),
              ),
              PanelKeyValueRow(
                icon: Icons.swap_calls_rounded,
                label: l10n.handoffTitle,
                onTap: () {
                  if (panelCtx.isCompactDrawer) panelCtx.onClose?.call();
                  panelCtx.onOpenHandoff?.call();
                },
              ),
            ],
            if (panelCtx.onOpenExport != null) ...[
              Divider(
                height: 1,
                indent: 44,
                color: colors.outlineVariant.withValues(alpha: 0.25),
              ),
              PanelKeyValueRow(
                icon: Icons.ios_share_rounded,
                label: l10n.exportConversationAction,
                onTap: () {
                  if (panelCtx.isCompactDrawer) panelCtx.onClose?.call();
                  panelCtx.onOpenExport?.call();
                },
              ),
            ],
          ],
        ),

        // Session metadata
        PanelCard(
          title: l10n.sidePanelSessionMetadataHeader,
          children: [
            PanelKeyValueRow(
              icon: Icons.folder_outlined,
              label: l10n.workspaceLabel,
              subtitle: panelCtx.activeCwd,
              monospaceValue: true,
              trailing: PlatformIcon(
                Icons.copy_rounded,
                size: 17,
                color: colors.onSurfaceVariant,
              ),
              onTap: () => _copyWithToast(context, panelCtx.activeCwd),
            ),
            if (conv.remoteSessionId != null &&
                conv.remoteSessionId!.isNotEmpty) ...[
              Divider(
                height: 1,
                indent: 44,
                color: colors.outlineVariant.withValues(alpha: 0.25),
              ),
              PanelKeyValueRow(
                icon: Icons.fingerprint_rounded,
                label: l10n.sidePanelSessionIdLabel,
                subtitle: conv.remoteSessionId!,
                monospaceValue: true,
                trailing: PlatformIcon(
                  Icons.copy_rounded,
                  size: 17,
                  color: colors.onSurfaceVariant,
                ),
                onTap: () => _copyWithToast(context, conv.remoteSessionId!),
              ),
            ],
            if (conv.executable != null && conv.executable!.isNotEmpty) ...[
              Divider(
                height: 1,
                indent: 44,
                color: colors.outlineVariant.withValues(alpha: 0.25),
              ),
              PanelKeyValueRow(
                icon: Icons.terminal_rounded,
                label: l10n.sidePanelCommandLabel,
                subtitle: '${conv.executable} ${conv.args.join(' ')}'.trim(),
                monospaceValue: true,
              ),
            ],
          ],
        ),
        if (panelCtx.chat.quotaTargetFor(conv) case final target?)
          ListenableBuilder(
            listenable: panelCtx.chat.quota,
            builder: (context, _) {
              final snapshot = panelCtx.chat.quota.snapshot(target);
              if (snapshot == null || snapshot.windows.isEmpty) {
                return const SizedBox.shrink();
              }
              return PanelCard(
                title: l10n.quotaDashboardTitle,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: QuotaWindows(snapshot: snapshot),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Changes Pane

class _ChangesPane extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _ChangesPane({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final diffs = panelCtx.metrics.diffs;

    if (diffs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.sidePanelNoChangesYet,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView(
      key: const Key('sidePanelChangesList'),
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      children: [
        PanelCard(
          title: '${l10n.changedFilesCountLabel} (${diffs.length})',
          trailing: Text(
            '+${panelCtx.metrics.totalAddedLines} -${panelCtx.metrics.totalRemovedLines}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          children: [
            for (var i = 0; i < diffs.length; i++) ...[
              PanelKeyValueRow(
                icon: diffs[i].isNew
                    ? Icons.note_add_outlined
                    : Icons.difference_outlined,
                label: _shortFolderName(diffs[i].path),
                subtitle: diffs[i].path,
                value: '+${diffs[i].addedLines} -${diffs[i].removedLines}',
                monospaceValue: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DiffViewerPage(diffs: [diffs[i]]),
                  ),
                ),
              ),
              if (i < diffs.length - 1)
                Divider(
                  height: 1,
                  indent: 44,
                  color: colors.outlineVariant.withValues(alpha: 0.25),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Progress Pane

class _ProgressPane extends StatelessWidget {
  final ChatSidePanelContext panelCtx;

  const _ProgressPane({required this.panelCtx});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final steps = panelCtx.metrics.taskSteps;
    final queued = panelCtx.chat.queuedTurns;
    final pendingPerm = panelCtx.chat.pendingPermission;
    final pendingPlan = panelCtx.chat.pendingPlanReview;

    if (!_hasProgressData(panelCtx)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.sidePanelNoProgressYet,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }

    final done = steps.where((s) => s.status == TaskStepStatus.done).length;

    return ListView(
      key: const Key('sidePanelProgressList'),
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      children: [
        if (pendingPerm != null)
          PanelCard(
            children: [
              PanelKeyValueRow(
                icon: Icons.gpp_maybe_outlined,
                iconColor: Colors.amber.shade700,
                label: l10n.sidePanelPendingApprovalBanner,
                subtitle: pendingPerm.commandOrPath,
                monospaceValue: true,
                onTap: panelCtx.onClose,
              ),
            ],
          ),
        if (pendingPlan != null)
          PanelCard(
            children: [
              PanelKeyValueRow(
                icon: Icons.assignment_outlined,
                iconColor: colors.primary,
                label: l10n.sidePanelPendingPlanBanner,
                subtitle: pendingPlan.title,
                onTap: panelCtx.onClose,
              ),
            ],
          ),
        if (steps.isNotEmpty)
          PanelCard(
            title: l10n.taskTimelineTitle,
            trailing: Text(
              '$done/${steps.length}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                PanelKeyValueRow(
                  icon: switch (steps[i].status) {
                    TaskStepStatus.done => Icons.check_circle_rounded,
                    TaskStepStatus.inProgress => Icons.timelapse_rounded,
                    TaskStepStatus.blocked => Icons.error_outline_rounded,
                    TaskStepStatus.pending =>
                      Icons.radio_button_unchecked_rounded,
                  },
                  iconColor: switch (steps[i].status) {
                    TaskStepStatus.done => Colors.green.shade600,
                    TaskStepStatus.inProgress => colors.primary,
                    TaskStepStatus.blocked => colors.error,
                    TaskStepStatus.pending => colors.onSurfaceVariant,
                  },
                  label: steps[i].title,
                ),
                if (i < steps.length - 1)
                  Divider(
                    height: 1,
                    indent: 44,
                    color: colors.outlineVariant.withValues(alpha: 0.25),
                  ),
              ],
            ],
          ),
        if (queued.isNotEmpty)
          PanelCard(
            title: l10n.sidePanelQueuedTurnsHeader(queued.length),
            children: [
              for (var i = 0; i < queued.length; i++) ...[
                PanelKeyValueRow(
                  icon: Icons.schedule_send_outlined,
                  label: queued[i].text,
                ),
                if (i < queued.length - 1)
                  Divider(
                    height: 1,
                    indent: 44,
                    color: colors.outlineVariant.withValues(alpha: 0.25),
                  ),
              ],
            ],
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Tools & Extensions Pane

class _ToolsPane extends StatelessWidget {
  final ChatSidePanelContext panelCtx;
  final List<ChatSidePanelActionSpec> tools;

  const _ToolsPane({required this.panelCtx, required this.tools});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final visible = tools
        .where((t) => t.isVisible == null || t.isVisible!(panelCtx))
        .toList(growable: false);

    return ListView(
      key: const Key('sidePanelToolsList'),
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      children: [
        if (visible.isNotEmpty)
          PanelCard(
            title: l10n.sidePanelToolsHeader,
            children: [
              for (var i = 0; i < visible.length; i++) ...[
                PanelKeyValueRow(
                  key: Key('sidePanelTool_${visible[i].id}'),
                  icon: visible[i].icon,
                  label: visible[i].labelBuilder(l10n),
                  subtitle: visible[i].subtitleBuilder?.call(l10n, panelCtx),
                  onTap: () => visible[i].onTap(context, panelCtx),
                ),
                if (i < visible.length - 1)
                  Divider(
                    height: 1,
                    indent: 44,
                    color: colors.outlineVariant.withValues(alpha: 0.25),
                  ),
              ],
            ],
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Text(
            l10n.sidePanelShortcutsHint,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
