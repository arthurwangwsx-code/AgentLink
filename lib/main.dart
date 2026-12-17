import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'domain/agent_profile.dart';
import 'domain/host_profile.dart';
import 'feel/feel_service.dart';
import 'l10n/app_localizations.dart';
import 'state/chat_controller.dart';
import 'state/connection_controller.dart';
import 'state/interface_prefs_controller.dart';
import 'state/locale_controller.dart';
import 'state/network_monitor.dart';
import 'state/permission_policy_controller.dart';
import 'state/system_permissions_controller.dart';
import 'state/terminal_controller.dart';
import 'state/theme_controller.dart';
import 'state/voice_controller.dart';
import 'state/workspace_controller.dart';
import 'state/workstation_prefs_controller.dart';
import 'ui/chat/chat_page.dart';
import 'ui/chat/inspector_panel.dart';
import 'ui/chat/share/local_export_sheet.dart';
import 'ui/chat/widgets/agent_handoff_sheet.dart';
import 'ui/chat/widgets/usage_sheet.dart';
import 'ui/drawer/chat_drawer.dart';
import 'ui/git/git_workspace_page.dart';
import 'ui/remote/network_details_sheet.dart';
import 'ui/remote/remote_sessions_page.dart';
import 'ui/settings/pages/agent_inventory_page.dart';
import 'ui/settings/settings_registry.dart';
import 'ui/settings/settings_router.dart';
import 'ui/shell/adaptive_layout.dart';
import 'ui/shell/edge_drawer_scaffold.dart';
import 'ui/shell/quick_panel.dart';
import 'ui/terminal/terminal_page.dart';
import 'ui/theme/app_theme.dart';
import 'ui/workspace/workspace_browser_page.dart';
import 'ui/workspace/workspaces_page.dart';

void main() => runApp(const AgentChatApp());

class AgentChatApp extends StatefulWidget {
  final ConnectionController? connectionController;
  final ChatController? chatController;
  final LocaleController? localeController;
  final ThemeController? themeController;
  final SettingsRegistry? settingsRegistry;

  const AgentChatApp({
    super.key,
    this.connectionController,
    this.chatController,
    this.localeController,
    this.themeController,
    this.settingsRegistry,
  });

  @override
  State<AgentChatApp> createState() => _AgentChatAppState();
}

class _AgentChatAppState extends State<AgentChatApp> {
  late final LocaleController _localeController;
  late final ThemeController _themeController;
  late final PermissionPolicyController _permissionPolicyController;
  late final WorkstationPrefsController _workstationPrefs;
  late final InterfacePrefsController _interfacePrefs;
  late final FeelService _feelService;
  late final SystemPermissionsController _systemPermissions;
  late final VoiceController _voiceController;
  late final ConnectionController _connectionController;
  late final WorkspaceController _workspaceController;
  late final WorkspaceTerminalController _terminalController;
  late final ChatController _chatController;
  late final NetworkMonitor _networkMonitor;
  late final bool _ownsLocale;
  late final bool _ownsTheme;
  late final bool _ownsConnection;
  late final bool _ownsChat;

  @override
  void initState() {
    super.initState();
    _ownsLocale = widget.localeController == null;
    _ownsTheme = widget.themeController == null;
    _ownsConnection = widget.connectionController == null;
    _ownsChat = widget.chatController == null;

    _localeController = widget.localeController ?? LocaleController();
    _themeController = widget.themeController ?? ThemeController();
    _permissionPolicyController = PermissionPolicyController();
    _workstationPrefs = WorkstationPrefsController();
    _interfacePrefs = InterfacePrefsController();
    _feelService = FeelService();
    _systemPermissions = SystemPermissionsController();
    _voiceController = VoiceController();
    _connectionController =
        widget.connectionController ??
        ConnectionController(permissionPolicy: _permissionPolicyController);
    _workspaceController = WorkspaceController(
      connection: _connectionController,
    );
    _terminalController = WorkspaceTerminalController(
      connection: _connectionController,
    );
    _chatController =
        widget.chatController ??
        ChatController(
          connection: _connectionController,
          interfacePrefs: _interfacePrefs,
          feel: _feelService,
        );
    _connectionController.onReconnectResumeAgent =
        _chatController.reconnectActiveConversationForHost;
    _networkMonitor = NetworkMonitor(
      onNetworkTransition: () => unawaited(
        _connectionController.handleAppResumed(
          preferredHostKey: _chatController.activeConversation?.hostKey,
        ),
      ),
    )..start();

    _chatController.onTurnCompleted = (conv, summary) {
      unawaited(
        _workstationPrefs.notifyIfBackgrounded(
          title: conv.title,
          body: summary,
          conversationId: conv.id,
        ),
      );
    };
    _chatController.onPermissionRequested = (conv, req) {
      unawaited(
        _workstationPrefs.notifyIfBackgrounded(
          title: '${conv.title} · Approval needed',
          body: req.title,
          conversationId: conv.id,
        ),
      );
    };

    unawaited(_localeController.load());
    unawaited(_themeController.load());
    unawaited(_workstationPrefs.load());
    unawaited(_interfacePrefs.load());
    unawaited(_feelService.load());
    unawaited(_workspaceController.load());
    unawaited(_connectionController.permissionPolicy.load());
    unawaited(_chatController.commandPolicy.load());
  }

