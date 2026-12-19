import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/system_permissions_controller.dart';

/// Dedicated System Permissions center (`设置 -> 系统权限`) matching the clean
/// feature-grouped layout: Reply alerts (Notifications) and Voice input (Mic),
/// auto-refreshing whenever returning from OS Settings.
class SystemPermissionsPage extends StatefulWidget {
  final SystemPermissionsController controller;

  const SystemPermissionsPage({super.key, required this.controller});

  @override
  State<SystemPermissionsPage> createState() => _SystemPermissionsPageState();
}

class _SystemPermissionsPageState extends State<SystemPermissionsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.controller.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handleTap(String kind, OsPermissionStatus status) async {
    if (status == OsPermissionStatus.granted ||
        status == OsPermissionStatus.unsupported) {
      return;
    }
    if (kind == 'liveActivities' ||
        status == OsPermissionStatus.permanentlyDenied) {
      await widget.controller.openAppSettings();
      return;
    }
    final next = await widget.controller.request(kind);
    if (next == OsPermissionStatus.permanentlyDenied) {
      await widget.controller.openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            color: dark
                ? Colors.white.withValues(alpha: 0.07)
                : colors.surfaceContainerHigh,
            shape: CircleBorder(
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.35),
                width: 0.6,
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).maybePop(),
              child: const Icon(Icons.arrow_back_rounded, size: 20),
            ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final notif = widget.controller.notifications;
          final live = widget.controller.liveActivities;
          final mic = widget.controller.microphone;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 32),
            children: [
              Text(
                l10n.systemPermissionsTitle,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.systemPermissionsSubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 22),
              _PermissionSection(
                title: l10n.permGroupAlerts,
                child: Column(
                  children: [
                    _PermissionRow(
                      key: const Key('sysPerm_notifications'),
                      icon: Icons.notifications_none_rounded,
                      label: l10n.permAllowNotifications,
                      status: notif,
                      onTap: () =>
                          unawaited(_handleTap('notifications', notif)),
                    ),
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: colors.outlineVariant.withValues(alpha: 0.25),
                    ),
                    _PermissionRow(
                      key: const Key('sysPerm_liveActivities'),
                      icon: Icons.dynamic_feed_rounded,
                      label: l10n.permAllowLiveActivities,
                      status: live,
                      onTap: () =>
                          unawaited(_handleTap('liveActivities', live)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _PermissionSection(
                title: l10n.permGroupVoice,
                child: _PermissionRow(
                  key: const Key('sysPerm_microphone'),
                  icon: Icons.mic_none_rounded,
                  label: l10n.permAllowMicrophone,
                  status: mic,
                  onTap: () => unawaited(_handleTap('microphone', mic)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PermissionSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _PermissionSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Material(
          color: dark
              ? Colors.white.withValues(alpha: 0.055)
              : colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: colors.outlineVariant.withValues(alpha: dark ? 0.25 : 0.45),
              width: 0.7,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ],
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final OsPermissionStatus status;
  final VoidCallback onTap;

  const _PermissionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.status,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final granted = status == OsPermissionStatus.granted;
    final unsupported = status == OsPermissionStatus.unsupported;
    return InkWell(
      onTap: granted || unsupported ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Row(
          children: [
            Icon(icon, size: 22, color: colors.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              granted
                  ? l10n.permStatusEnabled
                  : unsupported
                  ? l10n.permStatusUnsupported
                  : l10n.permStatusDisabled,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: granted
                    ? colors.onSurfaceVariant
                    : unsupported
                    ? colors.outline
                    : Colors.amber.shade400,
                fontWeight: granted || unsupported
                    ? FontWeight.w400
                    : FontWeight.w600,
              ),
            ),
            if (!granted && !unsupported) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
