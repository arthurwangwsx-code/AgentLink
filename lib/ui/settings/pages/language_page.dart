import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/locale_controller.dart';
import '../settings_widgets.dart';

class LanguagePage extends StatelessWidget {
  final LocaleController localeController;

  const LanguagePage({super.key, required this.localeController});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: localeController,
      builder: (context, _) {
        final current = localeController.selectionCode;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryLanguage)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                SettingsSectionGroup(
                  title: l10n.settingsEntryLanguage,
                  children: [
                    SettingsRadioRow(
                      key: const Key('langOption_system'),
                      title: l10n.languageSystem,
                      selected: current == 'system',
                      onTap: () => localeController.setLocaleCode('system'),
                    ),
                    SettingsRadioRow(
                      key: const Key('langOption_zh'),
                      title: l10n.languageChinese,
                      selected: current == 'zh',
                      onTap: () => localeController.setLocaleCode('zh'),
                    ),
                    SettingsRadioRow(
                      key: const Key('langOption_en'),
                      title: l10n.languageEnglish,
                      selected: current == 'en',
                      onTap: () => localeController.setLocaleCode('en'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    l10n.languageDescription,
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
