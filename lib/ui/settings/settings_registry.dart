import 'package:flutter/material.dart';

import '../../core/app_metadata.dart';
import '../../domain/agent_profile.dart';
import '../../domain/host_profile.dart';
import '../../feel/feel_service.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';
import '../../state/interface_prefs_controller.dart';
import '../../state/locale_controller.dart';
import '../../state/system_permissions_controller.dart';
import '../../state/theme_controller.dart';
import '../../state/workstation_prefs_controller.dart';
import '../theme/app_theme.dart';
import 'pages/about_page.dart';
import 'pages/agents_backends_page.dart';
import 'pages/appearance_page.dart';
import 'pages/backup_and_channels_page.dart';
import 'pages/command_rules_page.dart';
import 'pages/data_storage_page.dart';
import 'pages/host_connection_page.dart';
import 'pages/interface_settings_page.dart';
import 'pages/language_page.dart';
import 'pages/network_diagnostics_page.dart';
import 'pages/permission_policy_page.dart';
import 'pages/shortcuts_notifications_page.dart';
import 'pages/system_permissions_page.dart';
import 'settings_router.dart';

enum SettingsRouteId {
  home,
  hostConnection,
  agentsBackends,
  modelChannels,
  permissionPolicy,
  commandRules,
  networkDiagnostics,
  appearance,
  language,
  interfaceSettings,
  systemPermissions,
  shortcutsNotifications,
  dataStorage,
  encryptedBackup,
  about,
}

class SettingsDependencies {
  final ConnectionController connection;
  final ChatController chat;
  final LocaleController localeController;
  final ThemeController themeController;
  final WorkstationPrefsController? workstationPrefs;
  final InterfacePrefsController? interfacePrefs;
  final FeelService? feelService;
  final SystemPermissionsController? systemPermissions;
  final ValueChanged<AgentProfile> onOpenAgent;
  final VoidCallback? onClearedHistory;

  const SettingsDependencies({
    required this.connection,
    required this.chat,
    required this.localeController,
    required this.themeController,
    this.workstationPrefs,
    this.interfacePrefs,
    this.feelService,
    this.systemPermissions,
    required this.onOpenAgent,
    this.onClearedHistory,
  });
}

class SettingsEntrySpec {
  final String id;
  final SettingsRouteId? routeId;
  final IconData icon;
  final Color? iconColor;
  final String Function(AppLocalizations l10n) titleBuilder;
  final String? Function(
    BuildContext context,
    AppLocalizations l10n,
    SettingsDependencies deps,
  )?
  subtitleBuilder;
  final Widget? Function(BuildContext context, SettingsDependencies deps)?
  trailingBadgeBuilder;
  final bool Function(SettingsDependencies deps)? isVisible;
  final Widget Function(
    BuildContext context,
    SettingsDependencies deps, {
    HostProfile? initialHost,
  })
  pageBuilder;

  const SettingsEntrySpec({
    required this.id,
    this.routeId,
    required this.icon,
    this.iconColor,
    required this.titleBuilder,
    this.subtitleBuilder,
    this.trailingBadgeBuilder,
    this.isVisible,
    required this.pageBuilder,
  });
}

class SettingsSectionSpec {
  final String id;
  final String Function(AppLocalizations l10n) titleBuilder;
  final List<SettingsEntrySpec> entries;

  const SettingsSectionSpec({
    required this.id,
    required this.titleBuilder,
    required this.entries,
  });
}

class SettingsRegistry {
  final List<SettingsSectionSpec> sections;

  const SettingsRegistry(this.sections);

