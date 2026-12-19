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
import '../../state/task_alert_coordinator.dart';
import '../../state/task_alert_prefs_controller.dart';
import '../../state/theme_controller.dart';
import '../../state/workspace_controller.dart';
import '../../state/workstation_prefs_controller.dart';
import '../dashboard/quota_dashboard_page.dart';
import '../theme/app_theme.dart';
import 'pages/about_page.dart';
import 'pages/agent_hub_page.dart';
import 'pages/agents_backends_page.dart';
import 'pages/appearance_page.dart';
import 'pages/assistant_page.dart';
import 'pages/backup_and_channels_page.dart';
import 'pages/command_rules_page.dart';
import 'pages/data_backup_hub_page.dart';
import 'pages/data_storage_page.dart';
import 'pages/general_settings_page.dart';
import 'pages/help_about_hub_page.dart';
import 'pages/hosts_page.dart';
import 'pages/interface_settings_page.dart';
import 'pages/language_page.dart';
import 'pages/network_diagnostics_page.dart';
import 'pages/notifications_live_activity_page.dart';
import 'pages/onboarding_help_page.dart';
import 'pages/permission_policy_page.dart';
import 'pages/remote_environment_page.dart';
import 'pages/security_permissions_page.dart';
import 'pages/shortcuts_notifications_page.dart';
import 'pages/system_permissions_page.dart';
import 'pages/tool_hub.dart';
import 'settings_router.dart';
import 'settings_widgets.dart';

enum SettingsRouteId {
  home,
  agentHub,
  hostConnection,
  securityPermissions,
  notificationsLiveActivity,
  general,
  dataBackup,
  helpAbout,
  // Secondary / deep-link routes retained for full backward compatibility:
  toolHub,
  assistantManager,
  remoteEnvironment,
  agentsBackends,
  quotaDashboard,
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
  onboardingHelp,
  about,
}

class SettingsDependencies {
  final ConnectionController connection;
  final ChatController chat;
  final WorkspaceController? workspaces;
  final LocaleController localeController;
  final ThemeController themeController;
  final WorkstationPrefsController? workstationPrefs;
  final TaskAlertPrefsController? taskAlertPrefs;
  final TaskAlertCoordinator? taskAlertCoordinator;
  final InterfacePrefsController? interfacePrefs;
  final FeelService? feelService;
  final SystemPermissionsController? systemPermissions;
  final ValueChanged<AgentProfile> onOpenAgent;
  final VoidCallback? onClearedHistory;

