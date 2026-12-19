import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/interface_prefs_controller.dart';
import 'chat_permission_sheet.dart';

/// Time-of-day localized greeting (`早上好` / `中午好` / `下午好` / `晚上好` / `夜深了`).
String greetingForTime(DateTime now, AppLocalizations l10n) {
  final h = now.hour;
  if (h >= 5 && h < 11) return l10n.greetingMorning;
  if (h >= 11 && h < 13) return l10n.greetingNoon;
  if (h >= 13 && h < 18) return l10n.greetingAfternoon;
  if (h >= 18 && h < 23) return l10n.greetingEvening;
  return l10n.greetingNight;
}

/// Welcome Hero canvas matching the target mobile aesthetic:
/// - Subtle brand emblem + dynamic time-of-day greeting (`夜深了` / `今天想做点什么？`)
/// - 3 quiet inline chips: Agent selector, Collaboration mode, Per-chat permission
/// - 2×2 tinted-icon starter cards
/// - Rotating interactive tips bar below the cards
class EmptyChatActions extends StatefulWidget {
  final String title;
  final String subtitle;
  final String actionLabel;
  final bool showConnectAction;
  final VoidCallback onConnectAction;
  final String? hostLabel;
  final String? workspacePath;
  final String? agentLabel;
  final String? localMode;
  final String? accessTitle;
  final bool sshBound;
  final ChatCollabMode collabMode;
  final ChatPermissionPreset permissionPreset;
  final VoidCallback? onTapAgentChip;
  final VoidCallback? onTapModeChip;
  final VoidCallback? onTapPermissionChip;
  final VoidCallback? onStartDemo;
  final VoidCallback? onOpenGuide;
  final ValueChanged<String>? onPickStarterPrompt;
  final DateTime? nowOverride;

  const EmptyChatActions({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.showConnectAction,
    required this.onConnectAction,
    this.hostLabel,
    this.workspacePath,
    this.agentLabel,
    this.localMode,
    this.accessTitle,
    this.sshBound = false,
    this.collabMode = ChatCollabMode.standard,
    this.permissionPreset = ChatPermissionPreset.workspaceEdit,
    this.onTapAgentChip,
    this.onTapModeChip,
    this.onTapPermissionChip,
    this.onStartDemo,
    this.onOpenGuide,
    this.onPickStarterPrompt,
    this.nowOverride,
  });

  @override
  State<EmptyChatActions> createState() => _EmptyChatActionsState();
}

class _EmptyChatActionsState extends State<EmptyChatActions> {
  int _tipIndex = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final greeting = greetingForTime(
      widget.nowOverride ?? DateTime.now(),
      l10n,
    );
    final tips = [
      l10n.tipPasteImage,
      l10n.tipConcurrentChats,
      l10n.tipSwipeQuickPanel,
      l10n.tipSlashCommands,
    ];
    String tr(String zh, String en) =>
        l10n.localeName.startsWith('zh') ? zh : en;
    final starters = widget.localMode != null && !widget.sshBound
        ? [
            (
              Icons.chat_bubble_outline_rounded,
              const Color(0xFF4ADE80),
              tr('自由问答', 'Ask anything'),
              tr('梳理想法和问题', 'Explore an idea'),
              tr('帮我梳理这个问题：', 'Help me think through this problem: '),
            ),
            (
              Icons.description_outlined,
              const Color(0xFFA78BFA),
              tr('分析资料', 'Analyze'),
              tr('添加图片或文本文件', 'Attach images or text'),
              tr(
                '请总结附件并列出关键点。',
                'Summarize the attachment and list key points.',
              ),
            ),
            (
              Icons.terminal_rounded,
              const Color(0xFFFBBF24),
              tr('连接服务器', 'Connect SSH'),
              tr('选择主机与工作区', 'Choose a workspace'),
              '',
            ),
            (
              Icons.code_rounded,
              const Color(0xFF60A5FA),
              tr('编写代码', 'Write code'),
              tr('描述目标和语言', 'Describe the task'),
              tr('请帮我编写一个脚本，用来', 'Write a script that '),
            ),
          ]
        : [
            (
              Icons.folder_outlined,
              const Color(0xFF4ADE80),
              l10n.starterWorkspaceTitle,
              l10n.starterWorkspaceSubtitle,
              l10n.starterRepoOverview,
            ),
            (
              Icons.code_rounded,
              const Color(0xFFA78BFA),
              l10n.starterScriptTitle,
              l10n.starterScriptSubtitle,
              'Write a short word-frequency script in this workspace and run it once.',
            ),
            (
              Icons.terminal_rounded,
              const Color(0xFFFBBF24),
              l10n.starterProjectTitle,
              l10n.starterProjectSubtitle,
              'Scaffold a clean minimal Node.js project with unit tests in this workspace.',
            ),
            (
              Icons.lightbulb_outline_rounded,
              const Color(0xFF60A5FA),
              l10n.starterGitTitle,
              l10n.starterGitSubtitle,
              'Explain git rebase vs git merge clearly with practical workflow examples.',
            ),
          ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 32,
                color: colors.primary.withValues(alpha: 0.72),
              ),
              const SizedBox(height: 12),
              Text(
                greeting,
                key: const Key('heroGreeting'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0.3),
              ),
              const SizedBox(height: 6),
              Text(
                widget.showConnectAction ? widget.subtitle : l10n.heroSubtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 14),

