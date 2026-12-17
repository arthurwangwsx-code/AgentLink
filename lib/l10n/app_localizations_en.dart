// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Agent Chat';

  @override
  String get chatsTab => 'Chats';

  @override
  String get settingsTitle => 'Connections & Settings';

  @override
  String get hostsAndChats => 'Hosts & chats';

  @override
  String get newChat => 'New chat';

  @override
  String get searchChatsHint => 'Search chats or hosts';

  @override
  String get noChatsYet => 'No conversations yet';

  @override
  String get emptyChatTitle => 'What would you like to work on?';

  @override
  String get emptyChatSubtitle =>
      'Connect over SSH to Codex, Claude Code, OpenClaw, Hermes, Antigravity, or any ACP agent.';

  @override
  String get emptyChatAction => 'Connect a host';

  @override
  String get connectYourAgent => 'Connect your agent';

  @override
  String get setUpAction => 'Set up';

  @override
  String get connectAction => 'Connect';

  @override
  String get reconnectAction => 'Reconnect';

  @override
  String get disconnectAction => 'Disconnect';

  @override
  String get messagePlaceholder => 'Message your agent…';

  @override
  String get connectBeforeMessaging => 'Connect an agent to start messaging';

  @override
  String get sendTooltip => 'Send';

  @override
  String get stopTooltip => 'Stop';

  @override
  String get waitingReply => 'Thinking…';

  @override
  String get scrollToBottomTooltip => 'Jump to latest';

  @override
  String get copyCode => 'Copy';

  @override
  String get copied => 'Copied';

  @override
  String get copyMessage => 'Copy message';

  @override
  String get archiveIssueBanner =>
      'Local history could not be loaded or saved. Existing archive retained.';

  @override
  String get longReplyPreviewNotice =>
      '\n\n[Preview limited to 64K characters]';

  @override
  String get outputLimitNotice => '\n[Output limit reached]';

  @override
  String get viewLocalConversation => 'Local conversation';

  @override
  String get deleteLocalChatTooltip => 'Delete local chat';

  @override
  String get deleteLocalChatTitle => 'Delete this local chat?';

  @override
  String get deleteLocalChatBody =>
      'Only removes the local history on this device.';

  @override
  String get cancelAction => 'Cancel';

  @override
  String get deleteAction => 'Delete';

  @override
  String get forgetHostTooltip => 'Forget host';

  @override
  String get forgetHostTitle => 'Forget this host on this device?';

  @override
  String get forgetHostBody =>
      'The remote host is unchanged. Existing chats are kept.';

  @override
  String get forgetAction => 'Forget';

  @override
  String get savedHostsSection => 'Saved hosts';

  @override
  String get addHostAction => 'Add SSH host';

  @override
  String get configureHostSection => 'SSH host connection';

  @override
  String get hostAddressLabel => 'Tailscale or SSH address';

  @override
  String get usernameLabel => 'SSH username';

  @override
  String get portLabel => 'Port';

  @override
  String get verifyFingerprintAction => 'Verify host fingerprint';

  @override
  String get fingerprintCompareHint =>
      'Compare against the SHA256 fingerprint from your computer or administrator.';

  @override
  String get verifiedFingerprintLabel => 'Verified SHA256 fingerprint';

  @override
  String get passwordLabel => 'SSH password (this session only)';

  @override
  String get testAndDiscoverAction => 'Test SSH and find agents';

  @override
  String get discoveredAgentsSection => 'Available agents';

  @override
  String get noAgentsFoundHint =>
      'No supported agents found automatically. Configure one manually below.';

  @override
  String get manualBackendToggle => 'Configure backend manually';

  @override
  String get protocolLabel => 'Backend protocol';

  @override
  String get executablePathLabel => 'Absolute executable path';

  @override
  String get workingDirLabel => 'Absolute working directory';

  @override
  String get customBackendTitle => 'Custom Agent';

  @override
  String get openChatAction => 'Open chat';

  @override
  String get appearanceAndLanguageSection => 'Language';

  @override
  String get languageSystem => 'Follow system';

  @override
  String get languageChinese => '简体中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get privacyNotice =>
      'Passwords stay in memory only and are never saved or sent to the model. Chat history stays local on this device.';

  @override
  String get transportLabel => 'SSH';

  @override
  String get pooledLabel => 'Reused SSH';

  @override
  String latencyMs(int ms) {
    return '$ms ms';
  }

  @override
  String get protocolAcp => 'ACP';

  @override
  String get protocolCodex => 'Codex';

  @override
  String get protocolClaude => 'Claude Code';

  @override
  String get stageOffline => 'Not connected';

  @override
  String get stageFingerprint => 'Checking host fingerprint…';

  @override
  String get stageNetwork =>
      'SSH unreachable. Check Tailscale, host address, and port.';

  @override
  String get stageHandshake => 'SSH handshake did not complete.';

  @override
  String get stageUnverified =>
      'Compare the fingerprint below and paste it from a trusted source.';

  @override
  String get stageMismatch =>
      'Host fingerprint mismatch. Credentials were not sent.';

  @override
  String get stageAuthentication =>
      'SSH sign-in failed. Check your username and password on this device.';

  @override
  String get stageSsh => 'SSH verified';

  @override
  String get stageDiscovering => 'Finding installed agents…';

  @override
  String get stageDiscovery =>
      'Discovery failed. Retry or configure the path manually.';

  @override
  String get stageAgentConnecting =>
      'Starting the agent and waiting for handshake…';

  @override
  String get stageAgent =>
      'Agent was not ready. Check its host sign-in, path, and CLI configuration.';

  @override
  String get stageInvalidAgent =>
      'Invalid path or working directory. Use absolute paths without control characters.';

  @override
  String get stageOnline => 'Agent online';

  @override
  String get stageReconnecting => 'Reconnecting SSH…';

  @override
  String get stageStopped => 'Stopped';

  @override
  String get stageUnconfirmed => 'Result unconfirmed; nothing was resent.';

  @override
  String get stageDefault =>
      'Connection incomplete. Check Connections & Settings.';

  @override
  String get recentChatsHeader => 'Recent chats';

  @override
  String get drawerHostsHeader => 'Hosts';

  @override
  String get switchAgentTitle => 'Switch agent or host';

  @override
  String currentHostLabel(String host) {
    return 'Host: $host';
  }
}
