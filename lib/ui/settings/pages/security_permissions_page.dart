import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/command_policy_engine.dart';
import '../../../state/permission_policy_controller.dart';
import '../../../state/chat_controller.dart';
import '../../chat/session_access.dart';
import 'local_controls.dart';
import '../../../state/system_permissions_controller.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'command_rules_page.dart';

/// Unified Security & Permissions center (`设置 -> 权限与安全`) bringing
/// Agent execution policies, command protection rules/audit, and iOS/OS system
/// permissions into one coherent Apple inset-grouped page.
class SecurityPermissionsPage extends StatefulWidget {
  final ChatController? chat;
  final PermissionPolicyController permissionPolicy;
  final CommandPolicyEngine commandPolicy;
  final SystemPermissionsController systemPermissions;

  const SecurityPermissionsPage({
    super.key,
    this.chat,
    required this.permissionPolicy,
    required this.commandPolicy,
    required this.systemPermissions,
  });

  @override
  State<SecurityPermissionsPage> createState() =>
      _SecurityPermissionsPageState();
}

class _SecurityPermissionsPageState extends State<SecurityPermissionsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.systemPermissions.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.systemPermissions.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handleOsPermissionTap(
    String kind,
    OsPermissionStatus status,
  ) async {
    if (status == OsPermissionStatus.granted ||
        status == OsPermissionStatus.unsupported) {
      return;
    }
    if (kind == 'liveActivities' ||
        status == OsPermissionStatus.permanentlyDenied) {
      await widget.systemPermissions.openAppSettings();
      return;
    }
    final next = await widget.systemPermissions.request(kind);
    if (next == OsPermissionStatus.permanentlyDenied) {
      await widget.systemPermissions.openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SettingsPageScaffold(
      title: l10n.settingsEntrySecurityPermissions,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.permissionPolicy,
          widget.commandPolicy,
          widget.systemPermissions,
        ]),
        builder: (context, _) {
          final current = widget.permissionPolicy.policy;
          final ruleCount = widget.commandPolicy.customRules.length;
          final notif = widget.systemPermissions.notifications;
          final live = widget.systemPermissions.liveActivities;
          final mic = widget.systemPermissions.microphone;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              // 1. Agent Tool Execution Policy & Command Rules
              SettingsSectionGroup(
                title: l10n.securitySectionAgentExecution,
                children: [
                  SettingsRadioRow(
                    key: const Key('permPolicy_ask'),
                    title: l10n.permissionPolicyAsk,
                    subtitle: l10n.permissionPolicyAskDesc,
                    selected: current == GlobalPermissionPolicy.ask,
                    onTap: () => widget.permissionPolicy.setPolicy(
                      GlobalPermissionPolicy.ask,
                    ),
                  ),
                  SettingsRadioRow(
                    key: const Key('permPolicy_auto_approve'),
                    title: localText(context, "智能批准", "Smart approval"),
                    subtitle: localText(
                      context,
                      "仅自动批准可识别的低风险只读请求",
                      "Only recognized low-risk reads are auto-approved",
                    ),
                    selected: current == GlobalPermissionPolicy.autoApprove,
                    onTap: () => widget.permissionPolicy.setPolicy(
                      GlobalPermissionPolicy.autoApprove,
                    ),
                  ),
                  SettingsRadioRow(
                    key: const Key('permPolicy_strict_deny'),
                    title: l10n.permissionPolicyStrictDeny,
                    subtitle: l10n.permissionPolicyStrictDenyDesc,
                    selected: current == GlobalPermissionPolicy.strictDeny,
                    onTap: () => widget.permissionPolicy.setPolicy(
                      GlobalPermissionPolicy.strictDeny,
                    ),
                  ),
                  SettingsNavRow(
                    key: const Key('security_entry_commandRules'),
                    icon: Icons.gpp_good_outlined,
                    iconColor: IosSettingsColors.green,
                    title: l10n.commandRulesTitle,
                    subtitle: l10n.securityCommandRulesCount(ruleCount),
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      CommandRulesPage(engine: widget.commandPolicy),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              if (widget.chat?.activeConversation != null)
                ListTile(
                  leading: const Icon(Icons.shield_outlined),
                  title: Text(localText(context, '当前会话权限', 'Session access')),
                  onTap: () => sessionAccess(context, widget.chat!),
                ),
              // 2. Device / OS System Permissions
              SettingsSectionGroup(
                title: l10n.securitySectionDevicePermissions,
                children: [
                  _UnifiedPermissionRow(
                    key: const Key('sysPerm_notifications'),
                    icon: Icons.notifications_none_rounded,
                    color: IosSettingsColors.red,
                    label: l10n.permAllowNotifications,
                    status: notif,
                    onTap: () => unawaited(
                      _handleOsPermissionTap('notifications', notif),
                    ),
                  ),
                  _UnifiedPermissionRow(
                    key: const Key('sysPerm_liveActivities'),
                    icon: Icons.dynamic_feed_rounded,
                    color: IosSettingsColors.indigo,
                    label: l10n.permAllowLiveActivities,
                    status: live,
                    onTap: () => unawaited(
                      _handleOsPermissionTap('liveActivities', live),
                    ),
                  ),
                  _UnifiedPermissionRow(
                    key: const Key('sysPerm_microphone'),
                    icon: Icons.mic_none_rounded,
                    color: IosSettingsColors.orange,
                    label: l10n.permAllowMicrophone,
                    status: mic,
                    onTap: () =>
                        unawaited(_handleOsPermissionTap('microphone', mic)),
                  ),
                ],
              ),
              IosSettingsFooter(l10n.systemPermissionsSubtitle),
            ],
          );
        },
      ),
    );
  }
}

class _UnifiedPermissionRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final OsPermissionStatus status;
  final VoidCallback onTap;

  const _UnifiedPermissionRow({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.status,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final granted = status == OsPermissionStatus.granted;
    final unsupported = status == OsPermissionStatus.unsupported;
    final text = granted
        ? l10n.permStatusEnabled
        : unsupported
        ? l10n.permStatusUnsupported
        : l10n.permStatusDisabled;
    final statusColor = granted
        ? colors.onSurfaceVariant
        : unsupported
        ? colors.outline
        : IosSettingsColors.orange;

    return ListTile(
      minLeadingWidth: ios ? 30 : null,
      horizontalTitleGap: ios ? 12 : null,
      contentPadding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: ios ? 0 : 4,
      ),
      leading: IosLeadingBadge(icon: icon, color: color),
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(fontWeight: FontWeight.w500),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: statusColor,
              fontWeight: granted || unsupported
                  ? FontWeight.w400
                  : FontWeight.w600,
            ),
          ),
          if (!granted && !unsupported) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: colors.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ],
        ],
      ),
      onTap: granted || unsupported ? null : onTap,
    );
  }
}
