import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/workstation_prefs_controller.dart';

class ShortcutsNotificationsPage extends StatelessWidget {
  final WorkstationPrefsController workstationPrefs;

  const ShortcutsNotificationsPage({
    super.key,
    required this.workstationPrefs,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: workstationPrefs,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryShortcutsNotifications)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                l10n.hardwareKeyboardSection.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      key: const Key('hardwareEnterSendsSwitch'),
                      title: Text(l10n.hardwareEnterSendsTitle),
                      subtitle: Text(l10n.hardwareEnterSendsDesc),
                      value: workstationPrefs.hardwareEnterSends,
                      onChanged: workstationPrefs.setHardwareEnterSends,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.keyboard_outlined, size: 20),
                      title: Text(
                        l10n.hardwareDoubleEscHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                l10n.notificationsSection.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: SwitchListTile.adaptive(
                  key: const Key('turnNotificationsSwitch'),
                  title: Text(l10n.turnNotificationsTitle),
                  subtitle: Text(l10n.turnNotificationsDesc),
                  value: workstationPrefs.notificationsEnabled,
                  onChanged: workstationPrefs.setNotificationsEnabled,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
