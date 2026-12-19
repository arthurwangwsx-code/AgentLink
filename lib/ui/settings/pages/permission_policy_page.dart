import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/permission_policy_controller.dart';
import '../settings_widgets.dart';

class PermissionPolicyPage extends StatelessWidget {
  final PermissionPolicyController controller;

  const PermissionPolicyPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final current = controller.policy;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryPermissionPolicy)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                SettingsSectionGroup(
                  title: l10n.settingsEntryPermissionPolicy,
                  children: [
                    SettingsRadioRow(
                      key: const Key('permPolicy_ask'),
                      title: l10n.permissionPolicyAsk,
                      subtitle: l10n.permissionPolicyAskDesc,
                      selected: current == GlobalPermissionPolicy.ask,
                      onTap: () =>
                          controller.setPolicy(GlobalPermissionPolicy.ask),
                    ),
                    SettingsRadioRow(
                      key: const Key('permPolicy_auto_approve'),
                      title: l10n.permissionPolicyAuto,
                      subtitle: l10n.permissionPolicyAutoDesc,
                      selected: current == GlobalPermissionPolicy.autoApprove,
                      onTap: () => controller.setPolicy(
                        GlobalPermissionPolicy.autoApprove,
                      ),
                    ),
                    SettingsRadioRow(
                      key: const Key('permPolicy_strict_deny'),
                      title: l10n.permissionPolicyStrictDeny,
                      subtitle: l10n.permissionPolicyStrictDenyDesc,
                      selected: current == GlobalPermissionPolicy.strictDeny,
                      onTap: () => controller.setPolicy(
                        GlobalPermissionPolicy.strictDeny,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    l10n.permissionPolicyPageHint,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