  factory SettingsRegistry.standard({
    List<SettingsSectionSpec> extraSections = const [],
  }) {
    return SettingsRegistry([
      SettingsSectionSpec(
        id: 'connections',
        titleBuilder: (l10n) => l10n.settingsGroupConnections,
        entries: [
          SettingsEntrySpec(
            id: 'hostConnection',
            routeId: SettingsRouteId.hostConnection,
            icon: Icons.dns_outlined,
            titleBuilder: (l10n) => l10n.settingsEntryHostConnection,
            subtitleBuilder: (_, l10n, deps) {
              final host = deps.connection.verifiedHost;
              if (host != null) return '${host.user}@${host.host}';
              if (deps.connection.savedHosts.isNotEmpty) {
                return deps.connection.savedHosts.values.first.host;
              }
              return l10n.settingsHostSummaryNone;
            },
            pageBuilder: (_, deps, {initialHost}) => HostConnectionPage(
              connection: deps.connection,
              chatRunning: deps.chat.running,
              initialHost: initialHost,
              onOpenAgent: deps.onOpenAgent,
            ),
          ),
          SettingsEntrySpec(
            id: 'agentsBackends',
            routeId: SettingsRouteId.agentsBackends,
            icon: Icons.auto_awesome_outlined,
            titleBuilder: (l10n) => l10n.settingsEntryAgentsBackends,
            subtitleBuilder: (_, l10n, deps) {
              final selected = deps.connection.selectedAgent;
              if (selected != null) {
                return '${selected.title} · ${protocolDisplayName(l10n, selected.protocol)}';
              }
              if (deps.connection.verifiedHost == null) {
                return l10n.settingsAgentsSummaryUnverified;
              }
              return l10n.settingsAgentsSummaryCount(
                deps.connection.candidates.length,
              );
            },
            pageBuilder: (context, deps, {initialHost}) => AgentsBackendsPage(
              connection: deps.connection,
              chatRunning: deps.chat.running,
              onOpenAgent: deps.onOpenAgent,
              onOpenHostSetup: () => SettingsRouter.open(
                context,
                deps,
                route: SettingsRouteId.hostConnection,
              ),
            ),
          ),
          SettingsEntrySpec(
            id: 'permissionPolicy',
            routeId: SettingsRouteId.permissionPolicy,
            icon: Icons.verified_user_outlined,
            titleBuilder: (l10n) => l10n.settingsEntryPermissionPolicy,
            subtitleBuilder: (_, l10n, deps) =>
                deps.connection.permissionPolicy.isStrictDeny
                ? l10n.permissionPolicyStrictDeny
                : l10n.permissionPolicyAsk,
            pageBuilder: (_, deps, {initialHost}) => PermissionPolicyPage(
              controller: deps.connection.permissionPolicy,
            ),
          ),
          SettingsEntrySpec(
            id: 'commandRules',
            routeId: SettingsRouteId.commandRules,
            icon: Icons.gpp_good_outlined,
            titleBuilder: (l10n) => l10n.commandRulesTitle,
            pageBuilder: (_, deps, {initialHost}) =>
                CommandRulesPage(engine: deps.chat.commandPolicy),
          ),
          SettingsEntrySpec(
            id: 'modelChannels',
            routeId: SettingsRouteId.modelChannels,
            icon: Icons.cloud_outlined,
            titleBuilder: (l10n) => l10n.modelChannelsTitle,
            pageBuilder: (_, deps, {initialHost}) =>
                ModelChannelsPage(connection: deps.connection),
          ),
          SettingsEntrySpec(
            id: 'diagnostics',
            routeId: SettingsRouteId.networkDiagnostics,
            icon: Icons.speed_rounded,
            titleBuilder: (l10n) => l10n.settingsEntryDiagnostics,
            subtitleBuilder: (_, l10n, deps) {
              final latency = deps.connection.latency;
              final stage = explainStage(l10n, deps.connection.statusStage);
              if (latency == null) return stage;
              return '$stage · ${l10n.latencyMs(latency.rttMs)}';
            },
            pageBuilder: (_, deps, {initialHost}) =>
                NetworkDiagnosticsPage(connection: deps.connection),
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'preferences',
        titleBuilder: (l10n) => l10n.settingsGroupPreferences,
        entries: [
          SettingsEntrySpec(
            id: 'appearance',
            routeId: SettingsRouteId.appearance,
            icon: Icons.palette_outlined,
            titleBuilder: (l10n) => l10n.settingsEntryAppearance,
            subtitleBuilder: (_, l10n, deps) => switch (deps
                .themeController
                .selectionCode) {
              'light' => l10n.themeLight,
              'dark' => l10n.themeDark,
              _ => l10n.themeSystem,
            },
            pageBuilder: (_, deps, {initialHost}) =>
                AppearancePage(themeController: deps.themeController),
          ),
          SettingsEntrySpec(
            id: 'language',
            routeId: SettingsRouteId.language,
            icon: Icons.translate_rounded,
            titleBuilder: (l10n) => l10n.settingsEntryLanguage,
            subtitleBuilder: (_, l10n, deps) => switch (deps
                .localeController
                .selectionCode) {
              'zh' => l10n.languageChinese,
              'en' => l10n.languageEnglish,
              _ => l10n.languageSystem,
            },
            pageBuilder: (_, deps, {initialHost}) =>
                LanguagePage(localeController: deps.localeController),
          ),
          SettingsEntrySpec(
            id: 'interfaceSettings',
            routeId: SettingsRouteId.interfaceSettings,
            icon: Icons.tune_rounded,
            titleBuilder: (l10n) => l10n.interfaceSettingsTitle,
            subtitleBuilder: (_, l10n, _) => l10n.interfaceSettingsSubtitle,
            pageBuilder: (_, deps, {initialHost}) => InterfaceSettingsPage(
              prefs: deps.interfacePrefs ?? InterfacePrefsController(),
              feel: deps.feelService ?? FeelService(),
            ),
          ),
          SettingsEntrySpec(
            id: 'systemPermissions',
            routeId: SettingsRouteId.systemPermissions,
            icon: Icons.admin_panel_settings_outlined,
            titleBuilder: (l10n) => l10n.systemPermissionsTitle,
            subtitleBuilder: (_, l10n, _) => l10n.systemPermissionsSubtitle,
            pageBuilder: (_, deps, {initialHost}) => SystemPermissionsPage(
              controller:
                  deps.systemPermissions ?? SystemPermissionsController(),
            ),
          ),
          SettingsEntrySpec(
            id: 'shortcutsNotifications',
            routeId: SettingsRouteId.shortcutsNotifications,
            icon: Icons.keyboard_command_key_rounded,
            titleBuilder: (l10n) => l10n.settingsEntryShortcutsNotifications,
            isVisible: (deps) => deps.workstationPrefs != null,
            pageBuilder: (_, deps, {initialHost}) => ShortcutsNotificationsPage(
              workstationPrefs:
                  deps.workstationPrefs ?? WorkstationPrefsController(),
            ),
          ),
          SettingsEntrySpec(
            id: 'dataStorage',
            routeId: SettingsRouteId.dataStorage,
            icon: Icons.storage_rounded,
            titleBuilder: (l10n) => l10n.settingsEntryDataStorage,
            subtitleBuilder: (_, l10n, deps) => l10n.settingsStorageSummary(
              deps.chat.conversations.length,
              deps.connection.savedHosts.length,
            ),
            pageBuilder: (_, deps, {initialHost}) => DataStoragePage(
              chat: deps.chat,
              connection: deps.connection,
              localeController: deps.localeController,
              themeController: deps.themeController,
              onClearedHistory: deps.onClearedHistory,
            ),
          ),
          SettingsEntrySpec(
            id: 'encryptedBackup',
            routeId: SettingsRouteId.encryptedBackup,
            icon: Icons.enhanced_encryption_outlined,
            titleBuilder: (l10n) => l10n.encryptedBackupTitle,
            pageBuilder: (_, deps, {initialHost}) => EncryptedBackupPage(
              connection: deps.connection,
              chat: deps.chat,
            ),
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'about',
        titleBuilder: (l10n) => l10n.settingsGroupAbout,
        entries: [
          SettingsEntrySpec(
            id: 'about',
            routeId: SettingsRouteId.about,
            icon: Icons.info_outline_rounded,
            titleBuilder: (l10n) => l10n.settingsEntryAbout,
            subtitleBuilder: (_, _, _) => AppMetadata.fullVersion,
            pageBuilder: (_, _, {initialHost}) => const AboutPage(),
          ),
        ],
      ),
      ...extraSections,
    ]);
  }

  SettingsEntrySpec? findByRoute(SettingsRouteId routeId) {
    for (final section in sections) {
      for (final entry in section.entries) {
        if (entry.routeId == routeId) return entry;
      }
    }
    return null;
  }
}
