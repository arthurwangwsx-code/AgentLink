import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';

/// Scenario-based setup guide & interactive Connection Doctor with one-tap
/// copyable shell commands for macOS / Linux SSH, Tailscale, Agent CLIs, and
/// troubleshooting.
class QuickStartGuidePage extends StatefulWidget {
  final String? initialErrorStage;
  final int initialTabIndex;

  const QuickStartGuidePage({
    super.key,
    this.initialErrorStage,
    this.initialTabIndex = 0,
  });

  @override
  State<QuickStartGuidePage> createState() => _QuickStartGuidePageState();
}

class _QuickStartGuidePageState extends State<QuickStartGuidePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    final startTab = widget.initialErrorStage != null
        ? 3
        : widget.initialTabIndex.clamp(0, 3);
    _tabs = TabController(length: 4, vsync: this, initialIndex: startTab);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _copyCommand(BuildContext context, String command) {
    final l10n = AppLocalizations.of(context);
    Clipboard.setData(ClipboardData(text: command));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.commandCopiedNotice)));
  }

  bool _matchesStage(Set<String> stages) =>
      widget.initialErrorStage != null &&
      stages.contains(widget.initialErrorStage);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.quickStartGuideTitle),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: l10n.guideTabSsh),
            Tab(text: l10n.guideTabAgents),
            Tab(text: l10n.guideTabTips),
            Tab(key: const Key('guideTabDoctor'), text: l10n.guideTabDoctor),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabs,
          children: [
            _buildSshTab(context, l10n),
            _buildAgentsTab(context, l10n),
            _buildTipsTab(context, l10n),
            _buildDoctorTab(context, l10n),
          ],
        ),
      ),
    );
  }

  Widget _buildSshTab(BuildContext context, AppLocalizations l10n) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _GuideCard(
          icon: Icons.laptop_mac_rounded,
          title: l10n.guideMacSshTitle,
          body: l10n.guideMacSshBody,
          command: 'sudo systemsetup -getremotelogin',
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          icon: Icons.dns_outlined,
          title: l10n.guideLinuxSshTitle,
          body: l10n.guideLinuxSshBody,
          command: 'sudo apt update && sudo apt install -y openssh-server && sudo systemctl enable --now ssh',
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          icon: Icons.vpn_lock_rounded,
          title: l10n.guideTailscaleTitle,
          body: l10n.guideTailscaleBody,
          command: 'tailscale ip -4',
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          icon: Icons.key_rounded,
          title: l10n.guideKeyAuthTitle,
          body: l10n.guideKeyAuthBody,
          command: 'chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys',
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
      ],
    );
  }

  Widget _buildAgentsTab(BuildContext context, AppLocalizations l10n) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _GuideCard(
          icon: Icons.auto_awesome_outlined,
          title: l10n.guideAgentsCheckTitle,
          body: l10n.guideAgentsCheckBody,
          command: 'for bin in codex claude openclaw hermes agy; do echo "\$bin: \$(command -v \$bin || echo not-found)"; done',
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          icon: Icons.route_rounded,
          title: l10n.guidePathTipTitle,
          body: l10n.guidePathTipBody,
          command: 'echo \$PATH',
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
      ],
    );
  }

  Widget _buildTipsTab(BuildContext context, AppLocalizations l10n) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _GuideCard(
          icon: Icons.swipe_rounded,
          title: l10n.guideGesturesTitle,
          body: l10n.guideGesturesBody,
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
      ],
    );
  }

  Widget _buildDoctorTab(BuildContext context, AppLocalizations l10n) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.doctorHeaderTitle,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.doctorHeaderSubtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        _GuideCard(
          key: const Key('doctorCard_network'),
          icon: Icons.wifi_off_rounded,
          title: l10n.doctorNetworkTitle,
          body: l10n.doctorNetworkFix,
          command: 'tailscale status && nc -zv 127.0.0.1 22',
          highlighted: _matchesStage({'network', 'handshake', 'closed'}),
          highlightLabel: l10n.doctorCurrentIssueTag,
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          key: const Key('doctorCard_auth'),
          icon: Icons.lock_person_outlined,
          title: l10n.doctorAuthTitle,
          body: l10n.doctorAuthFix,
          command: 'ls -ld ~/.ssh ~/.ssh/authorized_keys',
          highlighted: _matchesStage({'authentication', 'privateKeyInvalid'}),
          highlightLabel: l10n.doctorCurrentIssueTag,
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          key: const Key('doctorCard_fingerprint'),
          icon: Icons.verified_user_outlined,
          title: l10n.doctorFingerprintTitle,
          body: l10n.doctorFingerprintFix,
          command: 'ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256',
          highlighted: _matchesStage({'unverified', 'mismatch', 'pin'}),
          highlightLabel: l10n.doctorCurrentIssueTag,
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
        const SizedBox(height: 12),
        _GuideCard(
          key: const Key('doctorCard_discovery'),
          icon: Icons.search_off_rounded,
          title: l10n.doctorDiscoveryTitle,
          body: l10n.doctorDiscoveryFix,
          command: 'which codex claude openclaw hermes agy',
          highlighted: _matchesStage({'discovery', 'agent'}),
          highlightLabel: l10n.doctorCurrentIssueTag,
          onCopy: (cmd) => _copyCommand(context, cmd),
        ),
      ],
    );
  }
}

class _GuideCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final String? command;
  final bool highlighted;
  final String? highlightLabel;
  final ValueChanged<String> onCopy;

  const _GuideCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.command,
    this.highlighted = false,
    this.highlightLabel,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: highlighted
            ? BorderSide(color: colors.error, width: 1.5)
            : BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.35),
                width: 0.7,
              ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: highlighted ? colors.error : colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (highlighted && highlightLabel != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      highlightLabel!,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onErrorContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (command != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        command!,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: l10n.copyCommandAction,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      onPressed: () => onCopy(command!),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
