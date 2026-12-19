import 'package:flutter/material.dart';

import '../../../core/app_metadata.dart';
import '../../../l10n/app_localizations.dart';
import '../settings_registry.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'about_page.dart';
import 'onboarding_help_page.dart';

/// Unified Help & About hub (`设置 -> 帮助与关于`) styled with iOS inset-grouped
/// sections and semantic icon badges.
class HelpAboutHubPage extends StatelessWidget {
  final SettingsDependencies deps;

  const HelpAboutHubPage({super.key, required this.deps});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SettingsPageScaffold(
      title: l10n.settingsEntryHelpAbout,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
        children: [
          SettingsSectionGroup(
            title: l10n.settingsEntryHelpAbout,
            children: [
              SettingsNavRow(
                key: const Key('helpAbout_entry_onboarding'),
                icon: Icons.help_outline_rounded,
                iconColor: IosSettingsColors.orange,
                title: l10n.settingsEntryOnboardingHelp,
                subtitle: l10n.settingsOnboardingHelpSubtitle,
                onTap: () => SettingsRouter.pushPage(
                  context,
                  OnboardingHelpPage(
                    connection: deps.connection,
                    chat: deps.chat,
                    onOpenHostSetup: () => SettingsRouter.open(
                      context,
                      deps,
                      route: SettingsRouteId.hostConnection,
                    ),
                  ),
                ),
              ),
              SettingsNavRow(
                key: const Key('helpAbout_entry_about'),
                icon: Icons.info_outline_rounded,
                iconColor: IosSettingsColors.blue,
                title: l10n.settingsEntryAbout,
                subtitle: AppMetadata.fullVersion,
                onTap: () =>
                    SettingsRouter.pushPage(context, const AboutPage()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
