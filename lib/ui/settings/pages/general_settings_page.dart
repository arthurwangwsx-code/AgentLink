import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/interface_prefs_controller.dart';
import '../settings_registry.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';

/// Focused General Settings hub (`设置 -> 通用`) consolidating everyday
/// app-level preferences in an Apple iOS inset-grouped layout.
class GeneralSettingsPage extends StatelessWidget {
  final SettingsDependencies deps;

  const GeneralSettingsPage({super.key, required this.deps});

  Future<void> _confirmResetDefaults(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.generalResetDefaultsConfirmTitle),
        content: Text(l10n.generalResetDefaultsConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            key: const Key('general_reset_confirm_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.generalResetDefaultsAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await deps.themeController.reset();
    await deps.localeController.setLocaleCode(null);
    await deps.interfacePrefs?.resetDefaults();
    await deps.workstationPrefs?.resetDefaults();
    await deps.taskAlertPrefs?.resetDefaults();
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.generalResetDefaultsDone)));
  }

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[
      deps.themeController,
      deps.localeController,
      if (deps.interfacePrefs != null) deps.interfacePrefs!,
      if (deps.workstationPrefs != null) deps.workstationPrefs!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final colors = Theme.of(context).colorScheme;
        final appearanceSummary = switch (deps.themeController.selectionCode) {
          'light' => l10n.themeLight,
          'dark' => l10n.themeDark,
          _ => l10n.themeSystem,
        };
        final languageSummary = switch (deps.localeController.selectionCode) {
          'zh' => l10n.languageChinese,
          'en' => l10n.languageEnglish,
          _ => l10n.languageSystem,
        };
        final iface = deps.interfacePrefs;
        final ws = deps.workstationPrefs;

        return SettingsPageScaffold(
          title: l10n.generalPageTitle,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              // 1. Display & Interaction
              SettingsSectionGroup(
                title: l10n.generalSectionDisplay,
                children: [
                  SettingsNavRow(
                    key: const Key('general_entry_appearance'),
                    icon: Icons.palette_outlined,
                    iconColor: IosSettingsColors.blue,
                    title: l10n.settingsEntryAppearance,
                    subtitle: appearanceSummary,
                    onTap: () => SettingsRouter.open(
                      context,
                      deps,
                      route: SettingsRouteId.appearance,
                    ),
                  ),
                  SettingsNavRow(
                    key: const Key('general_entry_language'),
                    icon: Icons.translate_rounded,
                    iconColor: IosSettingsColors.indigo,
                    title: l10n.settingsEntryLanguage,
                    subtitle: languageSummary,
                    onTap: () => SettingsRouter.open(
                      context,
                      deps,
                      route: SettingsRouteId.language,
                    ),
                  ),
                  SettingsNavRow(
                    key: const Key('general_entry_interface'),
                    icon: Icons.tune_rounded,
                    iconColor: IosSettingsColors.purple,
                    title: l10n.interfaceSettingsTitle,
                    subtitle: l10n.interfaceSettingsSubtitle,
                    onTap: () => SettingsRouter.open(
                      context,
                      deps,
                      route: SettingsRouteId.interfaceSettings,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. Input & Sending
              if (ws != null || iface != null) ...[
                SettingsSectionGroup(
                  title: l10n.generalSectionInput,
                  children: [
                    if (ws != null)
                      SwitchListTile.adaptive(
                        key: const Key('general_hardware_enter_switch'),
                        title: Text(l10n.hardwareEnterSendsTitle),
                        subtitle: Text(l10n.hardwareEnterSendsDesc),
                        value: ws.hardwareEnterSends,
                        onChanged: (v) =>
                            unawaited(ws.setHardwareEnterSends(v)),
                      ),
                    if (iface != null)
                      SwitchListTile.adaptive(
                        key: const Key('general_dismiss_keyboard_switch'),
                        title: Text(l10n.dismissKeyboardOnSend),
                        value: iface.dismissKeyboardOnSend,
                        onChanged: (v) =>
                            unawaited(iface.setDismissKeyboardOnSend(v)),
                      ),
                    if (iface != null)
                      IosSegmentedRow<BusySendMode>(
                        key: const Key('general_busy_send_mode'),
                        title: l10n.busySendModeTitle,
                        subtitle: l10n.busySendModeDesc,
                        selected: iface.busySendMode,
                        options: [
                          (BusySendMode.queue, l10n.busySendQueue),
                          (BusySendMode.steer, l10n.busySendSteer),
                        ],
                        onChanged: (v) => unawaited(iface.setBusySendMode(v)),
                      ),
                    if (iface != null)
                      IosSegmentedRow<LinkOpenMode>(
                        key: const Key('general_link_open_mode'),
                        title: l10n.linkOpenModeTitle,
                        selected: iface.linkOpenMode,
                        options: [
                          (LinkOpenMode.inAppSheet, l10n.linkOpenInApp),
                          (LinkOpenMode.externalBrowser, l10n.linkOpenExternal),
                        ],
                        onChanged: (v) => unawaited(iface.setLinkOpenMode(v)),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
              ],

              // 3. Safe Reset Defaults
              SettingsSectionGroup(
                title: l10n.generalSectionReset,
                children: [
                  ListTile(
                    key: const Key('general_reset_defaults_row'),
                    leading: const IosLeadingBadge(
                      icon: Icons.restart_alt_rounded,
                      color: IosSettingsColors.red,
                    ),
                    title: Text(
                      l10n.generalResetDefaultsTitle,
                      style: TextStyle(
                        color: colors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () => unawaited(_confirmResetDefaults(context)),
                  ),
                ],
              ),
              IosSettingsFooter(l10n.generalResetDefaultsDesc),
            ],
          ),
        );
      },
    );
  }
}
