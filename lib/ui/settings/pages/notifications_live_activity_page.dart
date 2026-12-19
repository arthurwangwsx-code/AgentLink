import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/system_permissions_controller.dart';
import '../../../state/task_alert_coordinator.dart';
import '../../../state/task_alert_prefs_controller.dart';
import '../settings_widgets.dart';

/// Dedicated Notifications & Dynamic Island (iOS Live Activities) configuration
/// page (`设置 -> 通知与灵动岛`) styled with native iOS inset-grouped sections
/// and Cupertino segmented controls.
class NotificationsLiveActivityPage extends StatefulWidget {
  final TaskAlertPrefsController prefs;
  final SystemPermissionsController permissions;
  final TaskAlertCoordinator? coordinator;

  const NotificationsLiveActivityPage({
    super.key,
    required this.prefs,
    required this.permissions,
    this.coordinator,
  });

  @override
  State<NotificationsLiveActivityPage> createState() =>
      _NotificationsLiveActivityPageState();
}

class _NotificationsLiveActivityPageState
    extends State<NotificationsLiveActivityPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.permissions.refresh());
    unawaited(widget.coordinator?.refreshLiveActivitySupport());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.permissions.refresh());
      unawaited(widget.coordinator?.refreshLiveActivitySupport());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handleNotificationsPermissionTap() async {
    final status = widget.permissions.notifications;
    if (status == OsPermissionStatus.granted) return;
    if (status == OsPermissionStatus.permanentlyDenied) {
      await widget.permissions.openAppSettings();
      return;
    }
    final next = await widget.permissions.request('notifications');
    if (next == OsPermissionStatus.permanentlyDenied) {
      await widget.permissions.openAppSettings();
    }
  }

  Future<void> _handleLiveActivityPermissionTap() async {
    final status = widget.permissions.liveActivities;
    if (status == OsPermissionStatus.granted ||
        status == OsPermissionStatus.unsupported) {
      return;
    }
    await widget.permissions.openAppSettings();
  }

  Future<void> _handleSendTestNotification() async {
    final l10n = AppLocalizations.of(context);
    if (widget.permissions.notifications == OsPermissionStatus.denied ||
        widget.permissions.notifications == OsPermissionStatus.unknown) {
      await widget.permissions.request('notifications');
    } else if (widget.permissions.notifications ==
        OsPermissionStatus.permanentlyDenied) {
      await widget.permissions.openAppSettings();
      return;
    }
    await widget.coordinator?.sendTestNotification();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.notifTestSentFeedback)));
  }

  Future<void> _handlePreviewLiveActivity() async {
    final l10n = AppLocalizations.of(context);
    final ok = await widget.coordinator?.previewLiveActivity() ?? false;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? l10n.liveActivityPreviewStartedFeedback
              : l10n.liveActivityPreviewUnavailableFeedback,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SettingsPageScaffold(
      title: l10n.notificationsLiveActivityTitle,
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.prefs, widget.permissions]),
        builder: (context, _) {
          final p = widget.prefs;
          final notifStatus = widget.permissions.notifications;
          final liveStatus = widget.permissions.liveActivities;
          final liveSupported =
              liveStatus != OsPermissionStatus.unsupported &&
              (!kIsWeb &&
                  (theme.platform == TargetPlatform.iOS ||
                      (widget.coordinator?.liveActivitySupported ?? false)));
          final liveDisabledInOs =
              liveSupported && liveStatus == OsPermissionStatus.denied;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              // 1. OS Permissions Overview
              SettingsSectionGroup(
                title: l10n.notifPermSectionTitle,
                children: [
                  _OsStatusRow(
                    key: const Key('notifPerm_notifications'),
                    icon: Icons.notifications_active_outlined,
                    color: IosSettingsColors.red,
                    title: l10n.permAllowNotifications,
                    status: notifStatus,
                    onTap: () => unawaited(_handleNotificationsPermissionTap()),
                  ),
                  _OsStatusRow(
                    key: const Key('notifPerm_liveActivities'),
                    icon: Icons.dynamic_feed_rounded,
                    color: IosSettingsColors.indigo,
                    title: l10n.permAllowLiveActivities,
                    status: liveSupported
                        ? liveStatus
                        : OsPermissionStatus.unsupported,
                    onTap: () => unawaited(_handleLiveActivityPermissionTap()),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. Task Notifications
              SettingsSectionGroup(
                title: l10n.notifTasksSectionTitle,
                children: [
                  SwitchListTile.adaptive(
                    key: const Key('notif_master_switch'),
                    title: Text(l10n.notifMasterTitle),
                    subtitle: Text(l10n.notifMasterDesc),
                    value: p.notificationsEnabled,
                    onChanged: (v) => unawaited(p.setNotificationsEnabled(v)),
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('notif_completed_switch'),
                    title: Text(l10n.notifEventCompletedTitle),
                    subtitle: Text(l10n.notifEventCompletedDesc),
                    value: p.notificationsEnabled && p.notifyOnCompleted,
                    onChanged: p.notificationsEnabled
                        ? (v) => unawaited(p.setNotifyOnCompleted(v))
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('notif_approval_switch'),
                    title: Text(l10n.notifEventApprovalTitle),
                    subtitle: Text(l10n.notifEventApprovalDesc),
                    value: p.notificationsEnabled && p.notifyOnApproval,
                    onChanged: p.notificationsEnabled
                        ? (v) => unawaited(p.setNotifyOnApproval(v))
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('notif_question_plan_switch'),
                    title: Text(l10n.notifEventQuestionPlanTitle),
                    subtitle: Text(l10n.notifEventQuestionPlanDesc),
                    value: p.notificationsEnabled && p.notifyOnQuestionAndPlan,
                    onChanged: p.notificationsEnabled
                        ? (v) => unawaited(p.setNotifyOnQuestionAndPlan(v))
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('notif_failure_switch'),
                    title: Text(l10n.notifEventFailureTitle),
                    subtitle: Text(l10n.notifEventFailureDesc),
                    value: p.notificationsEnabled && p.notifyOnFailure,
                    onChanged: p.notificationsEnabled
                        ? (v) => unawaited(p.setNotifyOnFailure(v))
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('notif_other_chat_switch'),
                    title: Text(l10n.notifOtherChatTitle),
                    subtitle: Text(l10n.notifOtherChatDesc),
                    value: p.notificationsEnabled && p.notifyWhenOtherChatActive,
                    onChanged: p.notificationsEnabled
                        ? (v) => unawaited(p.setNotifyWhenOtherChatActive(v))
                        : null,
                  ),
                  IosSegmentedRow<int>(
                    key: const Key('notif_min_duration_row'),
                    title: l10n.notifMinDurationTitle,
                    subtitle: l10n.notifMinDurationDesc,
                    enabled: p.notificationsEnabled && p.notifyOnCompleted,
                    selected: p.minCompletedDurationSec,
                    options: [
                      for (final sec
                          in TaskAlertPrefsController.completedDurationOptions)
                        (
                          sec,
                          sec == 0
                              ? l10n.notifMinDurationImmediate
                              : l10n.notifMinDurationSeconds(sec),
                        ),
                    ],
                    onChanged: (v) =>
                        unawaited(p.setMinCompletedDurationSec(v)),
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('notif_sound_switch'),
                    title: Text(l10n.notifSoundTitle),
                    subtitle: Text(l10n.notifSoundDesc),
                    value: p.notificationsEnabled && p.notificationSoundEnabled,
                    onChanged: p.notificationsEnabled
                        ? (v) => unawaited(p.setNotificationSoundEnabled(v))
                        : null,
                  ),
                  IosSegmentedRow<NotificationPrivacyMode>(
                    key: const Key('notif_privacy_row'),
                    title: l10n.notifPrivacyTitle,
                    enabled: p.notificationsEnabled,
                    selected: p.notificationPrivacyMode,
                    options: [
                      (
                        NotificationPrivacyMode.summary,
                        l10n.notifPrivacySummary,
                      ),
                      (
                        NotificationPrivacyMode.statusOnly,
                        l10n.notifPrivacyStatusOnly,
                      ),
                    ],
                    onChanged: (v) =>
                        unawaited(p.setNotificationPrivacyMode(v)),
                  ),
                  ListTile(
                    key: const Key('notif_send_test_button'),
                    leading: Icon(
                      Icons.send_rounded,
                      color: p.notificationsEnabled
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    title: Text(
                      l10n.notifTestButtonTitle,
                      style: TextStyle(
                        color: p.notificationsEnabled
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    enabled: p.notificationsEnabled,
                    onTap: p.notificationsEnabled
                        ? () => unawaited(_handleSendTestNotification())
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 3. Dynamic Island & Live Activities
              SettingsSectionGroup(
                title: l10n.liveActivitySectionTitle,
                children: [
                  if (!liveSupported)
                    ListTile(
                      key: const Key('liveActivity_unsupported_hint'),
                      leading: Icon(
                        Icons.info_outline_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                      title: Text(
                        l10n.liveActivityUnsupportedHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (liveDisabledInOs)
                    ListTile(
                      key: const Key('liveActivity_disabled_os_hint'),
                      leading: const Icon(
                        Icons.warning_amber_rounded,
                        color: IosSettingsColors.orange,
                      ),
                      title: Text(
                        l10n.liveActivityDisabledInOsHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => unawaited(_handleLiveActivityPermissionTap()),
                    ),
                  SwitchListTile.adaptive(
                    key: const Key('liveActivity_master_switch'),
                    title: Text(l10n.liveActivityMasterTitle),
                    subtitle: Text(l10n.liveActivityMasterDesc),
                    value: liveSupported && p.liveActivityEnabled,
                    onChanged: liveSupported
                        ? (v) => unawaited(p.setLiveActivityEnabled(v))
                        : null,
                  ),
                  IosSegmentedRow<LiveActivityDetailMode>(
                    key: const Key('liveActivity_detail_row'),
                    title: l10n.liveActivityDetailTitle,
                    enabled: liveSupported && p.liveActivityEnabled,
                    selected: p.liveActivityDetailMode,
                    options: [
                      (
                        LiveActivityDetailMode.stepDetail,
                        l10n.liveActivityDetailSteps,
                      ),
                      (
                        LiveActivityDetailMode.statusOnly,
                        l10n.liveActivityDetailStatusOnly,
                      ),
                    ],
                    onChanged: (v) => unawaited(p.setLiveActivityDetailMode(v)),
                  ),
                  IosSegmentedRow<LiveActivityDismissalPolicy>(
                    key: const Key('liveActivity_dismissal_row'),
                    title: l10n.liveActivityDismissalTitle,
                    enabled: liveSupported && p.liveActivityEnabled,
                    selected: p.liveActivityDismissalPolicy,
                    options: [
                      (
                        LiveActivityDismissalPolicy.immediate,
                        l10n.liveActivityDismissImmediate,
                      ),
                      (
                        LiveActivityDismissalPolicy.after15s,
                        l10n.liveActivityDismissAfterSec(15),
                      ),
                      (
                        LiveActivityDismissalPolicy.after30s,
                        l10n.liveActivityDismissAfterSec(30),
                      ),
                      (
                        LiveActivityDismissalPolicy.manual,
                        l10n.liveActivityDismissManual,
                      ),
                    ],
                    onChanged: (v) =>
                        unawaited(p.setLiveActivityDismissalPolicy(v)),
                  ),
                  ListTile(
                    key: const Key('liveActivity_preview_button'),
                    leading: Icon(
                      Icons.play_circle_outline_rounded,
                      color: liveSupported && p.liveActivityEnabled
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    title: Text(
                      l10n.liveActivityPreviewButtonTitle,
                      style: TextStyle(
                        color: liveSupported && p.liveActivityEnabled
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    enabled: liveSupported && p.liveActivityEnabled,
                    onTap: liveSupported && p.liveActivityEnabled
                        ? () => unawaited(_handlePreviewLiveActivity())
                        : null,
                  ),
                ],
              ),
              IosSettingsFooter(l10n.liveActivityBackgroundNote),
            ],
          );
        },
      ),
    );
  }
}

class _OsStatusRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final OsPermissionStatus status;
  final VoidCallback onTap;

  const _OsStatusRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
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
    final statusText = switch (status) {
      OsPermissionStatus.granted => l10n.permStatusEnabled,
      OsPermissionStatus.unsupported => l10n.permStatusUnsupported,
      _ => l10n.permStatusDisabled,
    };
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
        title,
        style: Theme.of(
          context,
        ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            statusText,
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