              // 3 quiet inline chips: Agent / Mode / Permission
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _QuietHeroChip(
                    key: const Key('heroAgentChip'),
                    icon: Icons.memory_rounded,
                    label: widget.agentLabel ?? 'Agent',
                    onTap: widget.onTapAgentChip,
                  ),
                  _QuietHeroChip(
                    key: const Key('heroModeChip'),
                    icon: Icons.build_outlined,
                    label: widget.localMode == 'plain'
                        ? tr('仅问答', 'Chat')
                        : widget.localMode == 'plan'
                        ? tr('规划', 'Plan')
                        : chatCollabModeLabel(l10n, widget.collabMode),
                    onTap: widget.onTapModeChip,
                  ),
                  _QuietHeroChip(
                    key: const Key('heroPermissionChip'),
                    icon:
                        widget.permissionPreset ==
                            ChatPermissionPreset.fullAccess
                        ? Icons.gpp_maybe_outlined
                        : Icons.shield_outlined,
                    label:
                        widget.accessTitle ??
                        (widget.localMode == null
                            ? chatPermissionLabel(l10n, widget.permissionPreset)
                            : !widget.sshBound
                            ? tr('未绑定主机', 'No SSH')
                            : widget.permissionPreset ==
                                  ChatPermissionPreset.readOnly
                            ? tr('只读', 'Read only')
                            : tr('逐次确认', 'Ask each time')),
                    onTap: widget.onTapPermissionChip,
                  ),
                ],
              ),

              if (widget.showConnectAction) ...[
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: widget.onConnectAction,
                  icon: const Icon(Icons.cable_rounded, size: 18),
                  label: Text(widget.actionLabel),
                ),
                if (widget.onStartDemo != null ||
                    widget.onOpenGuide != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      if (widget.onStartDemo != null)
                        OutlinedButton.icon(
                          key: const Key('emptyStartDemoButton'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: widget.onStartDemo,
                          icon: const Icon(
                            Icons.play_circle_outline_rounded,
                            size: 16,
                          ),
                          label: Text(l10n.onboardingTryDemoAction),
                        ),
                      if (widget.onOpenGuide != null)
                        TextButton.icon(
                          key: const Key('emptyOpenGuideButton'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: widget.onOpenGuide,
                          icon: const Icon(Icons.menu_book_outlined, size: 16),
                          label: Text(l10n.onboardingOpenGuideAction),
                        ),
                    ],
                  ),
                ],
              ],

              const SizedBox(height: 22),

              // 2×2 Starter Action Cards Grid
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: starters.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2.15,
                ),
                itemBuilder: (context, index) {
                  final (icon, tint, cardTitle, cardSub, prompt) =
                      starters[index];
                  return Material(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.048)
                        : colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(
                        color: colors.outlineVariant.withValues(
                          alpha: dark ? 0.22 : 0.45,
                        ),
                        width: 0.7,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.onPickStarterPrompt != null
                          ? () => widget.onPickStarterPrompt!(prompt)
                          : widget.onConnectAction,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: tint.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(icon, size: 18, color: tint),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cardTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    cardSub,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 14),

              // Rotating Tip Bar
              InkWell(
                key: const Key('heroTipRow'),
                borderRadius: BorderRadius.circular(12),
                onTap: () =>
                    setState(() => _tipIndex = (_tipIndex + 1) % tips.length),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 15,
                        color: Colors.amber.shade400,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tips[_tipIndex % tips.length],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuietHeroChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _QuietHeroChip({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: colors.onSurfaceVariant),
            const SizedBox(width: 5),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 15,
                color: colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
