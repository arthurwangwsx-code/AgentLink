import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'domain/agent_profile.dart';
import 'domain/host_profile.dart';
import 'l10n/app_localizations.dart';
import 'state/chat_controller.dart';
import 'state/connection_controller.dart';
import 'state/locale_controller.dart';
import 'state/permission_policy_controller.dart';
import 'state/theme_controller.dart';
import 'ui/chat/chat_page.dart';
import 'ui/drawer/chat_drawer.dart';
import 'ui/settings/settings_registry.dart';
import 'ui/settings/settings_router.dart';
import 'ui/shell/edge_drawer_scaffold.dart';
import 'ui/theme/app_theme.dart';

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
  late final ConnectionController _connectionController;
  late final ChatController _chatController;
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
    _connectionController =
        widget.connectionController ??
        ConnectionController(permissionPolicy: _permissionPolicyController);
    _chatController =
        widget.chatController ??
        ChatController(connection: _connectionController);

    unawaited(_localeController.load());
    unawaited(_themeController.load());
    unawaited(_connectionController.permissionPolicy.load());
  }

  @override
  void dispose() {
    if (_ownsChat) _chatController.dispose();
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
        title: 'Agent Chat',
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
  final LocaleController localeController;
  final ThemeController themeController;
  final SettingsRegistry? settingsRegistry;

  const ChatHome({
    super.key,
    required this.connection,
    required this.chat,
    required this.localeController,
    required this.themeController,
    this.settingsRegistry,
  });

  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> with WidgetsBindingObserver {
  final _drawerKey = GlobalKey<EdgeDrawerScaffoldState>();
  final _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await widget.connection.loadHosts();
    final skipArchive = const String.fromEnvironment('QA_HOST').isNotEmpty;
    await widget.chat.loadArchive(skipForQa: skipArchive);
    if (!mounted) return;
    final draft = widget.chat.activeConversation?.draft ?? '';
    if (_input.text.isEmpty && draft.isNotEmpty) {
      _input.text = draft;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      widget.chat.handleAppPaused(currentDraft: _input.text);
    } else if (state == AppLifecycleState.resumed) {
      unawaited(widget.connection.handleAppResumed());
    }
  }

  SettingsDependencies get _settingsDeps => SettingsDependencies(
    connection: widget.connection,
    chat: widget.chat,
    localeController: widget.localeController,
    themeController: widget.themeController,
    onOpenAgent: _handleOpenAgent,
    onClearedHistory: _input.clear,
  );

  void _openSettings({
    SettingsRouteId route = SettingsRouteId.home,
    HostProfile? initialHost,
  }) {
    if (widget.chat.running) return;
    FocusScope.of(context).unfocus();
    SettingsRouter.open(
      context,
      _settingsDeps,
      route: route,
      initialHost: initialHost,
      registry: widget.settingsRegistry,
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
    if (host == null || agent == null || widget.chat.running) return;
    final draft = widget.chat.newConversation(
      host,
      agent,
      currentDraft: _input.text,
    );
    _input.text = draft;
  }

  void _handleSelectConversation(String id) {
    final draft = widget.chat.selectConversation(id, currentDraft: _input.text);
    _input.text = draft;
  }

  Future<void> _handleConnectOrSetup() async {
    if (widget.connection.verifiedHost == null ||
        widget.connection.selectedAgent == null) {
      _openSettings(route: SettingsRouteId.hostConnection);
      return;
    }
    await widget.chat.connectActiveAgent();
  }

  void _handleQuickStatusPill() {
    if (widget.connection.verifiedHost != null) {
      _openSettings(route: SettingsRouteId.agentsBackends);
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.connection, widget.chat]),
      builder: (context, _) {
        return EdgeDrawerScaffold(
          key: _drawerKey,
          enabled: !widget.chat.running,
          drawer: ChatDrawer(
            connection: widget.connection,
            chat: widget.chat,
            onClose: () => _drawerKey.currentState?.closeDrawer(),
            onNewChat: _handleNewChat,
            onSelectConversation: _handleSelectConversation,
            onSelectHost: (host) => _openSettings(
              route: SettingsRouteId.hostConnection,
              initialHost: host,
            ),
            onOpenSettings: () => _openSettings(route: SettingsRouteId.home),
          ),
          child: ChatPage(
            connection: widget.connection,
            chat: widget.chat,
            inputController: _input,
            onOpenDrawer: () => _drawerKey.currentState?.openDrawer(),
            onOpenSettings: () => _openSettings(route: SettingsRouteId.home),
            onOpenQuickConnect: _handleQuickStatusPill,
            onNewChat: _handleNewChat,
            onConnectOrSetup: _handleConnectOrSetup,
          ),
        );
      },
    );
  }
}
