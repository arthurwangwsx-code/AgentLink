import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../settings_registry.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'backup_and_channels_page.dart';
import 'data_storage_page.dart';

/// Unified Data & Backup hub (`设置 -> 数据与备份`) styled with iOS inset-grouped
/// sections and semantic badges.
class DataBackupHubPage extends StatelessWidget {
  final SettingsDependencies deps;

  const DataBackupHubPage({super.key, required this.deps});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([deps.chat, deps.connection]),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        return SettingsPageScaffold(
          title: l10n.settingsEntryDataBackup,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              SettingsSectionGroup(
                title: l10n.settingsEntryDataBackup,
                children: [
                  SettingsNavRow(
                    key: const Key('dataBackup_entry_storage'),
                    icon: Icons.storage_rounded,
                    iconColor: IosSettingsColors.teal,
                    title: l10n.settingsEntryDataStorage,
                    subtitle: l10n.settingsStorageSummary(
                      deps.chat.conversations.length,
                      deps.connection.savedHosts.length,
                    ),
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      DataStoragePage(
                        chat: deps.chat,
                        connection: deps.connection,
                        localeController: deps.localeController,
                        themeController: deps.themeController,
                        onClearedHistory: deps.onClearedHistory,
                      ),
                    ),
                  ),
                  SettingsNavRow(
                    key: const Key('dataBackup_entry_encryptedBackup'),
                    icon: Icons.enhanced_encryption_outlined,
                    iconColor: IosSettingsColors.blue,
                    title: l10n.encryptedBackupTitle,
                    subtitle: l10n.dataBackupEncryptedSubtitle,
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      EncryptedBackupPage(
                        connection: deps.connection,
                        chat: deps.chat,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
