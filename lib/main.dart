import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart'
    show MethodChannel, PlatformException, MissingPluginException;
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
import 'state/task_alert_coordinator.dart';
import 'state/task_alert_prefs_controller.dart';
import 'state/terminal_controller.dart';
import 'state/theme_controller.dart';
import 'state/voice_controller.dart';
import 'state/workspace_controller.dart';
import 'state/workstation_prefs_controller.dart';
import 'ui/chat/chat_page.dart';
import 'ui/chat/sharing_consent.dart';
import 'ui/chat/share/local_export_sheet.dart';
import 'ui/chat/widgets/agent_handoff_sheet.dart';
import 'ui/chat/widgets/usage_sheet.dart';
import 'ui/drawer/chat_drawer.dart';
import 'ui/git/git_workspace_page.dart';
import 'ui/onboarding/onboarding_page.dart';
import 'ui/onboarding/quick_start_guide_page.dart';
import 'ui/panel/chat_side_panel.dart';
import 'ui/panel/chat_side_panel_registry.dart';
import 'ui/remote/network_details_sheet.dart';
import 'ui/remote/remote_sessions_page.dart';
import 'ui/settings/pages/agent_inventory_page.dart';
import 'ui/settings/pages/host_connection_page.dart';
import 'ui/settings/settings_registry.dart';
import 'ui/settings/settings_router.dart';
import 'ui/shell/adaptive_layout.dart';
import 'ui/shell/edge_drawer_scaffold.dart';
import 'ui/shell/quick_panel.dart';
import 'ui/terminal/terminal_page.dart';
import 'ui/workspace/workspace_browser_page.dart';
import 'ui/workspace/workspaces_page.dart';
import 'ui/workspace/context_picker.dart';
import 'domain/host_workspace_models.dart';

void main() => runApp(const AgentChatApp(enableFirstLaunchOnboarding: true));

class AgentChatApp extends StatefulWidget {
  final ConnectionController? connectionController;
  final ChatController? chatController;
  final LocaleController? localeController;
  final ThemeController? themeController;
  final SettingsRegistry? settingsRegistry;
  final ChatSidePanelRegistry? sidePanelRegistry;
  final bool enableFirstLaunchOnboarding;

  const AgentChatApp({
    super.key,
    this.connectionController,
    this.chatController,
    this.localeController,
    this.themeController,
    this.settingsRegistry,
    this.sidePanelRegistry,
    this.enableFirstLaunchOnboarding = false,
  });

  @override
  State<AgentChatApp> createState() => _AgentChatAppState();
}