  @override
  void dispose() {
    _networkMonitor.dispose();
    if (_ownsChat) _chatController.dispose();
    _terminalController.dispose();
    _workspaceController.dispose();
    _workstationPrefs.dispose();
    _interfacePrefs.dispose();
    _feelService.dispose();
    _systemPermissions.dispose();
    _voiceController.dispose();
    if (_ownsConnection) {
      _connectionController.dispose();
      _permissionPolicyController.dispose();
    }
    if (_ownsTheme) _themeController.dispose();
    if (_ownsLocale) _localeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_localeController, _themeController]),
      builder: (context, _) => MaterialApp(
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        debugShowCheckedModeBanner: false,
        locale: _localeController.locale,
        themeMode: _themeController.themeMode,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: ChatHome(
          connection: _connectionController,
          chat: _chatController,
          workspaces: _workspaceController,
          terminal: _terminalController,
          workstationPrefs: _workstationPrefs,
          interfacePrefs: _interfacePrefs,
          feelService: _feelService,
          systemPermissions: _systemPermissions,
          voiceController: _voiceController,
          localeController: _localeController,
          themeController: _themeController,
          settingsRegistry: widget.settingsRegistry,
        ),
      ),
    );
  }
}

class ChatHome extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final WorkspaceController workspaces;
  final WorkspaceTerminalController terminal;
  final WorkstationPrefsController workstationPrefs;
  final InterfacePrefsController interfacePrefs;
  final FeelService feelService;
  final SystemPermissionsController systemPermissions;
  final VoiceController voiceController;
  final LocaleController localeController;
  final ThemeController themeController;
  final SettingsRegistry? settingsRegistry;

  const ChatHome({
    super.key,
    required this.connection,
    required this.chat,
    required this.workspaces,
    required this.terminal,
    required this.workstationPrefs,
    required this.interfacePrefs,
    required this.feelService,
    required this.systemPermissions,
    required this.voiceController,
    required this.localeController,
    required this.themeController,
    this.settingsRegistry,
  });

  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> with WidgetsBindingObserver {
  final _drawerKey = GlobalKey<EdgeDrawerScaffoldState>();
  final _quickPanelKey = GlobalKey<QuickPanelScaffoldState>();
  final _input = TextEditingController();
  bool _sidebarExpanded = true;
  bool _inspectorPinned = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await widget.connection.loadHosts();
    await widget.chat.loadFolders();
    final skipArchive = const String.fromEnvironment('QA_HOST').isNotEmpty;
    await widget.chat.loadArchive(skipForQa: skipArchive);
    if (!skipArchive) {
      unawaited(_autoReconnectOnLaunch());
    }
    if (!mounted) return;
    final draft = widget.chat.activeConversation?.draft ?? '';
    if (_input.text.isEmpty && draft.isNotEmpty) {
      _input.text = draft;
    }
  }

  Future<void> _autoReconnectOnLaunch() async {
    final activeConv = widget.chat.activeConversation;
    final targetHostKey = await widget.connection
        .resolveLaunchAutoReconnectHostKey(
          preferredHostKey: activeConv?.hostKey,
        );
    if (targetHostKey == null || !mounted) return;
    final ok = await widget.connection.autoReconnectHost(
      targetHostKey,
      resumeAgent: true,
    );
    if (!ok || !mounted) return;
    final draft = widget.chat.activeConversation?.draft ?? '';
    if (_input.text.isEmpty && draft.isNotEmpty) {
      _input.text = draft;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      widget.workstationPrefs.setAppInBackground(true);
      widget.feelService.appInBackground = true;
      widget.chat.handleAppPaused(currentDraft: _input.text);
    } else if (state == AppLifecycleState.resumed) {
      widget.workstationPrefs.setAppInBackground(false);
      widget.feelService.appInBackground = false;
      unawaited(
        widget.connection.handleAppResumed(
          preferredHostKey: widget.chat.activeConversation?.hostKey,
        ),
      );
    }
  }

  SettingsDependencies get _settingsDeps => SettingsDependencies(
    connection: widget.connection,
    chat: widget.chat,
    localeController: widget.localeController,
    themeController: widget.themeController,
    workstationPrefs: widget.workstationPrefs,
    interfacePrefs: widget.interfacePrefs,
    feelService: widget.feelService,
    systemPermissions: widget.systemPermissions,
    onOpenAgent: _handleOpenAgent,
    onClearedHistory: _input.clear,
  );

  void _openSettings({
    SettingsRouteId route = SettingsRouteId.home,
    HostProfile? initialHost,
  }) {
    FocusScope.of(context).unfocus();
    SettingsRouter.open(
      context,
      _settingsDeps,
      route: route,
      initialHost: initialHost,
      registry: widget.settingsRegistry,
    );
  }

  String _activeCwd() =>
      widget.chat.activeConversation?.cwd ??
      widget.workspaces.activeRemoteCwd ??
      widget.connection.selectedAgent?.cwd ??
      '/';

  void _mentionFileInComposer(String relativePath) {
    final token = '@$relativePath ';
    final current = _input.text;
    final spacer =
        current.isNotEmpty && !current.endsWith(' ') && !current.endsWith('\n')
        ? ' '
        : '';
    _input.text = '$current$spacer$token';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
  }

  void _openWorkspaces() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkspacesPage(
          workspaces: widget.workspaces,
          onMentionFile: _mentionFileInComposer,
        ),
      ),
    );
  }

  void _openWorkspaceFiles() {
    final cwd = _activeCwd();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkspaceBrowserPage(
          workspaces: widget.workspaces,
          rootPath: cwd,
          onMentionFile: _mentionFileInComposer,
        ),
      ),
    );
  }

  void _openTerminal() {
    final scope =
        widget.chat.activeConversation?.id ??
        widget.connection.verifiedHost?.hostKey ??
        'default';
    final cwd = _activeCwd();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TerminalPage(
          controller: widget.terminal,
          scopeKey: scope,
          cwd: cwd,
        ),
      ),
    );
  }

  void _openGitWorkspace() {
    final cwd = _activeCwd();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GitWorkspacePage(
          connection: widget.connection,
          cwd: cwd,
          onSendPromptToChat: (prompt) {
            _input.text = prompt;
            _input.selection = TextSelection.collapsed(
              offset: _input.text.length,
            );
          },
        ),
      ),
    );
  }

  void _openRemoteSessions() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RemoteSessionsPage(
          connection: widget.connection,
          chat: widget.chat,
        ),
      ),
    );
  }

  void _openInventory() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AgentInventoryPage(
          connection: widget.connection,
          workspaceCwd: _activeCwd(),
        ),
      ),
    );
  }

  Future<void> _handleDictate() async {
    widget.feelService.moment(HapticKind.micOn, SoundCue.micOn);
    final text = await widget.voiceController.dictateOnce();
    widget.feelService.moment(HapticKind.micOff, SoundCue.micOff);
    if (text != null && text.isNotEmpty && mounted) {
      final cur = _input.text;
      final sep = cur.isNotEmpty && !cur.endsWith(' ') ? ' ' : '';
      _input.text = '$cur$sep$text';
      _input.selection = TextSelection.collapsed(offset: _input.text.length);
    }
  }

  void _handleQuickPanelItem(QuickPanelItem item, AdaptiveLayoutPlan plan) {
    widget.feelService.moment(HapticKind.tap);
    switch (item) {
      case QuickPanelItem.inspector:
        _openInspector(plan);
      case QuickPanelItem.git:
        if (widget.connection.isSshVerified) _openGitWorkspace();
      case QuickPanelItem.files:
        if (widget.connection.isSshVerified) _openWorkspaceFiles();
      case QuickPanelItem.terminal:
        if (widget.connection.isSshVerified) _openTerminal();
      case QuickPanelItem.inventory:
        if (widget.connection.isSshVerified) _openInventory();
      case QuickPanelItem.remoteSessions:
        if (widget.connection.isSshVerified) _openRemoteSessions();
      case QuickPanelItem.settings:
        _openSettings(route: SettingsRouteId.home);
    }
  }

  void _openHandoff() {
    final conv = widget.chat.activeConversation;
    final host = widget.connection.verifiedHost;
    if (conv == null || host == null) return;
    showAgentHandoffSheet(
      context,
      conversation: conv,
      availableAgents: widget.connection.candidates,
      currentAgent: widget.connection.selectedAgent,
      onHandoff: (target, prompt) {
        final draft = widget.chat.handoffToAgent(host, target, prompt);
        _input.text = draft;
      },
    );
  }

  void _openUsage() {
    final conv = widget.chat.activeConversation;
    showUsageSheet(
      context,
      usage: conv?.latestUsage,
      modelId:
          widget.connection.currentCapabilities.currentModelId ?? conv?.modelId,
      onCompact: widget.connection.isAgentOnline && !widget.chat.running
          ? () => unawaited(
              widget.chat.sendMessage(
                'Please summarize our progress concisely so we can compact context and continue.',
              ),
            )
          : null,
    );
  }

  void _openInspector(AdaptiveLayoutPlan plan) {
    if (plan.canShowPersistentInspector) {
      setState(() => _inspectorPinned = !_inspectorPinned);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: ConversationInspector(
          connection: widget.connection,
          chat: widget.chat,
          onOpenFiles: widget.connection.isSshVerified
              ? () {
                  Navigator.pop(ctx);
                  _openWorkspaceFiles();
                }
              : null,
          onOpenTerminal: widget.connection.isSshVerified
              ? () {
                  Navigator.pop(ctx);
                  _openTerminal();
                }
              : null,
          onOpenGit: widget.connection.isSshVerified
              ? () {
                  Navigator.pop(ctx);
                  _openGitWorkspace();
                }
              : null,
          onOpenHandoff:
              widget.connection.isSshVerified &&
                  widget.chat.activeConversation != null
              ? () {
                  Navigator.pop(ctx);
                  _openHandoff();
                }
              : null,
          onOpenUsage: widget.chat.activeConversation != null
              ? () {
                  Navigator.pop(ctx);
                  _openUsage();
                }
              : null,
          onOpenExport: widget.chat.activeConversation != null
              ? () {
                  Navigator.pop(ctx);
                  showLocalExportSheet(
                    context,
                    conversation: widget.chat.activeConversation!,
                  );
                }
              : null,
          onClose: () => Navigator.pop(ctx),
        ),
      ),
    );
  }

  void _handleOpenAgent(AgentProfile agent) {
    final host = widget.connection.verifiedHost;
    if (host == null) return;
    widget.connection.selectAgent(agent);
    final draft = widget.chat.openForAgent(
      host,
      agent,
      currentDraft: _input.text,
    );
    _input.text = draft;
  }

  void _handleNewChat() {
    final host = widget.connection.verifiedHost;
    final agent = widget.connection.selectedAgent;
    if (host == null || agent == null) return;
    widget.feelService.moment(HapticKind.tap);
    final draft = widget.chat.newConversation(
      host,
      agent,
      currentDraft: _input.text,
    );
    _input.text = draft;
  }

  void _handleSelectConversation(String id) {
    final draft = widget.chat.selectConversation(
      id,
      currentDraft: _input.text,
      autoConnectIfOffline: true,
    );
    _input.text = draft;
  }

  Future<void> _handleConnectOrSetup() async {
    final activeConv = widget.chat.activeConversation;
    final targetKey =
        activeConv?.hostKey ??
        widget.connection.reconnectHostKey ??
        widget.connection.verifiedHost?.hostKey ??
        widget.connection.lastHostKey;
    if (targetKey != null &&
        widget.connection.savedHosts.containsKey(targetKey) &&
        !widget.connection.isHostConnected(targetKey) &&
        widget.connection.hasAnyCredentialFor(targetKey)) {
      await widget.connection.autoReconnectHost(
        targetKey,
        resumeAgent: true,
        force: true,
      );
      return;
    }
    if (widget.connection.verifiedHost == null ||
        widget.connection.selectedAgent == null) {
      _openSettings(route: SettingsRouteId.hostConnection);
      return;
    }
    await widget.chat.connectActiveAgent();
  }

  void _handleQuickStatusPill() {
    if (widget.connection.verifiedHost != null) {
      showNetworkDetailsSheet(
        context,
        connection: widget.connection,
        onOpenAgents: () =>
            _openSettings(route: SettingsRouteId.agentsBackends),
        onOpenHostSetup: () =>
            _openSettings(route: SettingsRouteId.hostConnection),
      );
    } else {
      _openSettings(route: SettingsRouteId.hostConnection);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _input.dispose();
    super.dispose();
  }

  Widget _buildDrawer({required VoidCallback onClose}) => ChatDrawer(
    connection: widget.connection,
    chat: widget.chat,
    onClose: onClose,
    onNewChat: _handleNewChat,
    onSelectConversation: _handleSelectConversation,
    onSelectHost: (host) =>
        _openSettings(route: SettingsRouteId.hostConnection, initialHost: host),
    onOpenSettings: () => _openSettings(route: SettingsRouteId.home),
    onOpenWorkspaces: _openWorkspaces,
    onOpenRemoteSessions: _openRemoteSessions,
    onAddNewHost: () => _openSettings(route: SettingsRouteId.hostConnection),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.connection,
        widget.chat,
        widget.workspaces,
        widget.workstationPrefs,
        widget.interfacePrefs,
      ]),
      builder: (context, _) {
        final size = MediaQuery.sizeOf(context);
        final plan = AdaptiveLayoutPlan.compute(
          size,
          sidebarExpanded: _sidebarExpanded,
          inspectorOpen: _inspectorPinned,
        );

        final rawChatPage = ChatPage(
          connection: widget.connection,
          chat: widget.chat,
          inputController: _input,
          onOpenDrawer: () {
            if (plan.windowClass == WindowClass.expanded) {
              setState(() => _sidebarExpanded = !_sidebarExpanded);
            } else {
              _drawerKey.currentState?.openDrawer();
            }
          },
          onOpenSettings: () => _openSettings(route: SettingsRouteId.home),
          onOpenQuickConnect: _handleQuickStatusPill,
          onNewChat: _handleNewChat,
          onConnectOrSetup: _handleConnectOrSetup,
          onOpenFiles: _openWorkspaceFiles,
          onOpenGit: _openGitWorkspace,
          onOpenTerminal: _openTerminal,
          onOpenInspector: () => _openInspector(plan),
          onOpenHandoff: _openHandoff,
          onOpenUsage: _openUsage,
          onOpenQuickPanel: () => _quickPanelKey.currentState?.openPanel(),
          onDictate: () => unawaited(_handleDictate()),
          interfacePrefs: widget.interfacePrefs,
          hardwareEnterSends: widget.workstationPrefs.hardwareEnterSends,
        );

        final chatPage = QuickPanelScaffold(
          key: _quickPanelKey,
          swipeEnabled: widget.interfacePrefs.quickPanelSwipe,
          items: widget.interfacePrefs.quickPanelItems,
          onSelectItem: (item) => _handleQuickPanelItem(item, plan),
          child: rawChatPage,
        );

        if (plan.windowClass == WindowClass.expanded) {
          final colors = Theme.of(context).colorScheme;
          return Row(
            children: [
              if (plan.leftPane == LeftPaneMode.persistentSidebar) ...[
                SizedBox(
                  width: plan.sidebarWidth,
                  child: Material(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: _buildDrawer(onClose: () {}),
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.45),
                ),
              ],
              Expanded(child: chatPage),
              if (_inspectorPinned) ...[
                VerticalDivider(
                  width: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.45),
                ),
                SizedBox(
                  width: plan.inspectorWidth,
                  child: Material(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: ConversationInspector(
                      connection: widget.connection,
                      chat: widget.chat,
                      onOpenFiles: widget.connection.isSshVerified
                          ? _openWorkspaceFiles
                          : null,
                      onOpenTerminal: widget.connection.isSshVerified
                          ? _openTerminal
                          : null,
                      onOpenGit: widget.connection.isSshVerified
                          ? _openGitWorkspace
                          : null,
                      onOpenHandoff:
                          widget.connection.isSshVerified &&
                              widget.chat.activeConversation != null
                          ? _openHandoff
                          : null,
                      onOpenUsage: widget.chat.activeConversation != null
                          ? _openUsage
                          : null,
                      onOpenExport: widget.chat.activeConversation != null
                          ? () => showLocalExportSheet(
                              context,
                              conversation: widget.chat.activeConversation!,
                            )
                          : null,
                      onClose: () => setState(() => _inspectorPinned = false),
                    ),
                  ),
                ),
              ],
            ],
          );
        }

        return EdgeDrawerScaffold(
          key: _drawerKey,
          enabled: true,
          drawer: _buildDrawer(
            onClose: () => _drawerKey.currentState?.closeDrawer(),
          ),
          child: chatPage,
        );
      },
    );
  }
}
