import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_metadata.dart';
import '../../../l10n/app_localizations.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'changelog_page.dart';
import 'privacy_security_page.dart';
import 'terms_of_service_page.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsEntryAbout)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                child: Column(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 30,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      AppMetadata.appName,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.aboutVersionLabel} ${AppMetadata.fullVersion}',
                      key: const Key('aboutVersionText'),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.aboutTagline,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.aboutSupportedStack,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            SettingsSectionGroup(
              title: l10n.aboutLinksSection,
              children: [
                SettingsNavRow(
                  key: const Key('aboutChangelog'),
                  icon: Icons.history_rounded,
                  title: l10n.aboutChangelogTitle,
                  subtitle: l10n.aboutChangelogSubtitle,
                  onTap: () =>
                      SettingsRouter.pushPage(context, const ChangelogPage()),
                ),
                SettingsNavRow(
                  key: const Key('aboutPrivacy'),
                  icon: Icons.privacy_tip_outlined,
                  title: l10n.aboutPrivacyTitle,
                  subtitle: l10n.aboutPrivacySubtitle,
                  onTap: () => SettingsRouter.pushPage(
                    context,
                    const PrivacySecurityPage(),
                  ),
                ),
                SettingsNavRow(
                  key: const Key('aboutTerms'),
                  icon: Icons.gavel_outlined,
                  title: l10n.aboutTermsTitle,
                  subtitle: l10n.aboutTermsSubtitle,
                  onTap: () => SettingsRouter.pushPage(
                    context,
                    const TermsOfServicePage(),
                  ),
                ),
                SettingsNavRow(
                  key: const Key('aboutLicenses'),
                  icon: Icons.description_outlined,
                  title: l10n.aboutLicensesTitle,
                  subtitle: l10n.aboutLicensesSubtitle,
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: AppMetadata.appName,
                    applicationVersion: AppMetadata.fullVersion,
                  ),
                ),
              ],
            ),
            if (AppMetadata.hasReleaseSlots) ...[
              const SizedBox(height: 18),
              SettingsSectionGroup(
                title: l10n.aboutReleaseInfoSection,
                children: [
                  if (AppMetadata.homepageUrl != null &&
                      AppMetadata.homepageUrl!.isNotEmpty)
                    _CopyableInfoRow(
                      icon: Icons.public_rounded,
                      label: l10n.aboutHomepageLabel,
                      value: AppMetadata.homepageUrl!,
                    ),
                  if (AppMetadata.supportEmail.isNotEmpty)
                    _CopyableInfoRow(
                      icon: Icons.mail_outline_rounded,
                      label: l10n.aboutSupportLabel,
                      value: AppMetadata.supportEmail,
                    ),
                  if (AppMetadata.icpOrLegalNotice != null &&
                      AppMetadata.icpOrLegalNotice!.isNotEmpty)
                    _CopyableInfoRow(
                      icon: Icons.gavel_rounded,
                      label: l10n.aboutLegalLabel,
                      value: AppMetadata.icpOrLegalNotice!,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CopyableInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _CopyableInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 19),
      title: Text(label),
      subtitle: Text(value),
      trailing: IconButton(
        tooltip: l10n.copyCode,
        icon: const Icon(Icons.copy_rounded, size: 16),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: value));
        },
      ),
    );
  }
}
