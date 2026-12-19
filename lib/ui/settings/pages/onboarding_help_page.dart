import 'model_channels_page.dart';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../onboarding/onboarding_page.dart';
import '../../onboarding/quick_start_guide_page.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'privacy_security_page.dart';
import 'terms_of_service_page.dart';

class OnboardingHelpPage extends StatelessWidget {
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback? onOpenHostSetup;

  const OnboardingHelpPage({
    super.key,
    required this.connection,
    required this.chat,
    this.onOpenHostSetup,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([connection, chat]),
      builder: (context, _) {
        final demoOn = connection.isDemoMode;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryOnboardingHelp)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                SettingsSectionGroup(
                  title: l10n.settingsEntryOnboardingHelp,
                  children: [
                    SettingsNavRow(
                      key: const Key('replayOnboardingAction'),
                      icon: Icons.waving_hand_outlined,
                      title: l10n.replayOnboardingTitle,
                      subtitle: l10n.replayOnboardingSubtitle,
                      onTap: () async {
                        final choice = await Navigator.of(context)
                            .push<OnboardingChoice>(
                              MaterialPageRoute<OnboardingChoice>(
                                builder: (_) => const OnboardingPage(),
                              ),
                            );
                        if (!context.mounted || choice == null) return;
                        switch (choice) {
                          case OnboardingChoice.local:
                            SettingsRouter.pushPage(
                              context,
                              ModelChannelsPage(
                                connection: connection,
                                chat: chat,
                              ),
                            );
                          case OnboardingChoice.connectHost:
                            onOpenHostSetup?.call();
                          case OnboardingChoice.startDemo:
                            chat.enterDemoMode();
                            SettingsRouter.returnToChat(context);
                          case OnboardingChoice.openGuide:
                            await SettingsRouter.pushPage(
                              context,
                              const QuickStartGuidePage(),
                            );
                          case OnboardingChoice.skipped:
                            break;
                        }
                      },
                    ),
                    SettingsNavRow(
                      key: const Key('openQuickStartGuideAction'),
                      icon: Icons.menu_book_outlined,
                      title: l10n.quickStartGuideTitle,
                      subtitle: l10n.quickStartGuideSubtitle,
                      onTap: () => SettingsRouter.pushPage(
                        context,
                        QuickStartGuidePage(
                          initialErrorStage: connection.errorStage,
                        ),
                      ),
                    ),
                    SettingsNavRow(
                      key: const Key('toggleDemoModeAction'),
                      icon: demoOn
                          ? Icons.stop_circle_outlined
                          : Icons.play_circle_outline_rounded,
                      title: l10n.demoModeToggleTitle,
                      subtitle: demoOn
                          ? l10n.demoModeToggleSubtitleOn
                          : l10n.demoModeToggleSubtitleOff,
                      onTap: () {
                        if (demoOn) {
                          chat.exitDemoMode();
                        } else {
                          chat.enterDemoMode();
                          SettingsRouter.returnToChat(context);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SettingsSectionGroup(
                  title: l10n.aboutLinksSection,
                  children: [
                    SettingsNavRow(
                      icon: Icons.privacy_tip_outlined,
                      title: l10n.aboutPrivacyTitle,
                      subtitle: l10n.aboutPrivacySubtitle,
                      onTap: () => SettingsRouter.pushPage(
                        context,
                        const PrivacySecurityPage(),
                      ),
                    ),
                    SettingsNavRow(
                      icon: Icons.gavel_outlined,
                      title: l10n.aboutTermsTitle,
                      subtitle: l10n.aboutTermsSubtitle,
                      onTap: () => SettingsRouter.pushPage(
                        context,
                        const TermsOfServicePage(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