  const SettingsDependencies({
    required this.connection,
    required this.chat,
    this.workspaces,
    required this.localeController,
    required this.themeController,
    this.workstationPrefs,
    this.taskAlertPrefs,
    this.taskAlertCoordinator,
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
  /// Compact top-level sections rendered on `SettingsHomePage` (7 core items).
  final List<SettingsSectionSpec> sections;

  /// Direct-addressable secondary routes resolved by `findByRoute` so deep
  /// links from Chat / QuickPanel / Onboarding keep working without cluttering
  /// the Settings home screen.
  final List<SettingsEntrySpec> secondaryRoutes;

  const SettingsRegistry(this.sections, {this.secondaryRoutes = const []});

  factory SettingsRegistry.standard({
    List<SettingsSectionSpec> extraSections = const [],
  }) {
    return SettingsRegistry(
      [
        // Group 1: Agents & Hosts (2 core entries)
        SettingsSectionSpec(
          id: 'workspace',
          titleBuilder: (l10n) => l10n.settingsGroupAgentHosts,
          entries: [
            SettingsEntrySpec(
              id: 'agentHub',
              routeId: SettingsRouteId.agentHub,
              icon: Icons.auto_awesome_outlined,
              iconColor: IosSettingsColors.indigo,
              titleBuilder: (l10n) => l10n.settingsEntryAgentHub,
              subtitleBuilder: (_, l10n, deps) {
                final selected = deps.connection.selectedAgent;
                final host = deps.connection.verifiedHost;
                if (selected != null && host != null) {
                  return '${selected.title} · ${host.displayLabel}';
                }
                if (selected != null) {
                  return '${selected.title} · ${protocolDisplayName(l10n, selected.protocol)}';
                }
                if (host != null) {
                  return '${host.displayLabel} · ${l10n.settingsAgentsSummaryCount(deps.connection.candidates.length)}';
                }
                return l10n.settingsAgentHubSubtitle;
              },
              pageBuilder: (_, deps, {initialHost}) => AgentHubPage(
                deps: deps,
                initialHostKey: initialHost?.hostKey,
              ),
            ),
            SettingsEntrySpec(
              id: 'hostConnection',
              routeId: SettingsRouteId.hostConnection,
              icon: Icons.dns_outlined,
              iconColor: IosSettingsColors.blue,
              titleBuilder: (l10n) => l10n.settingsEntryHostConnection,
              subtitleBuilder: (_, l10n, deps) {
                final host = deps.connection.verifiedHost;
                final latency = deps.connection.latency;
                if (host != null) {
                  final base = '${host.user}@${host.host}';
                  return latency == null
                      ? base
                      : '$base · ${l10n.latencyMs(latency.rttMs)}';
                }
                if (deps.connection.savedHosts.isNotEmpty) {
                  return deps.connection.savedHosts.values.first.displayLabel;
                }
                return l10n.settingsHostSummaryNone;
              },
              pageBuilder: (_, deps, {initialHost}) => HostsPage(
                workspaces: deps.workspaces,
                connection: deps.connection,
                chat: deps.chat,
                host: initialHost,
                onOpenAgent: deps.onOpenAgent,
                deps: deps,
              ),
            ),
          ],
        ),

        // Group 2: Security & Alerts (2 core entries)
        SettingsSectionSpec(
          id: 'safetyAlerts',
          titleBuilder: (l10n) => l10n.settingsGroupSafetyAlerts,
          entries: [
            SettingsEntrySpec(
              id: 'securityPermissions',
              routeId: SettingsRouteId.securityPermissions,
              icon: Icons.verified_user_outlined,
              iconColor: IosSettingsColors.green,
              titleBuilder: (l10n) => l10n.settingsEntrySecurityPermissions,
              subtitleBuilder: (_, l10n, deps) =>
                  deps.connection.permissionPolicy.isStrictDeny
                  ? l10n.permissionPolicyStrictDeny
                  : deps.connection.permissionPolicy.isAutoApprove
                  ? l10n.permissionPolicyAuto
                  : l10n.permissionPolicyAsk,
              pageBuilder: (_, deps, {initialHost}) => SecurityPermissionsPage(
                chat: deps.chat,
                permissionPolicy: deps.connection.permissionPolicy,
                commandPolicy: deps.chat.commandPolicy,
                systemPermissions:
                    deps.systemPermissions ?? SystemPermissionsController(),
              ),
            ),
            SettingsEntrySpec(
              id: 'notificationsLiveActivity',
              routeId: SettingsRouteId.notificationsLiveActivity,
              icon: Icons.notifications_active_outlined,
              iconColor: IosSettingsColors.red,
              titleBuilder: (l10n) =>
                  l10n.settingsEntryNotificationsLiveActivity,
              subtitleBuilder: (_, l10n, deps) {
                final notifOn =
                    deps.taskAlertPrefs?.notificationsEnabled ??
                    deps.workstationPrefs?.notificationsEnabled ??
                    true;
                final liveOn = deps.taskAlertPrefs?.liveActivityEnabled ?? true;
                final notifLabel = notifOn
                    ? l10n.notifSummaryEnabled
                    : l10n.notifSummaryDisabled;
                final liveLabel = liveOn
                    ? l10n.liveActivitySummaryOn
                    : l10n.liveActivitySummaryOff;
                return '$notifLabel · $liveLabel';
              },
              pageBuilder: (_, deps, {initialHost}) =>
                  NotificationsLiveActivityPage(
                    prefs: deps.taskAlertPrefs ?? TaskAlertPrefsController(),
                    permissions:
                        deps.systemPermissions ?? SystemPermissionsController(),
                    coordinator: deps.taskAlertCoordinator,
                  ),
            ),
          ],
        ),

        // Group 3: App & Data (2 core entries)
        SettingsSectionSpec(
          id: 'preferences',
          titleBuilder: (l10n) => l10n.settingsGroupAppAndData,
          entries: [
            SettingsEntrySpec(
              id: 'general',
              routeId: SettingsRouteId.general,
              icon: Icons.settings_outlined,
              iconColor: IosSettingsColors.gray,
              titleBuilder: (l10n) => l10n.settingsEntryGeneral,
              subtitleBuilder: (_, l10n, deps) {
                final themeLabel = switch (deps.themeController.selectionCode) {
                  'light' => l10n.themeLight,
                  'dark' => l10n.themeDark,
                  _ => l10n.themeSystem,
                };
                final langLabel = switch (deps.localeController.selectionCode) {
                  'zh' => l10n.languageChinese,
                  'en' => l10n.languageEnglish,
                  _ => l10n.languageSystem,
                };
                return '$themeLabel · $langLabel';
              },
              pageBuilder: (_, deps, {initialHost}) =>
                  GeneralSettingsPage(deps: deps),
            ),
            SettingsEntrySpec(
              id: 'dataBackup',
              routeId: SettingsRouteId.dataBackup,
              icon: Icons.storage_rounded,
              iconColor: IosSettingsColors.teal,
              titleBuilder: (l10n) => l10n.settingsEntryDataBackup,
              subtitleBuilder: (_, l10n, deps) => l10n.settingsStorageSummary(
                deps.chat.conversations.length,
                deps.connection.savedHosts.length,
              ),
              pageBuilder: (_, deps, {initialHost}) =>
                  DataBackupHubPage(deps: deps),
            ),
          ],
        ),

        // Group 4: Help & About (1 core entry)
        SettingsSectionSpec(
          id: 'about',
          titleBuilder: (l10n) => l10n.settingsGroupAbout,
          entries: [
            SettingsEntrySpec(
              id: 'helpAbout',
              routeId: SettingsRouteId.helpAbout,
              icon: Icons.info_outline_rounded,
              iconColor: IosSettingsColors.orange,
              titleBuilder: (l10n) => l10n.settingsEntryHelpAbout,
              subtitleBuilder: (_, _, _) => AppMetadata.fullVersion,
              pageBuilder: (_, deps, {initialHost}) =>
                  HelpAboutHubPage(deps: deps),
            ),
          ],
        ),
        ...extraSections,
      ],
      secondaryRoutes: [
        SettingsEntrySpec(
          id: 'toolHub',
          routeId: SettingsRouteId.toolHub,
          icon: Icons.build_outlined,
          titleBuilder: (l10n) => l10n.agentHubToolsTasksTitle,
          pageBuilder: (_, deps, {initialHost}) => ToolHub(deps.chat),
        ),
        SettingsEntrySpec(
          id: 'assistantManager',
          routeId: SettingsRouteId.assistantManager,
          icon: Icons.people_outline,
          titleBuilder: (l10n) => l10n.agentHubManageLocalAgents,
          pageBuilder: (context, deps, {initialHost}) => AssistantPage(
            deps.chat,
            clear: deps.onClearedHistory,
            remote: () => SettingsRouter.open(
              context,
              deps,
              route: SettingsRouteId.agentHub,
            ),
          ),
        ),
        SettingsEntrySpec(
          id: 'modelChannels',
          routeId: SettingsRouteId.modelChannels,
          icon: Icons.cloud_outlined,
          titleBuilder: (l10n) => l10n.modelChannelsTitle,
          pageBuilder: (_, deps, {initialHost}) => ModelChannelsPage(
            connection: deps.connection,
            chat: deps.chat,
            clearInput: deps.onClearedHistory,
          ),
        ),
        SettingsEntrySpec(
          id: 'agentsBackends',
          routeId: SettingsRouteId.agentsBackends,
          icon: Icons.auto_awesome_outlined,
          titleBuilder: (l10n) => l10n.settingsEntryAgentsBackends,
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
          id: 'remoteEnvironment',
          routeId: SettingsRouteId.remoteEnvironment,
          icon: Icons.settings_remote_outlined,
          titleBuilder: (l10n) => l10n.agentHubRemoteEnvTitle,
          pageBuilder: (context, deps, {initialHost}) => RemoteEnvironmentPage(
            deps.connection,
            deps.chat.catalog,
            initialHost: initialHost,
            onHosts: () => SettingsRouter.open(
              context,
              deps,
              route: SettingsRouteId.hostConnection,
            ),
          ),
        ),
        SettingsEntrySpec(
          id: 'quotaDashboard',
          routeId: SettingsRouteId.quotaDashboard,
          icon: Icons.data_usage_rounded,
          titleBuilder: (l10n) => l10n.quotaDashboardTitle,
          pageBuilder: (context, deps, {initialHost}) => QuotaDashboardPage(
            chat: deps.chat,
            initialHostKey: initialHost?.hostKey,
            onSelect: (target) {
              final current = deps.connection.resolveHost(target.host.hostKey);
              if (current?.poolKey != target.host.poolKey) return;
              deps.connection.focusHost(target.host, agent: target.agent);
              deps.onOpenAgent(target.agent);
              SettingsRouter.returnToChat(context);
            },
          ),
        ),
        SettingsEntrySpec(
          id: 'permissionPolicy',
          routeId: SettingsRouteId.permissionPolicy,
          icon: Icons.verified_user_outlined,
          titleBuilder: (l10n) => l10n.settingsEntryPermissionPolicy,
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
          id: 'diagnostics',
          routeId: SettingsRouteId.networkDiagnostics,
          icon: Icons.speed_rounded,
          titleBuilder: (l10n) => l10n.settingsEntryDiagnostics,
          pageBuilder: (_, deps, {initialHost}) =>
              NetworkDiagnosticsPage(connection: deps.connection),
        ),
        SettingsEntrySpec(
          id: 'appearance',
          routeId: SettingsRouteId.appearance,
          icon: Icons.palette_outlined,
          titleBuilder: (l10n) => l10n.settingsEntryAppearance,
          pageBuilder: (_, deps, {initialHost}) =>
              AppearancePage(themeController: deps.themeController),
        ),
        SettingsEntrySpec(
          id: 'language',
          routeId: SettingsRouteId.language,
          icon: Icons.translate_rounded,
          titleBuilder: (l10n) => l10n.settingsEntryLanguage,
          pageBuilder: (_, deps, {initialHost}) =>
              LanguagePage(localeController: deps.localeController),
        ),
        SettingsEntrySpec(
          id: 'interfaceSettings',
          routeId: SettingsRouteId.interfaceSettings,
          icon: Icons.tune_rounded,
          titleBuilder: (l10n) => l10n.interfaceSettingsTitle,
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
          pageBuilder: (_, deps, {initialHost}) => SystemPermissionsPage(
            controller: deps.systemPermissions ?? SystemPermissionsController(),
          ),
        ),
        SettingsEntrySpec(
          id: 'shortcutsNotifications',
          routeId: SettingsRouteId.shortcutsNotifications,
          icon: Icons.keyboard_command_key_rounded,
          titleBuilder: (l10n) => l10n.settingsEntryShortcutsNotifications,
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
          pageBuilder: (_, deps, {initialHost}) =>
              EncryptedBackupPage(connection: deps.connection, chat: deps.chat),
        ),
        SettingsEntrySpec(
          id: 'onboardingHelp',
          routeId: SettingsRouteId.onboardingHelp,
          icon: Icons.help_outline_rounded,
          titleBuilder: (l10n) => l10n.settingsEntryOnboardingHelp,
          pageBuilder: (context, deps, {initialHost}) => OnboardingHelpPage(
            connection: deps.connection,
            chat: deps.chat,
            onOpenHostSetup: () => SettingsRouter.open(
              context,
              deps,
              route: SettingsRouteId.hostConnection,
            ),
          ),
        ),
        SettingsEntrySpec(
          id: 'about',
          routeId: SettingsRouteId.about,
          icon: Icons.info_outline_rounded,
          titleBuilder: (l10n) => l10n.settingsEntryAbout,
          pageBuilder: (_, _, {initialHost}) => const AboutPage(),
        ),
      ],
    );
  }

  SettingsEntrySpec? findByRoute(SettingsRouteId routeId) {
    for (final section in sections) {
      for (final entry in section.entries) {
        if (entry.routeId == routeId) return entry;
      }
    }
    for (final entry in secondaryRoutes) {
      if (entry.routeId == routeId) return entry;
    }
    return null;
  }
}