class _AgentChatAppState extends State<AgentChatApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final LocaleController _localeController;
  late final ThemeController _themeController;
  late final PermissionPolicyController _permissionPolicyController;
  late final TaskAlertPrefsController _taskAlertPrefs;
  late final WorkstationPrefsController _workstationPrefs;
  late final TaskAlertCoordinator _taskAlertCoordinator;
  late final InterfacePrefsController _interfacePrefs;
  void Function(String conversationId)? _openConversationHandler;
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
    _taskAlertPrefs = TaskAlertPrefsController();
    _workstationPrefs = WorkstationPrefsController(alertPrefs: _taskAlertPrefs);
    _taskAlertCoordinator = TaskAlertCoordinator(
      prefs: _taskAlertPrefs,
      isZhLocale: () =>
          (_localeController.locale?.languageCode ??
                  WidgetsBinding
                      .instance
                      .platformDispatcher
                      .locale
                      .languageCode)
              .startsWith('zh'),
      onOpenConversation: (id) => _openConversationHandler?.call(id),
    );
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
          requestSharing: (target, remote) => confirmSharing(
            _navigator.currentState?.overlay?.context,
            target,
            remote,
          ),
          connection: _connectionController,
          interfacePrefs: _interfacePrefs,
          feel: _feelService,
        );
    _chatController.rememberWorkspace = _workspaceController.remember;
    _chatController.rememberedWorkspace = _workspaceController.remembered;
    _chatController.resolveWorkspace = _workspaceController.find;
    _workspaceController.onRemoved = _chatController.forgetWorkspace;
    _connectionController.onReconnectResumeAgent = (key) {
      _terminalController.resumeHost(key);
      return _chatController.reconnectActiveConversationForHost(key);
    };
    _networkMonitor = NetworkMonitor(
      onNetworkTransition: () => unawaited(
        _connectionController.handleAppResumed(
          preferredHostKey: _chatController.activeConversation?.hostKey,
        ),
      ),
    )..start();

    _chatController.onTurnStarted = (conv) {
      _taskAlertCoordinator.handleTurnStarted(conv);
    };
    _chatController.onToolCallUpdated = (conv, toolCall) {
      _taskAlertCoordinator.handleToolCallUpdated(conv, toolCall);
    };
    _chatController.onTurnFinished = (conv, summary, elapsedMs) {
      unawaited(
        _taskAlertCoordinator.handleTurnFinished(conv, summary, elapsedMs),
      );
    };
    _chatController.onTurnFailed = (conv, reason) {
      unawaited(_taskAlertCoordinator.handleTurnFailed(conv, reason));
    };
    _chatController.onPermissionRequested = (conv, req) {
      unawaited(_taskAlertCoordinator.handlePermissionRequested(conv, req));
    };
    _chatController.onQuestionRequested = (conv, question) {
      unawaited(_taskAlertCoordinator.handleQuestionRequested(conv, question));
    };
    _chatController.onPlanReviewRequested = (conv, plan) {
      unawaited(_taskAlertCoordinator.handlePlanReviewRequested(conv, plan));
    };
    _chatController.onInteractionResolved = (conv, requestId) {
      unawaited(
        _taskAlertCoordinator.handleInteractionResolved(conv, requestId),
      );
    };
    _chatController.onConversationActivated = (convId) {
      _taskAlertCoordinator.setActiveConversation(convId);
    };

    unawaited(_localeController.load());
    unawaited(_themeController.load());
    unawaited(_taskAlertPrefs.load());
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
    _taskAlertCoordinator.dispose();
    _workstationPrefs.dispose();
    _taskAlertPrefs.dispose();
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
        navigatorKey: _navigator,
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
        theme: _themeController.theme(Brightness.light),
        highContrastTheme: _themeController.theme(Brightness.light, high: true),
        highContrastDarkTheme: _themeController.theme(
          Brightness.dark,
          high: true,
        ),
        themeAnimationDuration: _themeController.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              disableAnimations:
                  media.disableAnimations || _themeController.reduceMotion,
              highContrast: media.highContrast || _themeController.contrast,
            ),
            child: child!,
          );
        },
        darkTheme: _themeController.theme(Brightness.dark),
        home: ChatHome(
          connection: _connectionController,
          chat: _chatController,
          workspaces: _workspaceController,
          terminal: _terminalController,
          workstationPrefs: _workstationPrefs,
          taskAlertPrefs: _taskAlertPrefs,
          taskAlertCoordinator: _taskAlertCoordinator,
          onRegisterOpenConversation: (handler) =>
              _openConversationHandler = handler,
          interfacePrefs: _interfacePrefs,
          feelService: _feelService,
          systemPermissions: _systemPermissions,
          voiceController: _voiceController,
          localeController: _localeController,
          themeController: _themeController,
          settingsRegistry: widget.settingsRegistry,
          sidePanelRegistry: widget.sidePanelRegistry,
          enableFirstLaunchOnboarding: widget.enableFirstLaunchOnboarding,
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
  final TaskAlertPrefsController taskAlertPrefs;
  final TaskAlertCoordinator taskAlertCoordinator;
  final void Function(void Function(String conversationId)? handler)
  onRegisterOpenConversation;
  final InterfacePrefsController interfacePrefs;
  final FeelService feelService;
  final SystemPermissionsController systemPermissions;
  final VoiceController voiceController;
  final LocaleController localeController;
  final ThemeController themeController;
  final SettingsRegistry? settingsRegistry;
  final ChatSidePanelRegistry? sidePanelRegistry;
  final bool enableFirstLaunchOnboarding;

  const ChatHome({
    super.key,
    required this.connection,
    required this.chat,
    required this.workspaces,
    required this.terminal,
    required this.workstationPrefs,
    required this.taskAlertPrefs,
    required this.taskAlertCoordinator,
    required this.onRegisterOpenConversation,
    required this.interfacePrefs,
    required this.feelService,
    required this.systemPermissions,
    required this.voiceController,
    required this.localeController,
    required this.themeController,
    this.settingsRegistry,
    this.sidePanelRegistry,
    this.enableFirstLaunchOnboarding = false,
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
    widget.onRegisterOpenConversation(_openConversationFromExternalRoute);
    unawaited(_bootstrap());
  }

  void _openConversationFromExternalRoute(String conversationId) {
    if (!mounted || !widget.chat.conversations.containsKey(conversationId)) {
      return;
    }
    final draft = widget.chat.selectConversation(
      conversationId,
      currentDraft: _input.text,
      autoConnectIfOffline: true,
    );
    _input.text = draft;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _bootstrap() async {
    await widget.connection.loadHosts();
    await widget.chat.loadFolders();
    final skipArchive = const String.fromEnvironment('QA_HOST').isNotEmpty;
    await widget.chat.loadArchive(skipForQa: skipArchive);
    await widget.taskAlertPrefs.load();
    widget.taskAlertCoordinator.setActiveConversation(widget.chat.activeId);
    await widget.taskAlertCoordinator.initialize();
    if (!skipArchive && !widget.chat.isActiveConversationOnline) {
      unawaited(_autoReconnectOnLaunch());
    }
    if (!mounted) return;
    final draft = widget.chat.activeConversation?.draft ?? '';
    if (_input.text.isEmpty && draft.isNotEmpty) {
      _input.text = draft;
    }
    if (!skipArchive &&
        widget.enableFirstLaunchOnboarding &&
        widget.connection.savedHosts.isEmpty &&
        widget.chat.conversations.isEmpty) {
      final completed = await widget.connection.prefs.loadOnboardingCompleted();
      if (!completed && mounted) {
        unawaited(_presentOnboarding());
      }
    }
  }

  Future<void> _presentOnboarding() async {
    final choice = await Navigator.of(context).push<OnboardingChoice>(
      MaterialPageRoute<OnboardingChoice>(
        builder: (_) => const OnboardingPage(),
      ),
    );
    await widget.connection.prefs.saveOnboardingCompleted(true);
    if (!mounted || choice == null) return;
    switch (choice) {
      case OnboardingChoice.local:
        _openSettings(route: SettingsRouteId.modelChannels);
      case OnboardingChoice.connectHost:
        _openSettings(route: SettingsRouteId.hostConnection);
      case OnboardingChoice.startDemo:
        widget.chat.enterDemoMode();
      case OnboardingChoice.openGuide:
        _openQuickStartGuide();
      case OnboardingChoice.skipped:
        break;
    }
  }

  void _openQuickStartGuide() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuickStartGuidePage(
          initialErrorStage: widget.connection.errorStage,
        ),
      ),
    );
  }

  Future<void> _autoReconnectOnLaunch() async {
    final activeConv = widget.chat.activeConversation;
    widget.chat.warmActiveProfile();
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

  static const _archiveChannel = MethodChannel('agent_chat/archive');

  Future<void> _finishArchive(Future<void> flush) async {
    try {
      final token = await _archiveChannel.invokeMethod<int>('begin');
      if (token == null) return;
      try {
        await flush;
      } finally {
        await _archiveChannel.invokeMethod<void>('end', token);
      }
    } on MissingPluginException {
      // A headless Flutter test has no UIApplication.
    } on PlatformException {
      // Persistence still proceeds if iOS denies the background assertion.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      widget.workstationPrefs.setAppInBackground(true);
      widget.taskAlertCoordinator.setAppInBackground(true);
      widget.feelService.appInBackground = true;
      widget.chat.handleAppPaused(currentDraft: _input.text);
      if (state == AppLifecycleState.paused &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS) {
        unawaited(_finishArchive(widget.chat.archiveFlushed));
      }
    } else if (state == AppLifecycleState.resumed) {
      widget.workstationPrefs.setAppInBackground(false);
      widget.taskAlertCoordinator.setAppInBackground(false);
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
    workspaces: widget.workspaces,
    localeController: widget.localeController,
    themeController: widget.themeController,
    workstationPrefs: widget.workstationPrefs,
    taskAlertPrefs: widget.taskAlertPrefs,
    taskAlertCoordinator: widget.taskAlertCoordinator,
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

  String? _activeHostKey() {
    if (widget.chat.local) {
      return widget.chat.toolScope?.host.hostKey ?? '__unbound__';
    }
    final conversation = widget.chat.activeConversation;
    return conversation == null
        ? widget.connection.verifiedHost?.hostKey
        : (conversation.hostKey ?? '__unbound__');
  }

  String _activeCwd() => widget.chat.local
      ? (widget.chat.toolScope?.cwd ?? "")
      : widget.chat.activeConversation?.cwd ??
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

  Future<void> _openWorkspaces() async {
    final id = widget.chat.activeId;
    final choice = await Navigator.of(context).push(
      MaterialPageRoute<WorkspaceRecord>(
        builder: (_) => WorkspacesPage(
          workspaces: widget.workspaces,
          hostKey: _activeHostKey(),
          onMentionFile: _mentionFileInComposer,
        ),
      ),
    );
    if (!mounted ||
        choice == null ||
        id != widget.chat.activeId ||
        widget.chat.local) {
      return;
    }
    if (widget.chat.activeConversation?.executionWorkspaceId == choice.id) {
      return;
    }
    final next = widget.chat.startWorkspace(choice, _input.text);
    if (next != null) _input.text = next;
  }

  void _openWorkspaceFiles() {
    final conversationId = widget.chat.activeId;
    final scope = widget.chat.toolScope;
    final cwd = scope?.cwd ?? _activeCwd();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkspaceBrowserPage(
          workspaces: widget.workspaces,
          rootPath: cwd,
          onContext: widget.chat.local && scope == null
              ? null
              : (items) =>
                    addReferences(context, widget.chat, conversationId, items),
          onWorkspace: widget.chat.local
              ? null
              : (entry) async {
                  final key = widget.chat.activeConversation?.hostKey;
                  if (key == null || widget.chat.activeId != conversationId) {
                    return;
                  }
                  final ws = await widget.workspaces.addOrSelectWorkspace(
                    hostKey: key,
                    remotePath: entry.path,
                  );
                  if (mounted && widget.chat.activeId == conversationId) {
                    _newInWorkspace(ws);
                  }
                },
          hostKey: scope?.host.hostKey ?? _activeHostKey(),
          onMentionFile: (path) {
            if (conversationId != widget.chat.activeId) {
              _input.text = widget.chat.selectConversation(
                conversationId,
                currentDraft: _input.text,
              );
            }
            if (widget.chat.activeId == conversationId) {
              _mentionFileInComposer(path);
            }
          },
        ),
      ),
    );
  }

  void _openTerminal() {
    final originHost = _activeHostKey();
    final originChat = widget.chat.activeId;
    final scope =
        widget.chat.activeConversation?.id ??
        widget.connection.verifiedHost?.hostKey ??
        'default';
    final cwd = _activeCwd();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TerminalPage(
          feel: widget.feelService,
          onAgent: (value) {
            if (_activeHostKey() != originHost ||
                widget.chat.activeId != originChat) {
              return false;
            }
            _input.text = [
              _input.text,
              value,
            ].where((s) => s.isNotEmpty).join('\n');
            return true;
          },
          controller: widget.terminal,
          scopeKey: jsonEncode([_activeHostKey(), scope]),
          cwd: cwd,
          hostKey: _activeHostKey(),
        ),
      ),
    );
  }

  void _openGitWorkspace() {
    final conversationId = widget.chat.activeId;
    final cwd = _activeCwd();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GitWorkspacePage(
          connection: widget.connection,
          cwd: cwd,
          hostKey: _activeHostKey(),
          onSendPromptToChat: (prompt) {
            if (conversationId != widget.chat.activeId) {
              widget.chat.selectConversation(
                conversationId,
                currentDraft: _input.text,
              );
            }
            if (widget.chat.activeId != conversationId) return;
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
          hostKey: _activeHostKey(),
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
          hostKey: _activeHostKey(),
          connection: widget.connection,
          workspaceCwd: _activeCwd(),
        ),
      ),
    );
  }

  Future<void> _handleDictate() async {
    widget.feelService.moment(HapticKind.micOn, SoundCue.micOn);
    final origin = widget.chat.activeConversation;
    final host = widget.connection.verifiedHost?.hostKey;
    final agent = widget.connection.currentBackendId;
    final text = await widget.voiceController.dictateOnce(locale: 'zh-CN');
    if (!mounted ||
        !identical(origin, widget.chat.activeConversation) ||
        host != widget.connection.verifiedHost?.hostKey ||
        agent != widget.connection.currentBackendId) {
      return;
    }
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
      case QuickPanelItem.quotaDashboard:
        _openQuota();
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

  void _compactActiveContext() {
    if (!widget.chat.isActiveConversationOnline || widget.chat.running) return;
    if (widget.chat.local) {
      widget.chat.activeConversation!.compact = true;
      widget.chat.persistNow();
      return;
    }
    unawaited(
      widget.chat.sendMessage(
        'Please summarize our progress concisely so we can compact context and continue.',
      ),
    );
  }

  void _openQuota() => _openSettings(route: SettingsRouteId.quotaDashboard);

  void _openUsage() {
    final conv = widget.chat.activeConversation;
    showUsageSheet(
      context,
      usage: conv?.latestUsage,
      modelId: widget.chat.local
          ? conv?.modelId
          : widget.connection.currentCapabilities.currentModelId ??
                conv?.modelId,
      onCompact: widget.chat.isActiveConversationOnline && !widget.chat.running
          ? _compactActiveContext
          : null,
    );
  }

  void _openExportActive() {
    final conv = widget.chat.activeConversation;
    if (conv == null) return;
    showLocalExportSheet(context, conversation: conv);
  }

  void _openInspector(AdaptiveLayoutPlan plan) {
    if (plan.canShowPersistentInspector) {
      setState(() => _inspectorPinned = !_inspectorPinned);
      return;
    }
    _quickPanelKey.currentState?.openPanel();
  }

  Widget _buildSidePanel({
    required AdaptiveLayoutPlan plan,
    required bool isCompactDrawer,
    VoidCallback? onClose,
  }) => ChatSidePanel(
    connection: widget.connection,
    chat: widget.chat,
    interfacePrefs: widget.interfacePrefs,
    registry: widget.sidePanelRegistry,
    activeCwdOverride: _activeCwd(),
    quickItems: isCompactDrawer
        ? widget.interfacePrefs.quickPanelItems
        : const [],
    isCompactDrawer: isCompactDrawer,
    onClose: onClose,
    onSelectQuickItem: isCompactDrawer
        ? (item) => _handleQuickPanelItem(item, plan)
        : null,
    onOpenFiles: widget.connection.isSshVerified ? _openWorkspaceFiles : null,
    onOpenTerminal: widget.connection.isSshVerified ? _openTerminal : null,
    onOpenGit: widget.connection.isSshVerified ? _openGitWorkspace : null,
    onOpenHandoff:
        widget.connection.isSshVerified &&
            widget.chat.activeConversation != null
        ? _openHandoff
        : null,
    onOpenExport: widget.chat.activeConversation != null
        ? _openExportActive
        : null,
    onOpenUsage: widget.chat.activeConversation != null ? _openUsage : null,
    onOpenRemoteSessions: widget.connection.isSshVerified
        ? _openRemoteSessions
        : null,
    onOpenInventory: widget.connection.isSshVerified ? _openInventory : null,
    onOpenSettings: () => _openSettings(route: SettingsRouteId.home),
    onCompactContext: _compactActiveContext,
    onNewChat: _handleNewChat,
  );

  void _handleOpenAgent(AgentProfile agent) {
    final host = widget.connection.verifiedHost;
    if (host == null) return;
    final draft = widget.chat.openForAgent(
      host,
      agent,
      currentDraft: _input.text,
    );
    _input.text = draft;
  }

  Future<void> _newLocal() async {
    final chat = widget.chat;
    final origin = chat.activeId;
    final pref = await chat.catalog.preferred();
    final assistant = (await chat.catalog.assistants())
        .where((a) => a.id == (pref.length == 3 ? pref.last : 'general'))
        .firstOrNull;
    if (assistant != null) {
      final target = await chat.catalog.resolve(assistant);
      if (!mounted || origin != chat.activeId) return;
      if (target != null) {
        _input.text = chat.openLocal(
          target.$1,
          target.$2,
          assistant.localized(
            Localizations.localeOf(context).languageCode == 'zh',
          ),
          currentDraft: _input.text,
        );
        return;
      }
    }
    if (mounted && origin == chat.activeId) {
      _openSettings(route: SettingsRouteId.modelChannels);
    }
  }

  void _newInWorkspace(WorkspaceRecord? workspace) {
    final text = widget.chat.startWorkspace(
      workspace,
      _input.text,
      forceNew: true,
    );
    if (text != null) {
      _input.text = text;
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          Localizations.localeOf(context).languageCode == 'zh'
              ? '请先连接该工作区所属主机并选择 Agent'
              : 'Connect the workspace host and select an agent first',
        ),
      ),
    );
  }

  void _handleNewChat() {
    if (widget.chat.local) {
      unawaited(_newLocal());
      return;
    }
    final host = widget.connection.verifiedHost;
    final agent = widget.connection.selectedAgent;
    if (host == null || agent == null) return;
    widget.feelService.moment(HapticKind.tap);
    final conv = widget.chat.activeConversation;
    if (conv != null &&
        conv.hostKey == host.hostKey &&
        conv.defaultCwd != null) {
      _newInWorkspace(
        widget.workspaces.find(host.hostKey, conv.executionWorkspaceId),
      );
      return;
    }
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
    widget.onRegisterOpenConversation(null);
    WidgetsBinding.instance.removeObserver(this);
    _input.dispose();
    super.dispose();
  }

  Widget _buildDrawer({required VoidCallback onClose}) => ChatDrawer(
    workspaces: widget.workspaces,
    onNewWorkspaceChat: _newInWorkspace,
    connection: widget.connection,
    chat: widget.chat,
    onClose: onClose,
    onNewChat: _handleNewChat,
    onSelectConversation: _handleSelectConversation,
    onSelectHost: (host) =>
        _openSettings(route: SettingsRouteId.hostConnection, initialHost: host),
    onOpenSettings: () => _openSettings(route: SettingsRouteId.home),
    onOpenWorkspaces: _openWorkspaces,
    onOpenQuota: _openQuota,
    onOpenRemoteSessions: _openRemoteSessions,
    onAddNewHost: () => SettingsRouter.pushPage(
      context,
      HostConnectionPage(
        connection: widget.connection,
        chatRunning: false,
        onOpenAgent: _handleOpenAgent,
        addNew: true,
        editorOnly: true,
      ),
    ),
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
          workspaces: widget.workspaces,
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
          onOpenQuota: _openQuota,
          onOpenQuickPanel: () => _quickPanelKey.currentState?.openPanel(),
          onDictate: () => unawaited(_handleDictate()),
          onStartDemo: () => widget.chat.enterDemoMode(),
          onExitDemo: () => widget.chat.exitDemoMode(),
          onExitDemoAndConnect: () {
            widget.chat.exitDemoMode();
            _openSettings(route: SettingsRouteId.hostConnection);
          },
          onOpenGuide: _openQuickStartGuide,
          interfacePrefs: widget.interfacePrefs,
          hardwareEnterSends: widget.workstationPrefs.hardwareEnterSends,
        );

        final chatPage = QuickPanelScaffold(
          key: _quickPanelKey,
          swipeEnabled: widget.interfacePrefs.quickPanelSwipe,
          items: widget.interfacePrefs.quickPanelItems,
          onSelectItem: (item) => _handleQuickPanelItem(item, plan),
          panelBuilder: (context, closePanel) => _buildSidePanel(
            plan: plan,
            isCompactDrawer: true,
            onClose: closePanel,
          ),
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
                    child: _buildSidePanel(
                      plan: plan,
                      isCompactDrawer: false,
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
