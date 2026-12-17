import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'domain/agent_profile.dart';
import 'domain/host_profile.dart';
import 'l10n/app_localizations.dart';
import 'state/chat_controller.dart';
import 'state/connection_controller.dart';
import 'state/locale_controller.dart';
import 'ui/chat/chat_page.dart';
import 'ui/drawer/chat_drawer.dart';
import 'ui/settings/settings_page.dart';
import 'ui/shell/edge_drawer_scaffold.dart';
import 'ui/theme/app_theme.dart';

void main() => runApp(const AgentChatApp());

class AgentChatApp extends StatefulWidget {
  final ConnectionController? connectionController;
  final ChatController? chatController;
  final LocaleController? localeController;

  const AgentChatApp({
    super.key,
    this.connectionController,
    this.chatController,
    this.localeController,
  });

  @override
  State<AgentChatApp> createState() => _AgentChatAppState();
}

class _AgentChatAppState extends State<AgentChatApp> {
  late final LocaleController _localeController;
  late final ConnectionController _connectionController;
  late final ChatController _chatController;
  late final bool _ownsLocale;
  late final bool _ownsConnection;
  late final bool _ownsChat;

  @override
  void initState() {
    super.initState();
    _ownsLocale = widget.localeController == null;
    _ownsConnection = widget.connectionController == null;
    _ownsChat = widget.chatController == null;

    _localeController = widget.localeController ?? LocaleController();
    _connectionController =
        widget.connectionController ?? ConnectionController();
    _chatController =
        widget.chatController ??
        ChatController(connection: _connectionController);

    unawaited(_localeController.load());
  }

  @override
  void dispose() {
    if (_ownsChat) _chatController.dispose();
    if (_ownsConnection) _connectionController.dispose();
    if (_ownsLocale) _localeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _localeController,
      builder: (context, _) => MaterialApp(
        title: 'Agent Chat',
        debugShowCheckedModeBanner: false,
        locale: _localeController.locale,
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
        ),
      ),
    );
  }
}

class ChatHome extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;
  final LocaleController localeController;

  const ChatHome({
    super.key,
    required this.connection,
    required this.chat,
    required this.localeController,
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
    }
  }

  void _openSettings({HostProfile? initialHost}) {
    if (widget.chat.running) return;
    FocusScope.of(context).unfocus();
    final page = SettingsPage(
      connection: widget.connection,
      localeController: widget.localeController,
      chatRunning: widget.chat.running,
      initialHost: initialHost,
      onOpenAgent: _handleOpenAgent,
    );
    final route = Platform.isIOS
        ? CupertinoPageRoute<void>(builder: (_) => page)
        : MaterialPageRoute<void>(builder: (_) => page);
    Navigator.of(context).push(route);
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
      _openSettings();
      return;
    }
    await widget.chat.connectActiveAgent();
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
            onSelectHost: (host) => _openSettings(initialHost: host),
            onOpenSettings: () => _openSettings(),
          ),
          child: ChatPage(
            connection: widget.connection,
            chat: widget.chat,
            inputController: _input,
            onOpenDrawer: () => _drawerKey.currentState?.openDrawer(),
            onOpenSettings: () => _openSettings(),
            onNewChat: _handleNewChat,
            onConnectOrSetup: _handleConnectOrSetup,
          ),
        );
      },
    );
  }
}
