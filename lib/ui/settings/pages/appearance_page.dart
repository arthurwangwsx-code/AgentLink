import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/theme_controller.dart';
import '../settings_widgets.dart';

class AppearancePage extends StatelessWidget {
  final ThemeController themeController;

  const AppearancePage({super.key, required this.themeController});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final current = themeController.selectionCode;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryAppearance)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                SettingsSectionGroup(
                  title: l10n.settingsEntryAppearance,
                  children: [
                    SettingsRadioRow(
                      key: const Key('themeOption_system'),
                      title: l10n.themeSystem,
                      selected: current == 'system',
                      onTap: () => themeController.setThemeCode('system'),
                    ),
                    SettingsRadioRow(
                      key: const Key('themeOption_light'),
                      title: l10n.themeLight,
                      selected: current == 'light',
                      onTap: () => themeController.setThemeCode('light'),
                    ),
                    SettingsRadioRow(
                      key: const Key('themeOption_dark'),
                      title: l10n.themeDark,
                      selected: current == 'dark',
                      onTap: () => themeController.setThemeCode('dark'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    l10n.appearanceDescription,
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
