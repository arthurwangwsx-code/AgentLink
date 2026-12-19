import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'AgentLink'**
  String get appTitle;

  /// No description provided for @chatsTab.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chatsTab;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @hostsAndChats.
  ///
  /// In en, this message translates to:
  /// **'Hosts & chats'**
  String get hostsAndChats;

  /// No description provided for @newChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get newChat;

  /// No description provided for @searchChatsHint.
  ///
  /// In en, this message translates to:
  /// **'Search chats or hosts'**
  String get searchChatsHint;

  /// No description provided for @noChatsYet.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get noChatsYet;

  /// No description provided for @emptyChatTitle.
  ///
  /// In en, this message translates to:
  /// **'What would you like to work on?'**
  String get emptyChatTitle;

  /// No description provided for @emptyChatSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Connect over SSH to Codex, Claude Code, OpenClaw, Hermes, Antigravity, or any ACP agent.'**
  String get emptyChatSubtitle;

  /// No description provided for @emptyChatAction.
  ///
  /// In en, this message translates to:
  /// **'Connect a host'**
  String get emptyChatAction;

  /// No description provided for @connectYourAgent.
  ///
  /// In en, this message translates to:
  /// **'Connect your agent'**
  String get connectYourAgent;

  /// No description provided for @setUpAction.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get setUpAction;

  /// No description provided for @connectAction.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connectAction;

  /// No description provided for @reconnectAction.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get reconnectAction;

  /// No description provided for @disconnectAction.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get disconnectAction;

  /// No description provided for @messagePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Message your agent…'**
  String get messagePlaceholder;

  /// No description provided for @connectBeforeMessaging.
  ///
  /// In en, this message translates to:
  /// **'Connect an agent to start messaging'**
  String get connectBeforeMessaging;

  /// No description provided for @sendTooltip.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sendTooltip;

  /// No description provided for @stopTooltip.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopTooltip;

  /// No description provided for @waitingReply.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get waitingReply;

  /// No description provided for @scrollToBottomTooltip.
  ///
  /// In en, this message translates to:
  /// **'Jump to latest'**
  String get scrollToBottomTooltip;

  /// No description provided for @copyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copyCode;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @copyMessage.
  ///
  /// In en, this message translates to:
  /// **'Copy message'**
  String get copyMessage;

  /// No description provided for @archiveIssueBanner.
  ///
  /// In en, this message translates to:
  /// **'Local history could not be loaded or saved. Existing archive retained.'**
  String get archiveIssueBanner;

  /// No description provided for @longReplyPreviewNotice.
  ///
  /// In en, this message translates to:
  /// **'\n\n[Preview limited to 64K characters]'**
  String get longReplyPreviewNotice;

  /// No description provided for @outputLimitNotice.
  ///
  /// In en, this message translates to:
  /// **'\n[Output limit reached]'**
  String get outputLimitNotice;

  /// No description provided for @viewLocalConversation.
  ///
  /// In en, this message translates to:
  /// **'Local conversation'**
  String get viewLocalConversation;

  /// No description provided for @deleteLocalChatTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete local chat'**
  String get deleteLocalChatTooltip;

  /// No description provided for @deleteLocalChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this local chat?'**
  String get deleteLocalChatTitle;

  /// No description provided for @deleteLocalChatBody.
  ///
  /// In en, this message translates to:
  /// **'Only removes the local history on this device.'**
  String get deleteLocalChatBody;

  /// No description provided for @cancelAction.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancelAction;

  /// No description provided for @deleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteAction;

  /// No description provided for @forgetHostTooltip.
  ///
  /// In en, this message translates to:
  /// **'Forget host'**
  String get forgetHostTooltip;

  /// No description provided for @forgetHostTitle.
  ///
  /// In en, this message translates to:
  /// **'Forget this host on this device?'**
  String get forgetHostTitle;

  /// No description provided for @forgetHostBody.
  ///
  /// In en, this message translates to:
  /// **'The remote host is unchanged. Existing chats are kept.'**
  String get forgetHostBody;

  /// No description provided for @forgetAction.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get forgetAction;

  /// No description provided for @savedHostsSection.
  ///
  /// In en, this message translates to:
  /// **'Saved hosts'**
  String get savedHostsSection;

  /// No description provided for @addHostAction.
  ///
  /// In en, this message translates to:
  /// **'Add SSH host'**
  String get addHostAction;

  /// No description provided for @configureHostSection.
  ///
  /// In en, this message translates to:
  /// **'SSH host connection'**
  String get configureHostSection;

  /// No description provided for @hostAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Tailscale or SSH address'**
  String get hostAddressLabel;

  /// No description provided for @usernameLabel.
  ///
  /// In en, this message translates to:
  /// **'SSH username'**
  String get usernameLabel;

  /// No description provided for @portLabel.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get portLabel;

  /// No description provided for @verifyFingerprintAction.
  ///
  /// In en, this message translates to:
  /// **'Verify host fingerprint'**
  String get verifyFingerprintAction;

  /// No description provided for @fingerprintCompareHint.
  ///
  /// In en, this message translates to:
  /// **'Compare against the SHA256 fingerprint from your computer or administrator.'**
  String get fingerprintCompareHint;

  /// No description provided for @verifiedFingerprintLabel.
  ///
  /// In en, this message translates to:
  /// **'Verified SHA256 fingerprint'**
  String get verifiedFingerprintLabel;

  /// No description provided for @passwordLabel.
  ///
  /// In en, this message translates to:
  /// **'SSH password (this session only)'**
  String get passwordLabel;

  /// No description provided for @testAndDiscoverAction.
  ///
  /// In en, this message translates to:
  /// **'Test SSH and find agents'**
  String get testAndDiscoverAction;

  /// No description provided for @discoveredAgentsSection.
  ///
  /// In en, this message translates to:
  /// **'Available agents'**
  String get discoveredAgentsSection;

  /// No description provided for @noAgentsFoundHint.
  ///
  /// In en, this message translates to:
  /// **'No supported agents found automatically. Configure one manually below.'**
  String get noAgentsFoundHint;

  /// No description provided for @manualBackendToggle.
  ///
  /// In en, this message translates to:
  /// **'Configure backend manually'**
  String get manualBackendToggle;

  /// No description provided for @protocolLabel.
  ///
  /// In en, this message translates to:
  /// **'Backend protocol'**
  String get protocolLabel;

  /// No description provided for @executablePathLabel.
  ///
  /// In en, this message translates to:
  /// **'Absolute executable path'**
  String get executablePathLabel;

  /// No description provided for @workingDirLabel.
  ///
  /// In en, this message translates to:
  /// **'Absolute working directory'**
  String get workingDirLabel;

  /// No description provided for @customBackendTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Agent'**
  String get customBackendTitle;

  /// No description provided for @openChatAction.
  ///
  /// In en, this message translates to:
  /// **'Open chat'**
  String get openChatAction;

  /// No description provided for @appearanceAndLanguageSection.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get appearanceAndLanguageSection;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get languageSystem;

  /// No description provided for @languageChinese.
  ///
  /// In en, this message translates to:
  /// **'简体中文'**
  String get languageChinese;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @privacyNotice.
  ///
  /// In en, this message translates to:
  /// **'Passwords stay in memory only and are never saved or sent to the model. Chat history stays local on this device.'**
  String get privacyNotice;

  /// No description provided for @transportLabel.
  ///
  /// In en, this message translates to:
  /// **'SSH'**
  String get transportLabel;

  /// No description provided for @pooledLabel.
  ///
  /// In en, this message translates to:
  /// **'Reused SSH'**
  String get pooledLabel;

  /// No description provided for @latencyMs.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String latencyMs(int ms);

  /// No description provided for @protocolAcp.
  ///
  /// In en, this message translates to:
  /// **'ACP'**
  String get protocolAcp;

  /// No description provided for @protocolCodex.
  ///
  /// In en, this message translates to:
  /// **'Codex'**
  String get protocolCodex;

  /// No description provided for @protocolClaude.
  ///
  /// In en, this message translates to:
  /// **'Claude Code'**
  String get protocolClaude;

  /// No description provided for @stageOffline.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get stageOffline;

  /// No description provided for @stageFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Checking host fingerprint…'**
  String get stageFingerprint;

  /// No description provided for @stageNetwork.
  ///
  /// In en, this message translates to:
  /// **'SSH unreachable. Check Tailscale, host address, and port.'**
  String get stageNetwork;

  /// No description provided for @stageHandshake.
  ///
  /// In en, this message translates to:
  /// **'SSH handshake did not complete.'**
  String get stageHandshake;

  /// No description provided for @stageUnverified.
  ///
  /// In en, this message translates to:
  /// **'Compare the fingerprint below and paste it from a trusted source.'**
  String get stageUnverified;

  /// No description provided for @stageMismatch.
  ///
  /// In en, this message translates to:
  /// **'Host fingerprint mismatch. Credentials were not sent.'**
  String get stageMismatch;

  /// No description provided for @stageAuthentication.
  ///
  /// In en, this message translates to:
  /// **'SSH sign-in failed. Check your username and password on this device.'**
  String get stageAuthentication;

  /// No description provided for @stageSsh.
  ///
  /// In en, this message translates to:
  /// **'SSH verified'**
  String get stageSsh;

  /// No description provided for @stageDiscovering.
  ///
  /// In en, this message translates to:
  /// **'Finding installed agents…'**
  String get stageDiscovering;

  /// No description provided for @stageDiscovery.
  ///
  /// In en, this message translates to:
  /// **'Discovery failed. Retry or configure the path manually.'**
  String get stageDiscovery;

  /// No description provided for @stageAgentConnecting.
  ///
  /// In en, this message translates to:
  /// **'Starting the agent and waiting for handshake…'**
  String get stageAgentConnecting;

  /// No description provided for @stageAgent.
  ///
  /// In en, this message translates to:
  /// **'Agent was not ready. Check its host sign-in, path, and CLI configuration.'**
  String get stageAgent;

  /// No description provided for @stageInvalidAgent.
  ///
  /// In en, this message translates to:
  /// **'Invalid path or working directory. Use absolute paths without control characters.'**
  String get stageInvalidAgent;

  /// No description provided for @stageOnline.
  ///
  /// In en, this message translates to:
  /// **'Agent online'**
  String get stageOnline;

  /// No description provided for @stageReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting SSH…'**
  String get stageReconnecting;

  /// No description provided for @stageStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get stageStopped;

  /// No description provided for @stageUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Result unconfirmed; nothing was resent.'**
  String get stageUnconfirmed;

  /// No description provided for @stageDefault.
  ///
  /// In en, this message translates to:
  /// **'Connection incomplete. Check Settings.'**
  String get stageDefault;

  /// No description provided for @recentChatsHeader.
  ///
  /// In en, this message translates to:
  /// **'Recent chats'**
  String get recentChatsHeader;

  /// No description provided for @drawerHostsHeader.
  ///
  /// In en, this message translates to:
  /// **'Hosts'**
  String get drawerHostsHeader;

  /// No description provided for @switchAgentTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch agent or host'**
  String get switchAgentTitle;

  /// No description provided for @currentHostLabel.
  ///
  /// In en, this message translates to:
  /// **'Host: {host}'**
  String currentHostLabel(String host);

  /// No description provided for @settingsGroupConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections & Agents'**
  String get settingsGroupConnections;

  /// No description provided for @settingsGroupPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsGroupPreferences;

  /// No description provided for @settingsGroupAbout.
  ///
  /// In en, this message translates to:
  /// **'About & Legal'**
  String get settingsGroupAbout;

  /// No description provided for @settingsEntryHostConnection.
  ///
  /// In en, this message translates to:
  /// **'SSH Hosts & Connection'**
  String get settingsEntryHostConnection;

  /// No description provided for @settingsEntryAgentsBackends.
  ///
  /// In en, this message translates to:
  /// **'Agents & Backends'**
  String get settingsEntryAgentsBackends;

  /// No description provided for @settingsEntryDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Network & Diagnostics'**
  String get settingsEntryDiagnostics;

  /// No description provided for @settingsEntryAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsEntryAppearance;

  /// No description provided for @settingsEntryLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsEntryLanguage;

  /// No description provided for @settingsEntryDataStorage.
  ///
  /// In en, this message translates to:
  /// **'Data & Storage'**
  String get settingsEntryDataStorage;

  /// No description provided for @settingsEntryAbout.
  ///
  /// In en, this message translates to:
  /// **'About AgentLink'**
  String get settingsEntryAbout;

  /// No description provided for @settingsHostSummaryNone.
  ///
  /// In en, this message translates to:
  /// **'Not configured'**
  String get settingsHostSummaryNone;

  /// No description provided for @settingsAgentsSummaryCount.
  ///
  /// In en, this message translates to:
  /// **'{count} discovered'**
  String settingsAgentsSummaryCount(int count);

  /// No description provided for @settingsAgentsSummaryUnverified.
  ///
  /// In en, this message translates to:
  /// **'Verify SSH host first'**
  String get settingsAgentsSummaryUnverified;

  /// No description provided for @settingsStorageSummary.
  ///
  /// In en, this message translates to:
  /// **'{chats} chats · {hosts} hosts'**
  String settingsStorageSummary(int chats, int hosts);

  /// No description provided for @settingsManageAllBackends.
  ///
  /// In en, this message translates to:
  /// **'Manage all backends & manual setup'**
  String get settingsManageAllBackends;

  /// No description provided for @settingsAgentsNeedHostHint.
  ///
  /// In en, this message translates to:
  /// **'Verify an SSH host first to automatically discover installed agents or configure one manually.'**
  String get settingsAgentsNeedHostHint;

  /// No description provided for @settingsGoToHostSetup.
  ///
  /// In en, this message translates to:
  /// **'Open SSH host setup'**
  String get settingsGoToHostSetup;

  /// No description provided for @settingsProtocolGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Supported protocols'**
  String get settingsProtocolGuideTitle;

  /// No description provided for @settingsProtocolAcpDesc.
  ///
  /// In en, this message translates to:
  /// **'ACP v1 JSON-RPC over stdio (Antigravity, Hermes, OpenClaw, and ACP wrappers).'**
  String get settingsProtocolAcpDesc;

  /// No description provided for @settingsProtocolCodexDesc.
  ///
  /// In en, this message translates to:
  /// **'Codex CLI JSONL streaming with automatic thread resume.'**
  String get settingsProtocolCodexDesc;

  /// No description provided for @settingsProtocolClaudeDesc.
  ///
  /// In en, this message translates to:
  /// **'Claude Code stream-json NDJSON streaming with session resume.'**
  String get settingsProtocolClaudeDesc;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @appearanceDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose how AgentLink looks on this device. System mode adapts automatically.'**
  String get appearanceDescription;

  /// No description provided for @languageDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose the interface language. Changes apply immediately.'**
  String get languageDescription;

  /// No description provided for @diagnosticsOverviewSection.
  ///
  /// In en, this message translates to:
  /// **'Connection status'**
  String get diagnosticsOverviewSection;

  /// No description provided for @diagnosticsTransportLabel.
  ///
  /// In en, this message translates to:
  /// **'Transport protocol'**
  String get diagnosticsTransportLabel;

  /// No description provided for @diagnosticsPhaseLabel.
  ///
  /// In en, this message translates to:
  /// **'Current phase'**
  String get diagnosticsPhaseLabel;

  /// No description provided for @diagnosticsPoolingLabel.
  ///
  /// In en, this message translates to:
  /// **'Connection reuse'**
  String get diagnosticsPoolingLabel;

  /// No description provided for @diagnosticsPoolingReused.
  ///
  /// In en, this message translates to:
  /// **'Active pooled SSH channel'**
  String get diagnosticsPoolingReused;

  /// No description provided for @diagnosticsPoolingFresh.
  ///
  /// In en, this message translates to:
  /// **'Direct / idle'**
  String get diagnosticsPoolingFresh;

  /// No description provided for @diagnosticsLatencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Latest RTT'**
  String get diagnosticsLatencyLabel;

  /// No description provided for @diagnosticsLatencyUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not measured'**
  String get diagnosticsLatencyUnknown;

  /// No description provided for @diagnosticsPingAction.
  ///
  /// In en, this message translates to:
  /// **'Measure RTT (Ping)'**
  String get diagnosticsPingAction;

  /// No description provided for @diagnosticsCopyAction.
  ///
  /// In en, this message translates to:
  /// **'Copy sanitized diagnostics'**
  String get diagnosticsCopyAction;

  /// No description provided for @diagnosticsCopiedSnack.
  ///
  /// In en, this message translates to:
  /// **'Sanitized diagnostics copied'**
  String get diagnosticsCopiedSnack;

  /// No description provided for @diagnosticsSanitizedNote.
  ///
  /// In en, this message translates to:
  /// **'Copied diagnostics exclude passwords, fingerprints, hostnames, and chat messages.'**
  String get diagnosticsSanitizedNote;

  /// No description provided for @diagnosticsTailscaleTipsTitle.
  ///
  /// In en, this message translates to:
  /// **'Private network tips'**
  String get diagnosticsTailscaleTipsTitle;

  /// No description provided for @diagnosticsTailscaleTip1.
  ///
  /// In en, this message translates to:
  /// **'Ensure Tailscale is active on both this phone and the target computer.'**
  String get diagnosticsTailscaleTip1;

  /// No description provided for @diagnosticsTailscaleTip2.
  ///
  /// In en, this message translates to:
  /// **'If RTT exceeds 250 ms, check whether Tailscale is routing via a DERP relay instead of direct P2P.'**
  String get diagnosticsTailscaleTip2;

  /// No description provided for @diagnosticsTailscaleTip3.
  ///
  /// In en, this message translates to:
  /// **'Switching Wi-Fi/cellular closes idle SSH links safely; tap Reconnect to resume.'**
  String get diagnosticsTailscaleTip3;

  /// No description provided for @storageSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Local archive'**
  String get storageSummaryTitle;

  /// No description provided for @storageConversationsLabel.
  ///
  /// In en, this message translates to:
  /// **'Local conversations'**
  String get storageConversationsLabel;

  /// No description provided for @storageMessagesLabel.
  ///
  /// In en, this message translates to:
  /// **'Stored messages'**
  String get storageMessagesLabel;

  /// No description provided for @storageSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Archive size'**
  String get storageSizeLabel;

  /// No description provided for @storageSavedHostsLabel.
  ///
  /// In en, this message translates to:
  /// **'Saved SSH hosts'**
  String get storageSavedHostsLabel;

  /// No description provided for @storageStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Archive integrity'**
  String get storageStatusLabel;

  /// No description provided for @storageStatusHealthy.
  ///
  /// In en, this message translates to:
  /// **'Healthy (atomic v2)'**
  String get storageStatusHealthy;

  /// No description provided for @storageStatusReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read-only protection active'**
  String get storageStatusReadOnly;

  /// No description provided for @storageReadOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Existing archive could not be parsed or is from a newer version. Clearing is disabled to avoid overwriting your original data.'**
  String get storageReadOnlyHint;

  /// No description provided for @storageActionsSection.
  ///
  /// In en, this message translates to:
  /// **'Management'**
  String get storageActionsSection;

  /// No description provided for @storageClearChatsAction.
  ///
  /// In en, this message translates to:
  /// **'Clear local chat history'**
  String get storageClearChatsAction;

  /// No description provided for @storageClearChatsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Removes conversations on this device only. Saved hosts remain.'**
  String get storageClearChatsSubtitle;

  /// No description provided for @storageClearChatsConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all local conversations?'**
  String get storageClearChatsConfirmTitle;

  /// No description provided for @storageClearChatsConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'All local chat history on this device will be permanently removed. Your saved SSH hosts and remote computers are unaffected.'**
  String get storageClearChatsConfirmBody;

  /// No description provided for @storageClearChatsDone.
  ///
  /// In en, this message translates to:
  /// **'Local chat history cleared'**
  String get storageClearChatsDone;

  /// No description provided for @storageResetPrefsAction.
  ///
  /// In en, this message translates to:
  /// **'Reset theme & language'**
  String get storageResetPrefsAction;

  /// No description provided for @storageResetPrefsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Restore appearance and language to follow system.'**
  String get storageResetPrefsSubtitle;

  /// No description provided for @storageResetPrefsConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset preferences?'**
  String get storageResetPrefsConfirmTitle;

  /// No description provided for @storageResetPrefsConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Appearance and language will return to system defaults.'**
  String get storageResetPrefsConfirmBody;

  /// No description provided for @storageResetPrefsDone.
  ///
  /// In en, this message translates to:
  /// **'Preferences reset to system defaults'**
  String get storageResetPrefsDone;

  /// No description provided for @confirmAction.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirmAction;

  /// No description provided for @aboutVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aboutVersionLabel;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Universal cross-platform frontend for private SSH and multi-protocol AI agents.'**
  String get aboutTagline;

  /// No description provided for @aboutSupportedStack.
  ///
  /// In en, this message translates to:
  /// **'Transports: SSH (extensible) · Backends: ACP, Codex, Claude Code'**
  String get aboutSupportedStack;

  /// No description provided for @aboutLinksSection.
  ///
  /// In en, this message translates to:
  /// **'Documentation & legal'**
  String get aboutLinksSection;

  /// No description provided for @aboutChangelogTitle.
  ///
  /// In en, this message translates to:
  /// **'Release notes'**
  String get aboutChangelogTitle;

  /// No description provided for @aboutChangelogSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Version history and recent highlights'**
  String get aboutChangelogSubtitle;

  /// No description provided for @aboutPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy & security'**
  String get aboutPrivacyTitle;

  /// No description provided for @aboutPrivacySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Credentials, host verification, and local-only storage'**
  String get aboutPrivacySubtitle;

  /// No description provided for @aboutLicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Open-source licenses'**
  String get aboutLicensesTitle;

  /// No description provided for @aboutLicensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Third-party libraries and attributions'**
  String get aboutLicensesSubtitle;

  /// No description provided for @aboutReleaseInfoSection.
  ///
  /// In en, this message translates to:
  /// **'Support & compliance'**
  String get aboutReleaseInfoSection;

  /// No description provided for @aboutHomepageLabel.
  ///
  /// In en, this message translates to:
  /// **'Homepage'**
  String get aboutHomepageLabel;

  /// No description provided for @aboutSupportLabel.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get aboutSupportLabel;

  /// No description provided for @aboutLegalLabel.
  ///
  /// In en, this message translates to:
  /// **'Compliance notice'**
  String get aboutLegalLabel;

  /// No description provided for @changelogV030.
  ///
  /// In en, this message translates to:
  /// **'Modular universal architecture with SSH connection pooling, Codex/Claude Code/ACP adapters, Codex-aligned swipe drawer, full i18n, and extensible Settings Hub.'**
  String get changelogV030;

  /// No description provided for @changelogV020.
  ///
  /// In en, this message translates to:
  /// **'Added persistent atomic local archive, multi-conversation search/management, safe Markdown preview, and automated QA gates.'**
  String get changelogV020;

  /// No description provided for @changelogV010.
  ///
  /// In en, this message translates to:
  /// **'Initial private Tailscale SSH + ACP v1 streaming chat MVP for Android and iOS.'**
  String get changelogV010;

  /// No description provided for @privacyCardCredTitle.
  ///
  /// In en, this message translates to:
  /// **'Memory-only credentials'**
  String get privacyCardCredTitle;

  /// No description provided for @privacyCardCredBody.
  ///
  /// In en, this message translates to:
  /// **'SSH passwords live only in active memory for the current run. They are never written to disk, logs, diagnostics, or sent to any AI model.'**
  String get privacyCardCredBody;

  /// No description provided for @privacyCardTrustTitle.
  ///
  /// In en, this message translates to:
  /// **'Mandatory SHA256 host pinning'**
  String get privacyCardTrustTitle;

  /// No description provided for @privacyCardTrustBody.
  ///
  /// In en, this message translates to:
  /// **'Host keys are checked before authentication. Missing or mismatched fingerprints immediately abort connection without transmitting credentials.'**
  String get privacyCardTrustBody;

  /// No description provided for @privacyCardLocalTitle.
  ///
  /// In en, this message translates to:
  /// **'Local-only chat history'**
  String get privacyCardLocalTitle;

  /// No description provided for @privacyCardLocalBody.
  ///
  /// In en, this message translates to:
  /// **'Conversations and drafts stay in your device\'s private application support storage with atomic writes and no background cloud sync.'**
  String get privacyCardLocalBody;

  /// No description provided for @privacyCardRenderTitle.
  ///
  /// In en, this message translates to:
  /// **'Safe reply rendering'**
  String get privacyCardRenderTitle;

  /// No description provided for @privacyCardRenderBody.
  ///
  /// In en, this message translates to:
  /// **'Markdown replies block remote image fetching to prevent tracking and do not auto-open external links. Remote agent permission requests default to cancelled.'**
  String get privacyCardRenderBody;

  /// No description provided for @modelSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Model & reasoning'**
  String get modelSheetTitle;

  /// No description provided for @modelSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get modelSectionTitle;

  /// No description provided for @reasoningEffortSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Reasoning effort'**
  String get reasoningEffortSectionTitle;

  /// No description provided for @permissionModeSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Permission mode'**
  String get permissionModeSectionTitle;

  /// No description provided for @saveAsBackendDefault.
  ///
  /// In en, this message translates to:
  /// **'Save as default for this backend'**
  String get saveAsBackendDefault;

  /// No description provided for @noDynamicModelsHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to inspect models advertised by this backend, or use its default model.'**
  String get noDynamicModelsHint;

  /// No description provided for @effortNotSupportedHint.
  ///
  /// In en, this message translates to:
  /// **'This backend or model does not expose adjustable reasoning effort.'**
  String get effortNotSupportedHint;

  /// No description provided for @modelChipDefault.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get modelChipDefault;

  /// No description provided for @plusPanelTitle.
  ///
  /// In en, this message translates to:
  /// **'Add to message'**
  String get plusPanelTitle;

  /// No description provided for @attachPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get attachPhotos;

  /// No description provided for @attachCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get attachCamera;

  /// No description provided for @attachFile.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get attachFile;

  /// No description provided for @fullscreenDraftTitle.
  ///
  /// In en, this message translates to:
  /// **'Compose message'**
  String get fullscreenDraftTitle;

  /// No description provided for @doneAction.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get doneAction;

  /// No description provided for @attachmentLimitReached.
  ///
  /// In en, this message translates to:
  /// **'Up to 9 attachments per message.'**
  String get attachmentLimitReached;

  /// No description provided for @uploadingAttachments.
  ///
  /// In en, this message translates to:
  /// **'Preparing & uploading attachments…'**
  String get uploadingAttachments;

  /// No description provided for @sendModeTitle.
  ///
  /// In en, this message translates to:
  /// **'While agent is running'**
  String get sendModeTitle;

  /// No description provided for @sendModeQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue after current turn'**
  String get sendModeQueue;

  /// No description provided for @sendModeInterrupt.
  ///
  /// In en, this message translates to:
  /// **'Stop & send now'**
  String get sendModeInterrupt;

  /// No description provided for @queuedCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} queued'**
  String queuedCountLabel(int count);

  /// No description provided for @quoteAction.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get quoteAction;

  /// No description provided for @regenerateAction.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get regenerateAction;

  /// No description provided for @thinkingLabel.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get thinkingLabel;

  /// No description provided for @turnProcessSummary.
  ///
  /// In en, this message translates to:
  /// **'{steps} steps'**
  String turnProcessSummary(int steps);

  /// No description provided for @toolGroupSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} tool calls'**
  String toolGroupSummary(int count);

  /// No description provided for @permissionCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Permission required'**
  String get permissionCardTitle;

  /// No description provided for @permissionDeny.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get permissionDeny;

  /// No description provided for @permissionAllowOnce.
  ///
  /// In en, this message translates to:
  /// **'Allow once'**
  String get permissionAllowOnce;

  /// No description provided for @permissionAllowForChat.
  ///
  /// In en, this message translates to:
  /// **'Allow for chat'**
  String get permissionAllowForChat;

  /// No description provided for @permissionAllowForChatConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-approve tool requests in this chat?'**
  String get permissionAllowForChatConfirmTitle;

  /// No description provided for @permissionAllowForChatConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Subsequent permission requests in this conversation will be approved automatically until you turn it off.'**
  String get permissionAllowForChatConfirmBody;

  /// No description provided for @permissionAutoBanner.
  ///
  /// In en, this message translates to:
  /// **'Auto-approving tool permissions in this chat'**
  String get permissionAutoBanner;

  /// No description provided for @permissionAutoDisable.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get permissionAutoDisable;

  /// No description provided for @planReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Plan ready for review'**
  String get planReviewTitle;

  /// No description provided for @planApproveAction.
  ///
  /// In en, this message translates to:
  /// **'Approve plan'**
  String get planApproveAction;

  /// No description provided for @planDismissAction.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get planDismissAction;

  /// No description provided for @changesSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Changed files ({count})'**
  String changesSummaryTitle(int count);

  /// No description provided for @viewDiffAction.
  ///
  /// In en, this message translates to:
  /// **'View diff'**
  String get viewDiffAction;

  /// No description provided for @diffViewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get diffViewerTitle;

  /// No description provided for @copyPatchAction.
  ///
  /// In en, this message translates to:
  /// **'Copy patch'**
  String get copyPatchAction;

  /// No description provided for @settingsEntryPermissionPolicy.
  ///
  /// In en, this message translates to:
  /// **'Tool permissions'**
  String get settingsEntryPermissionPolicy;

  /// No description provided for @permissionPolicyAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto-approve by default'**
  String get permissionPolicyAuto;

  /// No description provided for @permissionPolicyAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Allow routine tool requests in all chats, including edits and commands. Read-only restrictions, custom rules, destructive safeguards and mandatory human confirmations still apply.'**
  String get permissionPolicyAutoDesc;

  /// No description provided for @permissionPolicyAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask every time'**
  String get permissionPolicyAsk;

  /// No description provided for @permissionPolicyAskDesc.
  ///
  /// In en, this message translates to:
  /// **'Show an approval card in chat before a remote agent runs privileged actions (recommended).'**
  String get permissionPolicyAskDesc;

  /// No description provided for @permissionPolicyStrictDeny.
  ///
  /// In en, this message translates to:
  /// **'Strict read-only'**
  String get permissionPolicyStrictDeny;

  /// No description provided for @permissionPolicyStrictDenyDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically decline all remote agent permission requests without prompting.'**
  String get permissionPolicyStrictDenyDesc;

  /// No description provided for @permissionPolicyPageHint.
  ///
  /// In en, this message translates to:
  /// **'Sets the default permission policy for new sessions. You can still allow or decline individual requests inside a chat.'**
  String get permissionPolicyPageHint;

  /// No description provided for @tofuConnectAction.
  ///
  /// In en, this message translates to:
  /// **'Connect (verify on first use)'**
  String get tofuConnectAction;

  /// No description provided for @tofuDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Trust this SSH host?'**
  String get tofuDialogTitle;

  /// No description provided for @tofuDialogBody.
  ///
  /// In en, this message translates to:
  /// **'First time connecting to this host. Verify the SHA256 fingerprint below matches your computer before trusting:'**
  String get tofuDialogBody;

  /// No description provided for @tofuTrustAndContinue.
  ///
  /// In en, this message translates to:
  /// **'Trust & connect'**
  String get tofuTrustAndContinue;

  /// No description provided for @stageFileUpload.
  ///
  /// In en, this message translates to:
  /// **'Attachment upload or image processing failed.'**
  String get stageFileUpload;

  /// No description provided for @slashCommandsHeader.
  ///
  /// In en, this message translates to:
  /// **'Commands'**
  String get slashCommandsHeader;

  /// No description provided for @workspaceFilesHeader.
  ///
  /// In en, this message translates to:
  /// **'Workspace files'**
  String get workspaceFilesHeader;

  /// No description provided for @slashNewDesc.
  ///
  /// In en, this message translates to:
  /// **'Start a fresh conversation'**
  String get slashNewDesc;

  /// No description provided for @slashModelDesc.
  ///
  /// In en, this message translates to:
  /// **'Switch model and reasoning effort'**
  String get slashModelDesc;

  /// No description provided for @slashModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Switch permission or plan mode'**
  String get slashModeDesc;

  /// No description provided for @slashClearDesc.
  ///
  /// In en, this message translates to:
  /// **'Clear current composer draft'**
  String get slashClearDesc;

  /// No description provided for @selectRemoteDirectory.
  ///
  /// In en, this message translates to:
  /// **'Select remote directory'**
  String get selectRemoteDirectory;

  /// No description provided for @toggleHiddenFiles.
  ///
  /// In en, this message translates to:
  /// **'Toggle hidden files'**
  String get toggleHiddenFiles;

  /// No description provided for @parentDirectory.
  ///
  /// In en, this message translates to:
  /// **'Parent directory'**
  String get parentDirectory;

  /// No description provided for @emptySubdirectories.
  ///
  /// In en, this message translates to:
  /// **'No subdirectories'**
  String get emptySubdirectories;

  /// No description provided for @useThisDirectory.
  ///
  /// In en, this message translates to:
  /// **'Use this directory'**
  String get useThisDirectory;

  /// No description provided for @workspacesTitle.
  ///
  /// In en, this message translates to:
  /// **'Workspaces'**
  String get workspacesTitle;

  /// No description provided for @addWorkspaceAction.
  ///
  /// In en, this message translates to:
  /// **'Add workspace'**
  String get addWorkspaceAction;

  /// No description provided for @connectHostFirstForWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Connect to an SSH host first to browse and manage workspaces.'**
  String get connectHostFirstForWorkspaces;

  /// No description provided for @searchWorkspacesHint.
  ///
  /// In en, this message translates to:
  /// **'Search workspaces…'**
  String get searchWorkspacesHint;

  /// No description provided for @noWorkspacesYet.
  ///
  /// In en, this message translates to:
  /// **'No workspaces added yet'**
  String get noWorkspacesYet;

  /// No description provided for @renameWorkspaceAction.
  ///
  /// In en, this message translates to:
  /// **'Rename workspace'**
  String get renameWorkspaceAction;

  /// No description provided for @browseFilesAction.
  ///
  /// In en, this message translates to:
  /// **'Browse files'**
  String get browseFilesAction;

  /// No description provided for @pinAction.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get pinAction;

  /// No description provided for @unpinAction.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpinAction;

  /// No description provided for @removeAction.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeAction;

  /// No description provided for @workspaceFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Workspace files'**
  String get workspaceFilesTitle;

  /// No description provided for @workspaceFilesShort.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get workspaceFilesShort;

  /// No description provided for @searchWorkspaceFilesHint.
  ///
  /// In en, this message translates to:
  /// **'Search files by name…'**
  String get searchWorkspaceFilesHint;

  /// No description provided for @searchResultsLabel.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get searchResultsLabel;

  /// No description provided for @emptyDirectory.
  ///
  /// In en, this message translates to:
  /// **'Empty directory'**
  String get emptyDirectory;

  /// No description provided for @mentionInChatAction.
  ///
  /// In en, this message translates to:
  /// **'Mention in chat'**
  String get mentionInChatAction;

  /// No description provided for @shareAction.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareAction;

  /// No description provided for @filePreviewTruncatedNotice.
  ///
  /// In en, this message translates to:
  /// **'Large file truncated to 512 KB for preview.'**
  String get filePreviewTruncatedNotice;

  /// No description provided for @refreshAction.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refreshAction;

  /// No description provided for @switchHostTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch host'**
  String get switchHostTitle;

  /// No description provided for @noSavedHostsYet.
  ///
  /// In en, this message translates to:
  /// **'No saved SSH hosts yet'**
  String get noSavedHostsYet;

  /// No description provided for @renameHostAction.
  ///
  /// In en, this message translates to:
  /// **'Rename host'**
  String get renameHostAction;

  /// No description provided for @terminalTitle.
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get terminalTitle;

  /// No description provided for @pasteAction.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get pasteAction;

  /// No description provided for @copySelectionAction.
  ///
  /// In en, this message translates to:
  /// **'Copy selection'**
  String get copySelectionAction;

  /// No description provided for @clearAction.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearAction;

  /// No description provided for @fontSizeIncrease.
  ///
  /// In en, this message translates to:
  /// **'Larger text'**
  String get fontSizeIncrease;

  /// No description provided for @fontSizeDecrease.
  ///
  /// In en, this message translates to:
  /// **'Smaller text'**
  String get fontSizeDecrease;

  /// No description provided for @terminalPreferTmux.
  ///
  /// In en, this message translates to:
  /// **'Persist session with tmux'**
  String get terminalPreferTmux;

  /// No description provided for @newTerminalTabAction.
  ///
  /// In en, this message translates to:
  /// **'New tab'**
  String get newTerminalTabAction;

  /// No description provided for @searchChatsAndMessagesHint.
  ///
  /// In en, this message translates to:
  /// **'Search chats & messages…'**
  String get searchChatsAndMessagesHint;

  /// No description provided for @showArchivedLabel.
  ///
  /// In en, this message translates to:
  /// **'Show archived'**
  String get showArchivedLabel;

  /// No description provided for @noMatchingChats.
  ///
  /// In en, this message translates to:
  /// **'No matching conversations'**
  String get noMatchingChats;

  /// No description provided for @restoreAction.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restoreAction;

  /// No description provided for @conversationDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Conversation details'**
  String get conversationDetailsTitle;

  /// No description provided for @renameChatAction.
  ///
  /// In en, this message translates to:
  /// **'Rename conversation'**
  String get renameChatAction;

  /// No description provided for @noActiveConversation.
  ///
  /// In en, this message translates to:
  /// **'Open a conversation to inspect details.'**
  String get noActiveConversation;

  /// No description provided for @turnsCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Turns'**
  String get turnsCountLabel;

  /// No description provided for @toolCallsCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Tool calls'**
  String get toolCallsCountLabel;

  /// No description provided for @changedFilesCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Changed files'**
  String get changedFilesCountLabel;

  /// No description provided for @elapsedTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Elapsed'**
  String get elapsedTimeLabel;

  /// No description provided for @exportConversationAction.
  ///
  /// In en, this message translates to:
  /// **'Export & share'**
  String get exportConversationAction;

  /// No description provided for @sessionContextHeader.
  ///
  /// In en, this message translates to:
  /// **'Session context'**
  String get sessionContextHeader;

  /// No description provided for @hostLabel.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get hostLabel;

  /// No description provided for @workspaceLabel.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get workspaceLabel;

  /// No description provided for @backendLabel.
  ///
  /// In en, this message translates to:
  /// **'Backend'**
  String get backendLabel;

  /// No description provided for @exportAndShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Export & share locally'**
  String get exportAndShareTitle;

  /// No description provided for @exportRedactionNotice.
  ///
  /// In en, this message translates to:
  /// **'API keys, tokens, private keys, and local home usernames are automatically redacted.'**
  String get exportRedactionNotice;

  /// No description provided for @exportScopeSingle.
  ///
  /// In en, this message translates to:
  /// **'This reply'**
  String get exportScopeSingle;

  /// No description provided for @exportScopeConversation.
  ///
  /// In en, this message translates to:
  /// **'Full chat'**
  String get exportScopeConversation;

  /// No description provided for @includeThinkingLabel.
  ///
  /// In en, this message translates to:
  /// **'Include thinking'**
  String get includeThinkingLabel;

  /// No description provided for @includeToolsLabel.
  ///
  /// In en, this message translates to:
  /// **'Include tool summaries'**
  String get includeToolsLabel;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get filterRunning;

  /// No description provided for @filterNeedsApproval.
  ///
  /// In en, this message translates to:
  /// **'Approval'**
  String get filterNeedsApproval;

  /// No description provided for @filterPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get filterPinned;

  /// No description provided for @newFolderAction.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get newFolderAction;

  /// No description provided for @folderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get folderNameHint;

  /// No description provided for @moveToFolderAction.
  ///
  /// In en, this message translates to:
  /// **'Move to folder'**
  String get moveToFolderAction;

  /// No description provided for @noFolderOption.
  ///
  /// In en, this message translates to:
  /// **'No folder'**
  String get noFolderOption;

  /// No description provided for @archiveAction.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get archiveAction;

  /// No description provided for @archivedUndoNotice.
  ///
  /// In en, this message translates to:
  /// **'Conversation archived'**
  String get archivedUndoNotice;

  /// No description provided for @undoAction.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoAction;

  /// No description provided for @selectMultipleAction.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get selectMultipleAction;

  /// No description provided for @selectedCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedCountLabel(int count);

  /// No description provided for @editAndResendAction.
  ///
  /// In en, this message translates to:
  /// **'Edit & resend'**
  String get editAndResendAction;

  /// No description provided for @forkFromHereAction.
  ///
  /// In en, this message translates to:
  /// **'Fork from here'**
  String get forkFromHereAction;

  /// No description provided for @wrapCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Wrap'**
  String get wrapCodeLabel;

  /// No description provided for @settingsEntryShortcutsNotifications.
  ///
  /// In en, this message translates to:
  /// **'Keyboard & notifications'**
  String get settingsEntryShortcutsNotifications;

  /// No description provided for @hardwareKeyboardSection.
  ///
  /// In en, this message translates to:
  /// **'External keyboard'**
  String get hardwareKeyboardSection;

  /// No description provided for @hardwareEnterSendsTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter sends message'**
  String get hardwareEnterSendsTitle;

  /// No description provided for @hardwareEnterSendsDesc.
  ///
  /// In en, this message translates to:
  /// **'Send with Enter and insert newline with Shift+Enter. Otherwise Ctrl/Cmd+Enter sends.'**
  String get hardwareEnterSendsDesc;

  /// No description provided for @hardwareDoubleEscHint.
  ///
  /// In en, this message translates to:
  /// **'Double-press Esc within 500ms to stop an active agent turn.'**
  String get hardwareDoubleEscHint;

  /// No description provided for @notificationsSection.
  ///
  /// In en, this message translates to:
  /// **'Background notifications'**
  String get notificationsSection;

  /// No description provided for @turnNotificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Notify when turn completes or needs approval'**
  String get turnNotificationsTitle;

  /// No description provided for @turnNotificationsDesc.
  ///
  /// In en, this message translates to:
  /// **'Send a redacted local notification if the app is backgrounded while an agent is working.'**
  String get turnNotificationsDesc;

  /// No description provided for @turnCompletedNotificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent reply finished'**
  String get turnCompletedNotificationTitle;

  /// No description provided for @approvalNeededNotificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent awaiting tool approval'**
  String get approvalNeededNotificationTitle;

  /// No description provided for @stagePrivateKeyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Private key format or passphrase is invalid.'**
  String get stagePrivateKeyInvalid;

  /// No description provided for @hostDisplayNameOptional.
  ///
  /// In en, this message translates to:
  /// **'Display name (optional)'**
  String get hostDisplayNameOptional;

  /// No description provided for @authMethodLabel.
  ///
  /// In en, this message translates to:
  /// **'Authentication'**
  String get authMethodLabel;

  /// No description provided for @authMethodPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authMethodPassword;

  /// No description provided for @authMethodPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private key'**
  String get authMethodPrivateKey;

  /// No description provided for @privateKeyPemLabel.
  ///
  /// In en, this message translates to:
  /// **'SSH private key (PEM / OpenSSH)'**
  String get privateKeyPemLabel;

  /// No description provided for @importKeyFileAction.
  ///
  /// In en, this message translates to:
  /// **'Import key file'**
  String get importKeyFileAction;

  /// No description provided for @keyPassphraseOptionalLabel.
  ///
  /// In en, this message translates to:
  /// **'Key passphrase (optional)'**
  String get keyPassphraseOptionalLabel;

  /// No description provided for @rememberCredentialsTitle.
  ///
  /// In en, this message translates to:
  /// **'Remember credentials securely'**
  String get rememberCredentialsTitle;

  /// No description provided for @rememberCredentialsDesc.
  ///
  /// In en, this message translates to:
  /// **'Store password or private key in OS Keychain / Keystore on this device.'**
  String get rememberCredentialsDesc;

  /// No description provided for @autoReconnectLastHostTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-reconnect last host'**
  String get autoReconnectLastHostTitle;

  /// No description provided for @autoReconnectLastHostDesc.
  ///
  /// In en, this message translates to:
  /// **'Reconnect automatically on launch when credentials are saved.'**
  String get autoReconnectLastHostDesc;

  /// No description provided for @advancedHostEnvTitle.
  ///
  /// In en, this message translates to:
  /// **'Default directory, PATH & environment'**
  String get advancedHostEnvTitle;

  /// No description provided for @defaultWorkingDirOptional.
  ///
  /// In en, this message translates to:
  /// **'Default working directory (optional)'**
  String get defaultWorkingDirOptional;

  /// No description provided for @extraPathOptionalLabel.
  ///
  /// In en, this message translates to:
  /// **'Extra PATH prefix (optional)'**
  String get extraPathOptionalLabel;

  /// No description provided for @envVarsLabel.
  ///
  /// In en, this message translates to:
  /// **'Environment variables (KEY=VALUE per line)'**
  String get envVarsLabel;

  /// No description provided for @linkStepTcp.
  ///
  /// In en, this message translates to:
  /// **'TCP connection'**
  String get linkStepTcp;

  /// No description provided for @linkStepFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Host fingerprint verification'**
  String get linkStepFingerprint;

  /// No description provided for @linkStepAuth.
  ///
  /// In en, this message translates to:
  /// **'SSH authentication'**
  String get linkStepAuth;

  /// No description provided for @linkStepDiscovery.
  ///
  /// In en, this message translates to:
  /// **'Discovering remote agents'**
  String get linkStepDiscovery;

  /// No description provided for @networkDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection & network details'**
  String get networkDetailsTitle;

  /// No description provided for @connectionStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get connectionStatusLabel;

  /// No description provided for @latencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Latency'**
  String get latencyLabel;

  /// No description provided for @freshConnectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Fresh'**
  String get freshConnectionLabel;

  /// No description provided for @measureLatencyAction.
  ///
  /// In en, this message translates to:
  /// **'Measure latency'**
  String get measureLatencyAction;

  /// No description provided for @customAgentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom agents'**
  String get customAgentsTitle;

  /// No description provided for @customAgentsCountSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{count} custom CLI(s) on this host'**
  String customAgentsCountSubtitle(int count);

  /// No description provided for @addCustomAgentAction.
  ///
  /// In en, this message translates to:
  /// **'Add custom agent'**
  String get addCustomAgentAction;

  /// No description provided for @editCustomAgentTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit custom agent'**
  String get editCustomAgentTitle;

  /// No description provided for @noCustomAgentsYet.
  ///
  /// In en, this message translates to:
  /// **'No custom agent CLIs configured for this host yet.'**
  String get noCustomAgentsYet;

  /// No description provided for @agentDisplayNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get agentDisplayNameLabel;

  /// No description provided for @commandLineLabel.
  ///
  /// In en, this message translates to:
  /// **'Command line'**
  String get commandLineLabel;

  /// No description provided for @saveAction.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveAction;

  /// No description provided for @savedNotice.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get savedNotice;

  /// No description provided for @configureAgentTooltip.
  ///
  /// In en, this message translates to:
  /// **'Configure agent'**
  String get configureAgentTooltip;

  /// No description provided for @defaultModelPolicySection.
  ///
  /// In en, this message translates to:
  /// **'New chat defaults'**
  String get defaultModelPolicySection;

  /// No description provided for @policyFollowLast.
  ///
  /// In en, this message translates to:
  /// **'Follow last used'**
  String get policyFollowLast;

  /// No description provided for @policyPinnedDefault.
  ///
  /// In en, this message translates to:
  /// **'Pinned default'**
  String get policyPinnedDefault;

  /// No description provided for @policyFollowLastDesc.
  ///
  /// In en, this message translates to:
  /// **'Switching model or effort in chat updates the default for future new chats.'**
  String get policyFollowLastDesc;

  /// No description provided for @policyPinnedDefaultDesc.
  ///
  /// In en, this message translates to:
  /// **'In-chat switches stay temporary and will not overwrite your saved default.'**
  String get policyPinnedDefaultDesc;

  /// No description provided for @instructionsAndOverridesSection.
  ///
  /// In en, this message translates to:
  /// **'Instructions & launch overrides'**
  String get instructionsAndOverridesSection;

  /// No description provided for @instructionFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Instruction files (AGENTS.md)'**
  String get instructionFilesTitle;

  /// No description provided for @instructionFileEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'File is empty or does not exist yet. Type instructions and tap Save to create it.'**
  String get instructionFileEmptyHint;

  /// No description provided for @instructionFileSaved.
  ///
  /// In en, this message translates to:
  /// **'Instruction file saved to remote host'**
  String get instructionFileSaved;

  /// No description provided for @instructionFileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save instruction file'**
  String get instructionFileSaveFailed;

  /// No description provided for @extraCliArgsLabel.
  ///
  /// In en, this message translates to:
  /// **'Extra CLI arguments (optional)'**
  String get extraCliArgsLabel;

  /// No description provided for @handoffTitle.
  ///
  /// In en, this message translates to:
  /// **'Continue in another Agent'**
  String get handoffTitle;

  /// No description provided for @handoffSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pick another Agent on this host to hand over the current context.'**
  String get handoffSubtitle;

  /// No description provided for @handoffNoOtherAgents.
  ///
  /// In en, this message translates to:
  /// **'No other Agent backends available on this host yet.'**
  String get handoffNoOtherAgents;

  /// No description provided for @handoffBriefLabel.
  ///
  /// In en, this message translates to:
  /// **'Handoff summary (editable)'**
  String get handoffBriefLabel;

  /// No description provided for @handoffStartAction.
  ///
  /// In en, this message translates to:
  /// **'Open in selected Agent'**
  String get handoffStartAction;

  /// No description provided for @usageSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Context & token usage'**
  String get usageSheetTitle;

  /// No description provided for @usageUnavailableHint.
  ///
  /// In en, this message translates to:
  /// **'This backend has not reported token usage for the current turn yet.'**
  String get usageUnavailableHint;

  /// No description provided for @contextWindowLabel.
  ///
  /// In en, this message translates to:
  /// **'Context window'**
  String get contextWindowLabel;

  /// No description provided for @inputTokensLabel.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get inputTokensLabel;

  /// No description provided for @outputTokensLabel.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get outputTokensLabel;

  /// No description provided for @cachedTokensLabel.
  ///
  /// In en, this message translates to:
  /// **'Cached'**
  String get cachedTokensLabel;

  /// No description provided for @compactContextAction.
  ///
  /// In en, this message translates to:
  /// **'Compact context (/compact)'**
  String get compactContextAction;

  /// No description provided for @slashHandoffDesc.
  ///
  /// In en, this message translates to:
  /// **'Hand off this conversation to another Agent'**
  String get slashHandoffDesc;

  /// No description provided for @slashCompactDesc.
  ///
  /// In en, this message translates to:
  /// **'Ask the Agent to summarize & compact context'**
  String get slashCompactDesc;

  /// No description provided for @copyFullOutputAction.
  ///
  /// In en, this message translates to:
  /// **'Copy full output'**
  String get copyFullOutputAction;

  /// No description provided for @stepArgsHeader.
  ///
  /// In en, this message translates to:
  /// **'Arguments'**
  String get stepArgsHeader;

  /// No description provided for @stepOutputHeader.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get stepOutputHeader;

  /// No description provided for @outputTruncatedNotice.
  ///
  /// In en, this message translates to:
  /// **'Display capped at 60K (Copy gets full text)'**
  String get outputTruncatedNotice;

  /// No description provided for @stepNoOutput.
  ///
  /// In en, this message translates to:
  /// **'No output recorded for this step.'**
  String get stepNoOutput;

  /// No description provided for @agentQuestionTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent needs your input'**
  String get agentQuestionTitle;

  /// No description provided for @otherAnswerAction.
  ///
  /// In en, this message translates to:
  /// **'Other…'**
  String get otherAnswerAction;

  /// No description provided for @typeAnswerHint.
  ///
  /// In en, this message translates to:
  /// **'Type your answer…'**
  String get typeAnswerHint;

  /// No description provided for @submitAnswerAction.
  ///
  /// In en, this message translates to:
  /// **'Submit answer'**
  String get submitAnswerAction;

  /// No description provided for @answeredReceiptPrefix.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get answeredReceiptPrefix;

  /// No description provided for @composerAnswerPendingHint.
  ///
  /// In en, this message translates to:
  /// **'Sending text will answer the pending question'**
  String get composerAnswerPendingHint;

  /// No description provided for @retryTurnAction.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryTurnAction;

  /// No description provided for @continueTurnAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueTurnAction;

  /// No description provided for @starterRepoOverview.
  ///
  /// In en, this message translates to:
  /// **'Summarize this repository structure'**
  String get starterRepoOverview;

  /// No description provided for @starterGitChanges.
  ///
  /// In en, this message translates to:
  /// **'Review recent git changes'**
  String get starterGitChanges;

  /// No description provided for @starterRunTests.
  ///
  /// In en, this message translates to:
  /// **'Run tests and diagnose any issues'**
  String get starterRunTests;

  /// No description provided for @previewCodeAction.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get previewCodeAction;

  /// No description provided for @askAgentFixPreview.
  ///
  /// In en, this message translates to:
  /// **'Ask Agent to adjust'**
  String get askAgentFixPreview;

  /// No description provided for @commandRulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Command guardrails & audit'**
  String get commandRulesTitle;

  /// No description provided for @rulesTabLabel.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get rulesTabLabel;

  /// No description provided for @auditLogTabLabel.
  ///
  /// In en, this message translates to:
  /// **'Audit log'**
  String get auditLogTabLabel;

  /// No description provided for @addCommandRuleAction.
  ///
  /// In en, this message translates to:
  /// **'Add command rule'**
  String get addCommandRuleAction;

  /// No description provided for @commandPatternLabel.
  ///
  /// In en, this message translates to:
  /// **'Regex or keyword pattern'**
  String get commandPatternLabel;

  /// No description provided for @ruleDescriptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get ruleDescriptionLabel;

  /// No description provided for @ruleActionAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get ruleActionAllow;

  /// No description provided for @ruleActionAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask'**
  String get ruleActionAsk;

  /// No description provided for @ruleActionDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get ruleActionDeny;

  /// No description provided for @autoAllowReadOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-allow safe read-only commands'**
  String get autoAllowReadOnlyTitle;

  /// No description provided for @autoAllowReadOnlyDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically allow single read-only commands like git status, ls, rg, and cat.'**
  String get autoAllowReadOnlyDesc;

  /// No description provided for @builtInGuardrailsSection.
  ///
  /// In en, this message translates to:
  /// **'Mandatory destructive guardrails'**
  String get builtInGuardrailsSection;

  /// No description provided for @customRulesSection.
  ///
  /// In en, this message translates to:
  /// **'Custom rules'**
  String get customRulesSection;

  /// No description provided for @auditLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No tool permission decisions recorded yet.'**
  String get auditLogEmpty;

  /// No description provided for @generateEd25519KeyAction.
  ///
  /// In en, this message translates to:
  /// **'Generate Ed25519 key'**
  String get generateEd25519KeyAction;

  /// No description provided for @generatedPublicKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Ed25519 key generated'**
  String get generatedPublicKeyTitle;

  /// No description provided for @generatedPublicKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Private key filled into form. Run this command on your computer to authorize the public key:'**
  String get generatedPublicKeyHint;

  /// No description provided for @remoteSessionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Remote desktop sessions'**
  String get remoteSessionsTitle;

  /// No description provided for @noRemoteSessionsFound.
  ///
  /// In en, this message translates to:
  /// **'No recent Codex or Claude Code sessions found on this host.'**
  String get noRemoteSessionsFound;

  /// No description provided for @takeOverSessionAction.
  ///
  /// In en, this message translates to:
  /// **'Take over'**
  String get takeOverSessionAction;

  /// No description provided for @taskTimelineTitle.
  ///
  /// In en, this message translates to:
  /// **'Task progress'**
  String get taskTimelineTitle;

  /// No description provided for @inChatSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Find in conversation…'**
  String get inChatSearchHint;

  /// No description provided for @gitWorkspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Workspace Git'**
  String get gitWorkspaceTitle;

  /// No description provided for @notAGitRepository.
  ///
  /// In en, this message translates to:
  /// **'Current workspace directory is not a Git repository.'**
  String get notAGitRepository;

  /// No description provided for @askAgentReviewCommit.
  ///
  /// In en, this message translates to:
  /// **'Review & commit'**
  String get askAgentReviewCommit;

  /// No description provided for @workingTreeClean.
  ///
  /// In en, this message translates to:
  /// **'Working tree clean — no modified files.'**
  String get workingTreeClean;

  /// No description provided for @subagentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Subagents'**
  String get subagentsTitle;

  /// No description provided for @noSubagentsActive.
  ///
  /// In en, this message translates to:
  /// **'No subagents spawned in this conversation.'**
  String get noSubagentsActive;

  /// No description provided for @agentInventoryTitle.
  ///
  /// In en, this message translates to:
  /// **'MCP, skills & CLI versions'**
  String get agentInventoryTitle;

  /// No description provided for @cliVersionsSection.
  ///
  /// In en, this message translates to:
  /// **'Detected CLI versions'**
  String get cliVersionsSection;

  /// No description provided for @mcpServersSection.
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get mcpServersSection;

  /// No description provided for @skillsAndCommandsSection.
  ///
  /// In en, this message translates to:
  /// **'Skills & workflow commands'**
  String get skillsAndCommandsSection;

  /// No description provided for @noneDetectedLabel.
  ///
  /// In en, this message translates to:
  /// **'None detected'**
  String get noneDetectedLabel;

  /// No description provided for @encryptedBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup & migration'**
  String get encryptedBackupTitle;

  /// No description provided for @encryptedBackupDesc.
  ///
  /// In en, this message translates to:
  /// **'Export or restore hosts and conversations using PBKDF2 + AES-256-GCM (.acfbak). Plaintext secrets stay out of backups.'**
  String get encryptedBackupDesc;

  /// No description provided for @backupPassphraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Backup passphrase (min 6 chars)'**
  String get backupPassphraseLabel;

  /// No description provided for @backupPassphraseMinHint.
  ///
  /// In en, this message translates to:
  /// **'Please enter a passphrase of at least 6 characters.'**
  String get backupPassphraseMinHint;

  /// No description provided for @exportEncryptedAction.
  ///
  /// In en, this message translates to:
  /// **'Export backup'**
  String get exportEncryptedAction;

  /// No description provided for @importEncryptedAction.
  ///
  /// In en, this message translates to:
  /// **'Import backup'**
  String get importEncryptedAction;

  /// No description provided for @backupExportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup ready to share.'**
  String get backupExportSuccess;

  /// No description provided for @backupImportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Restored {count} conversation(s) from encrypted backup.'**
  String backupImportSuccess(int count);

  /// No description provided for @backupImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to decrypt or verify backup. Check passphrase and file.'**
  String get backupImportFailed;

  /// No description provided for @modelChannelsTitle.
  ///
  /// In en, this message translates to:
  /// **'Model channels'**
  String get modelChannelsTitle;

  /// No description provided for @addModelChannelAction.
  ///
  /// In en, this message translates to:
  /// **'Add channel'**
  String get addModelChannelAction;

  /// No description provided for @noModelChannelsYet.
  ///
  /// In en, this message translates to:
  /// **'Add a cloud or LAN model for your assistants.'**
  String get noModelChannelsYet;

  /// No description provided for @channelNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Channel name'**
  String get channelNameLabel;

  /// No description provided for @fetchModelsAction.
  ///
  /// In en, this message translates to:
  /// **'Fetch models'**
  String get fetchModelsAction;

  /// No description provided for @channelModelsCsvLabel.
  ///
  /// In en, this message translates to:
  /// **'Model IDs (comma separated)'**
  String get channelModelsCsvLabel;

  /// No description provided for @autoResumeBannerText.
  ///
  /// In en, this message translates to:
  /// **'Turn was interrupted by disconnect. Continue from where it stopped?'**
  String get autoResumeBannerText;

  /// No description provided for @alternateEndpointsHint.
  ///
  /// In en, this message translates to:
  /// **'Alternate endpoints (optional, host:port per line, e.g. LAN/Tailscale)'**
  String get alternateEndpointsHint;

  /// No description provided for @greetingMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get greetingMorning;

  /// No description provided for @greetingNoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get greetingNoon;

  /// No description provided for @greetingAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get greetingAfternoon;

  /// No description provided for @greetingEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greetingEvening;

  /// No description provided for @greetingNight.
  ///
  /// In en, this message translates to:
  /// **'Late night'**
  String get greetingNight;

  /// No description provided for @heroSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What would you like to do today?'**
  String get heroSubtitle;

  /// No description provided for @chatModeStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get chatModeStandard;

  /// No description provided for @chatModePlan.
  ///
  /// In en, this message translates to:
  /// **'Plan mode'**
  String get chatModePlan;

  /// No description provided for @chatModeAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask only'**
  String get chatModeAsk;

  /// No description provided for @chatPermissionSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Permissions for this chat'**
  String get chatPermissionSheetTitle;

  /// No description provided for @permReadOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get permReadOnlyTitle;

  /// No description provided for @permReadOnlyDesc.
  ///
  /// In en, this message translates to:
  /// **'Inspect files only, make no edits'**
  String get permReadOnlyDesc;

  /// No description provided for @permWorkspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit workspace'**
  String get permWorkspaceTitle;

  /// No description provided for @permWorkspaceDesc.
  ///
  /// In en, this message translates to:
  /// **'Edit files inside workspace, ask outside'**
  String get permWorkspaceDesc;

  /// No description provided for @permFullAccessTitle.
  ///
  /// In en, this message translates to:
  /// **'Full access'**
  String get permFullAccessTitle;

  /// No description provided for @permFullAccessDesc.
  ///
  /// In en, this message translates to:
  /// **'Execute directly without asking'**
  String get permFullAccessDesc;

  /// No description provided for @defaultBadgeLabel.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get defaultBadgeLabel;

  /// No description provided for @fullAccessConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable full access?'**
  String get fullAccessConfirmTitle;

  /// No description provided for @fullAccessConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Tools will run automatically in this conversation. Mandatory destructive command guardrails still apply.'**
  String get fullAccessConfirmBody;

  /// No description provided for @starterWorkspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Explore workspace'**
  String get starterWorkspaceTitle;

  /// No description provided for @starterWorkspaceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'List files and projects'**
  String get starterWorkspaceSubtitle;

  /// No description provided for @starterScriptTitle.
  ///
  /// In en, this message translates to:
  /// **'Write a quick script'**
  String get starterScriptTitle;

  /// No description provided for @starterScriptSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Count word frequency & run it'**
  String get starterScriptSubtitle;

  /// No description provided for @starterProjectTitle.
  ///
  /// In en, this message translates to:
  /// **'New project'**
  String get starterProjectTitle;

  /// No description provided for @starterProjectSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Node.js with tests'**
  String get starterProjectSubtitle;

  /// No description provided for @starterGitTitle.
  ///
  /// In en, this message translates to:
  /// **'Explain Git'**
  String get starterGitTitle;

  /// No description provided for @starterGitSubtitle.
  ///
  /// In en, this message translates to:
  /// **'rebase vs merge'**
  String get starterGitSubtitle;

  /// No description provided for @tipPasteImage.
  ///
  /// In en, this message translates to:
  /// **'Screenshots and stickers from your keyboard can be pasted right into the input'**
  String get tipPasteImage;

  /// No description provided for @tipSwipeQuickPanel.
  ///
  /// In en, this message translates to:
  /// **'Swipe left anywhere in chat to open the Quick Panel without interrupting streaming'**
  String get tipSwipeQuickPanel;

  /// No description provided for @tipConcurrentChats.
  ///
  /// In en, this message translates to:
  /// **'Create or switch conversations anytime — active turns keep running in the background'**
  String get tipConcurrentChats;

  /// No description provided for @tipSlashCommands.
  ///
  /// In en, this message translates to:
  /// **'Type / for slash commands or @ to mention remote workspace files'**
  String get tipSlashCommands;

  /// No description provided for @composerMessageAgentHint.
  ///
  /// In en, this message translates to:
  /// **'Message {agent}…'**
  String composerMessageAgentHint(String agent);

  /// No description provided for @headerNewChatTitle.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get headerNewChatTitle;

  /// No description provided for @headerConnectedLine.
  ///
  /// In en, this message translates to:
  /// **'Connected · {host} · SSH'**
  String headerConnectedLine(String host);

  /// No description provided for @headerDisconnectedLine.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get headerDisconnectedLine;

  /// No description provided for @interfaceSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Interface'**
  String get interfaceSettingsTitle;

  /// No description provided for @interfaceSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Haptics, sounds, swipe panel, tables & display'**
  String get interfaceSettingsSubtitle;

  /// No description provided for @feelSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Sound & haptics'**
  String get feelSectionTitle;

  /// No description provided for @feelHapticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback'**
  String get feelHapticsTitle;

  /// No description provided for @feelHapticsDesc.
  ///
  /// In en, this message translates to:
  /// **'Subtle taps on buttons & switches; distinct rhythms for done, approval, question, and errors'**
  String get feelHapticsDesc;

  /// No description provided for @feelStreamHapticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Streaming output haptics'**
  String get feelStreamHapticsTitle;

  /// No description provided for @feelStreamHapticsDesc.
  ///
  /// In en, this message translates to:
  /// **'Gentle pulses while replies stream: faint for prose, firmer for paragraphs, crisp for code & tools'**
  String get feelStreamHapticsDesc;

  /// No description provided for @feelSoundsTitle.
  ///
  /// In en, this message translates to:
  /// **'Interface sounds'**
  String get feelSoundsTitle;

  /// No description provided for @feelSoundsDesc.
  ///
  /// In en, this message translates to:
  /// **'Subtle chimes for send, done, approval, question, error & toggles; obeys silent mode'**
  String get feelSoundsDesc;

  /// No description provided for @feelLaunchSoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Startup chime'**
  String get feelLaunchSoundTitle;

  /// No description provided for @feelLaunchSoundDesc.
  ///
  /// In en, this message translates to:
  /// **'Play a short subtle tone when the app launches'**
  String get feelLaunchSoundDesc;

  /// No description provided for @quickPanelSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Swipe-left quick entry'**
  String get quickPanelSectionTitle;

  /// No description provided for @quickPanelSwipeTitle.
  ///
  /// In en, this message translates to:
  /// **'Swipe left to open'**
  String get quickPanelSwipeTitle;

  /// No description provided for @quickPanelSwipeDesc.
  ///
  /// In en, this message translates to:
  /// **'Swipe right-to-left in chat. Horizontally scrollable code blocks and tables are unaffected.'**
  String get quickPanelSwipeDesc;

  /// No description provided for @quickPanelVisibleItemsTitle.
  ///
  /// In en, this message translates to:
  /// **'Visible entries'**
  String get quickPanelVisibleItemsTitle;

  /// No description provided for @quickPanelTitle.
  ///
  /// In en, this message translates to:
  /// **'Quick panel'**
  String get quickPanelTitle;

  /// No description provided for @quickPanelEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'None selected'**
  String get quickPanelEmptyHint;

  /// No description provided for @quickItemInspector.
  ///
  /// In en, this message translates to:
  /// **'Session details'**
  String get quickItemInspector;

  /// No description provided for @quickItemGit.
  ///
  /// In en, this message translates to:
  /// **'Workspace Git'**
  String get quickItemGit;

  /// No description provided for @quickItemFiles.
  ///
  /// In en, this message translates to:
  /// **'Workspace files'**
  String get quickItemFiles;

  /// No description provided for @quickItemTerminal.
  ///
  /// In en, this message translates to:
  /// **'Remote terminal'**
  String get quickItemTerminal;

  /// No description provided for @quickItemInventory.
  ///
  /// In en, this message translates to:
  /// **'MCP & plugins'**
  String get quickItemInventory;

  /// No description provided for @quickItemRemoteSessions.
  ///
  /// In en, this message translates to:
  /// **'Remote sessions'**
  String get quickItemRemoteSessions;

  /// No description provided for @quickItemSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get quickItemSettings;

  /// No description provided for @tableTintSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Table background'**
  String get tableTintSectionTitle;

  /// No description provided for @tableTintFollowTitle.
  ///
  /// In en, this message translates to:
  /// **'Follow theme'**
  String get tableTintFollowTitle;

  /// No description provided for @tableTintFollowDesc.
  ///
  /// In en, this message translates to:
  /// **'Tinted header, body follows page background'**
  String get tableTintFollowDesc;

  /// No description provided for @tableTintFillTitle.
  ///
  /// In en, this message translates to:
  /// **'Tinted stripes'**
  String get tableTintFillTitle;

  /// No description provided for @tableTintFillDesc.
  ///
  /// In en, this message translates to:
  /// **'Alternating soft row tint for easier scanning'**
  String get tableTintFillDesc;

  /// No description provided for @tableTintNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'No fill'**
  String get tableTintNoneTitle;

  /// No description provided for @tableTintNoneDesc.
  ///
  /// In en, this message translates to:
  /// **'Clean grid lines only, lightest look'**
  String get tableTintNoneDesc;

  /// No description provided for @chatDisplaySectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat & work view display'**
  String get chatDisplaySectionTitle;

  /// No description provided for @showCodeWorkViewTitle.
  ///
  /// In en, this message translates to:
  /// **'Show code work view'**
  String get showCodeWorkViewTitle;

  /// No description provided for @stepDisplayModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Work step detail'**
  String get stepDisplayModeTitle;

  /// No description provided for @stepModeCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get stepModeCompact;

  /// No description provided for @stepModeSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get stepModeSummary;

  /// No description provided for @stepModeDetailed.
  ///
  /// In en, this message translates to:
  /// **'Detailed'**
  String get stepModeDetailed;

  /// No description provided for @stepCollapseTimingTitle.
  ///
  /// In en, this message translates to:
  /// **'Collapse work steps'**
  String get stepCollapseTimingTitle;

  /// No description provided for @stepCollapseAfterTurn.
  ///
  /// In en, this message translates to:
  /// **'After reply finishes'**
  String get stepCollapseAfterTurn;

  /// No description provided for @stepCollapseOnNextMsg.
  ///
  /// In en, this message translates to:
  /// **'On next message'**
  String get stepCollapseOnNextMsg;

  /// No description provided for @collapsedReplyScopeTitle.
  ///
  /// In en, this message translates to:
  /// **'Show when collapsed'**
  String get collapsedReplyScopeTitle;

  /// No description provided for @collapsedReplyAll.
  ///
  /// In en, this message translates to:
  /// **'All replies'**
  String get collapsedReplyAll;

  /// No description provided for @collapsedReplyFinalOnly.
  ///
  /// In en, this message translates to:
  /// **'Final answer only'**
  String get collapsedReplyFinalOnly;

  /// No description provided for @telemetryDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Performance & usage'**
  String get telemetryDetailTitle;

  /// No description provided for @telemetryCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get telemetryCompact;

  /// No description provided for @telemetryDetailed.
  ///
  /// In en, this message translates to:
  /// **'Detailed'**
  String get telemetryDetailed;

  /// No description provided for @chatSendingSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Sending & interaction'**
  String get chatSendingSectionTitle;

  /// No description provided for @busySendModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Send while AI works'**
  String get busySendModeTitle;

  /// No description provided for @busySendModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Applies to Agent conversations'**
  String get busySendModeDesc;

  /// No description provided for @busySendQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get busySendQueue;

  /// No description provided for @busySendSteer.
  ///
  /// In en, this message translates to:
  /// **'Interrupt & send'**
  String get busySendSteer;

  /// No description provided for @linkOpenModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Open links in'**
  String get linkOpenModeTitle;

  /// No description provided for @linkOpenInApp.
  ///
  /// In en, this message translates to:
  /// **'In-app sheet'**
  String get linkOpenInApp;

  /// No description provided for @linkOpenExternal.
  ///
  /// In en, this message translates to:
  /// **'Default browser'**
  String get linkOpenExternal;

  /// No description provided for @maxConcurrentUploadsTitle.
  ///
  /// In en, this message translates to:
  /// **'Concurrent file uploads'**
  String get maxConcurrentUploadsTitle;

  /// No description provided for @concurrentUploadsValue.
  ///
  /// In en, this message translates to:
  /// **'{count} files'**
  String concurrentUploadsValue(int count);

  /// No description provided for @systemPermissionsTitle.
  ///
  /// In en, this message translates to:
  /// **'System permissions'**
  String get systemPermissionsTitle;

  /// No description provided for @systemPermissionsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Permissions used by app features'**
  String get systemPermissionsSubtitle;

  /// No description provided for @permGroupAlerts.
  ///
  /// In en, this message translates to:
  /// **'Reply alerts'**
  String get permGroupAlerts;

  /// No description provided for @permAllowNotifications.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get permAllowNotifications;

  /// No description provided for @permGroupVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice input'**
  String get permGroupVoice;

  /// No description provided for @permAllowMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone'**
  String get permAllowMicrophone;

  /// No description provided for @permStatusEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get permStatusEnabled;

  /// No description provided for @permStatusDisabled.
  ///
  /// In en, this message translates to:
  /// **'Not enabled'**
  String get permStatusDisabled;

  /// No description provided for @openLinkExternalAction.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get openLinkExternalAction;

  /// No description provided for @credentialSavedTag.
  ///
  /// In en, this message translates to:
  /// **'Credentials saved'**
  String get credentialSavedTag;

  /// No description provided for @credentialNotSavedTag.
  ///
  /// In en, this message translates to:
  /// **'Password not saved'**
  String get credentialNotSavedTag;

  /// No description provided for @quickReconnectTooltip.
  ///
  /// In en, this message translates to:
  /// **'Reconnect now'**
  String get quickReconnectTooltip;

  /// No description provided for @cloneHostTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clone host config'**
  String get cloneHostTooltip;

  /// No description provided for @hostClonedNotice.
  ///
  /// In en, this message translates to:
  /// **'Host config copied to form. Adjust fields and connect.'**
  String get hostClonedNotice;

  /// No description provided for @cloneAndCreateAgentTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clone & create Agent'**
  String get cloneAndCreateAgentTooltip;

  /// No description provided for @cloneAndCreateAgentTitle.
  ///
  /// In en, this message translates to:
  /// **'Clone & create Agent'**
  String get cloneAndCreateAgentTitle;

  /// No description provided for @quickAddAgentOnHostAction.
  ///
  /// In en, this message translates to:
  /// **'Quick add another Agent on this host'**
  String get quickAddAgentOnHostAction;

  /// No description provided for @saveAndConnectAction.
  ///
  /// In en, this message translates to:
  /// **'Save & connect'**
  String get saveAndConnectAction;

  /// No description provided for @copySuffixLabel.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copySuffixLabel;

  /// No description provided for @allHostsFilter.
  ///
  /// In en, this message translates to:
  /// **'All hosts'**
  String get allHostsFilter;

  /// No description provided for @addNewHostTitle.
  ///
  /// In en, this message translates to:
  /// **'New host'**
  String get addNewHostTitle;

  /// No description provided for @editingHostTitle.
  ///
  /// In en, this message translates to:
  /// **'Editing: {host}'**
  String editingHostTitle(String host);

  /// No description provided for @cloningHostTitle.
  ///
  /// In en, this message translates to:
  /// **'New host (copied)'**
  String get cloningHostTitle;

  /// No description provided for @saveHostOnlyAction.
  ///
  /// In en, this message translates to:
  /// **'Save host profile'**
  String get saveHostOnlyAction;

  /// No description provided for @hostSavedNotice.
  ///
  /// In en, this message translates to:
  /// **'Host profile saved.'**
  String get hostSavedNotice;

  /// No description provided for @reuseSameHostCredsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reuse credentials from original host'**
  String get reuseSameHostCredsTitle;

  /// No description provided for @reuseSameHostCredsDesc.
  ///
  /// In en, this message translates to:
  /// **'Only applies when address, port, user and fingerprint match.'**
  String get reuseSameHostCredsDesc;

  /// No description provided for @hostStatusOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get hostStatusOnline;

  /// No description provided for @hostStatusReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting'**
  String get hostStatusReconnecting;

  /// No description provided for @hostStatusError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get hostStatusError;

  /// No description provided for @hostStatusOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get hostStatusOffline;

  /// No description provided for @currentHostBadge.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get currentHostBadge;

  /// No description provided for @connectedHostsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} connected'**
  String connectedHostsCount(int count);

  /// No description provided for @autoReconnectingBanner.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting to {host} (attempt {attempt}/{max})…'**
  String autoReconnectingBanner(String host, int attempt, int max);

  /// No description provided for @autoReconnectFailedBanner.
  ///
  /// In en, this message translates to:
  /// **'Auto-reconnect failed after {max} attempts: {reason}'**
  String autoReconnectFailedBanner(int max, String reason);

  /// No description provided for @headerReconnectingLine.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting ({attempt}/{max}) · {host}'**
  String headerReconnectingLine(int attempt, int max, String host);

  /// No description provided for @headerReconnectFailedLine.
  ///
  /// In en, this message translates to:
  /// **'Reconnect failed · {host}'**
  String headerReconnectFailedLine(String host);

  /// No description provided for @headerOfflineHostLine.
  ///
  /// In en, this message translates to:
  /// **'Offline · {host}'**
  String headerOfflineHostLine(String host);

  /// No description provided for @retryReconnectAction.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryReconnectAction;

  /// No description provided for @hostSettingsAction.
  ///
  /// In en, this message translates to:
  /// **'Host setup'**
  String get hostSettingsAction;

  /// No description provided for @onboardingSkipAction.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get onboardingSkipAction;

  /// No description provided for @onboardingNextAction.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get onboardingNextAction;

  /// No description provided for @onboardingStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Your private AI Agents, in your pocket'**
  String get onboardingStep1Title;

  /// No description provided for @onboardingStep1Body.
  ///
  /// In en, this message translates to:
  /// **'Connect directly over SSH or Tailscale to Codex, Claude Code, OpenClaw, Hermes, and AGY running on your own Mac or Linux machines. No cloud relay — credentials stay in your device Keychain.'**
  String get onboardingStep1Body;

  /// No description provided for @onboardingStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Multi-host, concurrent chats & fast gestures'**
  String get onboardingStep2Title;

  /// No description provided for @onboardingStep2Body.
  ///
  /// In en, this message translates to:
  /// **'Manage multiple computers side by side, run concurrent chats without blocking, swipe from the left edge for hosts & history, and swipe from the right edge for Git, Files, and Terminal.'**
  String get onboardingStep2Body;

  /// No description provided for @onboardingStep3Title.
  ///
  /// In en, this message translates to:
  /// **'How would you like to start?'**
  String get onboardingStep3Title;

  /// No description provided for @onboardingStep3Body.
  ///
  /// In en, this message translates to:
  /// **'Connect your own host right away, read the 2-minute computer setup guide, or explore everything immediately in Offline Demo Mode.'**
  String get onboardingStep3Body;

  /// No description provided for @onboardingConnectHostAction.
  ///
  /// In en, this message translates to:
  /// **'Connect my first host'**
  String get onboardingConnectHostAction;

  /// No description provided for @onboardingTryDemoAction.
  ///
  /// In en, this message translates to:
  /// **'Try Interactive Demo (Offline)'**
  String get onboardingTryDemoAction;

  /// No description provided for @onboardingOpenGuideAction.
  ///
  /// In en, this message translates to:
  /// **'Computer setup & SSH guide'**
  String get onboardingOpenGuideAction;

  /// No description provided for @onboardingLegalNotice.
  ///
  /// In en, this message translates to:
  /// **'By continuing, you acknowledge our Privacy Policy and Terms of Service. All chats and SSH credentials remain local on your device.'**
  String get onboardingLegalNotice;

  /// No description provided for @demoModeBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'Interactive Demo Mode (Offline Sandbox)'**
  String get demoModeBannerTitle;

  /// No description provided for @demoModeBannerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Simulated multi-host & streaming workspace — no SSH server required.'**
  String get demoModeBannerSubtitle;

  /// No description provided for @exitDemoAction.
  ///
  /// In en, this message translates to:
  /// **'Exit demo'**
  String get exitDemoAction;

  /// No description provided for @exitDemoAndConnectAction.
  ///
  /// In en, this message translates to:
  /// **'Connect my host'**
  String get exitDemoAndConnectAction;

  /// No description provided for @settingsEntryOnboardingHelp.
  ///
  /// In en, this message translates to:
  /// **'New user guide & demo'**
  String get settingsEntryOnboardingHelp;

  /// No description provided for @settingsOnboardingHelpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome tour, SSH setup commands, troubleshooting & demo mode'**
  String get settingsOnboardingHelpSubtitle;

  /// No description provided for @replayOnboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Replay welcome tour'**
  String get replayOnboardingTitle;

  /// No description provided for @replayOnboardingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Walk through AgentLink\'s core workflow and gestures again'**
  String get replayOnboardingSubtitle;

  /// No description provided for @quickStartGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Setup guide & troubleshooting'**
  String get quickStartGuideTitle;

  /// No description provided for @quickStartGuideSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Mac/Linux SSH, Tailscale, Agent CLI commands & Connection Doctor'**
  String get quickStartGuideSubtitle;

  /// No description provided for @demoModeToggleTitle.
  ///
  /// In en, this message translates to:
  /// **'Interactive Demo Mode'**
  String get demoModeToggleTitle;

  /// No description provided for @demoModeToggleSubtitleOn.
  ///
  /// In en, this message translates to:
  /// **'Currently running offline sandbox — tap to exit'**
  String get demoModeToggleSubtitleOn;

  /// No description provided for @demoModeToggleSubtitleOff.
  ///
  /// In en, this message translates to:
  /// **'Try multi-host chats, model switching & diffs without an SSH server'**
  String get demoModeToggleSubtitleOff;

  /// No description provided for @guideTabSsh.
  ///
  /// In en, this message translates to:
  /// **'SSH & Network'**
  String get guideTabSsh;

  /// No description provided for @guideTabAgents.
  ///
  /// In en, this message translates to:
  /// **'Agent CLIs'**
  String get guideTabAgents;

  /// No description provided for @guideTabTips.
  ///
  /// In en, this message translates to:
  /// **'Gestures & Multi-Host'**
  String get guideTabTips;

  /// No description provided for @guideTabDoctor.
  ///
  /// In en, this message translates to:
  /// **'Troubleshoot'**
  String get guideTabDoctor;

  /// No description provided for @guideMacSshTitle.
  ///
  /// In en, this message translates to:
  /// **'1. Enable SSH on macOS'**
  String get guideMacSshTitle;

  /// No description provided for @guideMacSshBody.
  ///
  /// In en, this message translates to:
  /// **'Open System Settings → General → Sharing → enable Remote Login, then allow your user account.'**
  String get guideMacSshBody;

  /// No description provided for @guideLinuxSshTitle.
  ///
  /// In en, this message translates to:
  /// **'2. Enable SSH on Ubuntu / Linux'**
  String get guideLinuxSshTitle;

  /// No description provided for @guideLinuxSshBody.
  ///
  /// In en, this message translates to:
  /// **'Install and start OpenSSH Server so AgentLink can reach your host on LAN or Tailscale.'**
  String get guideLinuxSshBody;

  /// No description provided for @guideTailscaleTitle.
  ///
  /// In en, this message translates to:
  /// **'3. Connect securely anywhere with Tailscale'**
  String get guideTailscaleTitle;

  /// No description provided for @guideTailscaleBody.
  ///
  /// In en, this message translates to:
  /// **'Install Tailscale on both your phone and computer, then run this command on your computer to copy its private 100.x IP address:'**
  String get guideTailscaleBody;

  /// No description provided for @guideKeyAuthTitle.
  ///
  /// In en, this message translates to:
  /// **'4. Recommended: One-tap Ed25519 SSH Key'**
  String get guideKeyAuthTitle;

  /// No description provided for @guideKeyAuthBody.
  ///
  /// In en, this message translates to:
  /// **'In SSH Host & Connection → Private Key, tap Generate Ed25519 Key and paste the copied command on your computer for passwordless auto-reconnect.'**
  String get guideKeyAuthBody;

  /// No description provided for @guideAgentsCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify installed Agent CLIs on your computer'**
  String get guideAgentsCheckTitle;

  /// No description provided for @guideAgentsCheckBody.
  ///
  /// In en, this message translates to:
  /// **'AgentLink automatically discovers Codex, Claude Code, OpenClaw, Hermes, and AGY in your PATH. Run this command to check which binaries are available:'**
  String get guideAgentsCheckBody;

  /// No description provided for @guidePathTipTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent installed via nvm / Homebrew / uv not found?'**
  String get guidePathTipTitle;

  /// No description provided for @guidePathTipBody.
  ///
  /// In en, this message translates to:
  /// **'Non-interactive SSH shells may omit user PATH entries. Open SSH Host → Advanced Environment and add your bin folder (for example `/opt/homebrew/bin:~/.local/bin`).'**
  String get guidePathTipBody;

  /// No description provided for @guideGesturesTitle.
  ///
  /// In en, this message translates to:
  /// **'Core gestures & productivity shortcuts'**
  String get guideGesturesTitle;

  /// No description provided for @guideGesturesBody.
  ///
  /// In en, this message translates to:
  /// **'• Swipe from the left edge: open multi-host filter & conversation drawer.\n• Swipe from the right edge: open quick tools (Git, Files, Terminal, Inspector).\n• Type `@` in the composer: mention files from your remote workspace.\n• Clone host / Clone Agent: duplicate an existing server or backend in one tap.'**
  String get guideGesturesBody;

  /// No description provided for @doctorHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection Doctor'**
  String get doctorHeaderTitle;

  /// No description provided for @doctorHeaderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Match your connection status below to see the exact cause and fix command.'**
  String get doctorHeaderSubtitle;

  /// No description provided for @doctorCurrentIssueTag.
  ///
  /// In en, this message translates to:
  /// **'Current issue'**
  String get doctorCurrentIssueTag;

  /// No description provided for @doctorNetworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Network unreachable / timeout'**
  String get doctorNetworkTitle;

  /// No description provided for @doctorNetworkFix.
  ///
  /// In en, this message translates to:
  /// **'Verify Tailscale or Wi-Fi is active on both devices, confirm port 22 is listening, and test reachability:'**
  String get doctorNetworkFix;

  /// No description provided for @doctorAuthTitle.
  ///
  /// In en, this message translates to:
  /// **'Authentication or private key rejected'**
  String get doctorAuthTitle;

  /// No description provided for @doctorAuthFix.
  ///
  /// In en, this message translates to:
  /// **'Check username, password, or `~/.ssh/authorized_keys` permissions on the remote host:'**
  String get doctorAuthFix;

  /// No description provided for @doctorFingerprintTitle.
  ///
  /// In en, this message translates to:
  /// **'Host key unverified or mismatch'**
  String get doctorFingerprintTitle;

  /// No description provided for @doctorFingerprintFix.
  ///
  /// In en, this message translates to:
  /// **'Compare the SHA256 fingerprint shown in AgentLink against your computer\'s host key before trusting:'**
  String get doctorFingerprintFix;

  /// No description provided for @doctorDiscoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'SSH connected, but no Agents discovered'**
  String get doctorDiscoveryTitle;

  /// No description provided for @doctorDiscoveryFix.
  ///
  /// In en, this message translates to:
  /// **'Verify at least one supported CLI is installed or add a custom command in Custom Agents:'**
  String get doctorDiscoveryFix;

  /// No description provided for @copyCommandAction.
  ///
  /// In en, this message translates to:
  /// **'Copy command'**
  String get copyCommandAction;

  /// No description provided for @commandCopiedNotice.
  ///
  /// In en, this message translates to:
  /// **'Command copied to clipboard.'**
  String get commandCopiedNotice;

  /// No description provided for @hostNeedHelpAction.
  ///
  /// In en, this message translates to:
  /// **'Setup guide & troubleshooting'**
  String get hostNeedHelpAction;

  /// No description provided for @aboutTermsTitle.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get aboutTermsTitle;

  /// No description provided for @aboutTermsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Usage scope, remote host responsibility & local data ownership'**
  String get aboutTermsSubtitle;

  /// No description provided for @termsCard1Title.
  ///
  /// In en, this message translates to:
  /// **'Direct Private Client'**
  String get termsCard1Title;

  /// No description provided for @termsCard1Body.
  ///
  /// In en, this message translates to:
  /// **'AgentLink is a client-side terminal and AI Agent interface that connects directly to remote computers you explicitly configure. We do not operate cloud relays or host AI models on your behalf.'**
  String get termsCard1Body;

  /// No description provided for @termsCard2Title.
  ///
  /// In en, this message translates to:
  /// **'Authorized Host Access Only'**
  String get termsCard2Title;

  /// No description provided for @termsCard2Body.
  ///
  /// In en, this message translates to:
  /// **'You are responsible for ensuring you have authorization to connect to each configured SSH host and for reviewing commands, file edits, and tool approvals executed by AI Agents on your machines.'**
  String get termsCard2Body;

  /// No description provided for @termsCard3Title.
  ///
  /// In en, this message translates to:
  /// **'Local Data & Backup Ownership'**
  String get termsCard3Title;

  /// No description provided for @termsCard3Body.
  ///
  /// In en, this message translates to:
  /// **'All chat archives, host settings, and encrypted credentials are stored locally on your device. You can export encrypted backups or wipe all local data at any time in Settings → Data & Storage.'**
  String get termsCard3Body;

  /// No description provided for @termsCard4Title.
  ///
  /// In en, this message translates to:
  /// **'Third-Party CLIs & Open Source'**
  String get termsCard4Title;

  /// No description provided for @termsCard4Body.
  ///
  /// In en, this message translates to:
  /// **'Third-party backends (such as Codex, Claude Code, OpenClaw, Hermes, and AGY) and their model providers are governed by their respective terms and licenses.'**
  String get termsCard4Body;

  /// No description provided for @changelogV034.
  ///
  /// In en, this message translates to:
  /// **'Added multi-host management & cross-host conversation routing, automatic exponential-backoff reconnection with cold-start conversation resume, Quick Clone for hosts and Agents, First-Launch Onboarding Wizard, Offline Interactive Demo Mode, Setup Guide & Connection Doctor, and App Store / Google Play compliance hardening.'**
  String get changelogV034;

  /// No description provided for @sidePanelTabOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get sidePanelTabOverview;

  /// No description provided for @sidePanelTabContext.
  ///
  /// In en, this message translates to:
  /// **'Context'**
  String get sidePanelTabContext;

  /// No description provided for @sidePanelTabChanges.
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get sidePanelTabChanges;

  /// No description provided for @sidePanelTabProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get sidePanelTabProgress;

  /// No description provided for @sidePanelTabTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get sidePanelTabTools;

  /// No description provided for @sidePanelRuntimeHeader.
  ///
  /// In en, this message translates to:
  /// **'Runtime & controls'**
  String get sidePanelRuntimeHeader;

  /// No description provided for @sidePanelContextSectionHeader.
  ///
  /// In en, this message translates to:
  /// **'Context footprint'**
  String get sidePanelContextSectionHeader;

  /// No description provided for @sidePanelContextActionsHeader.
  ///
  /// In en, this message translates to:
  /// **'Context actions'**
  String get sidePanelContextActionsHeader;

  /// No description provided for @sidePanelSessionMetadataHeader.
  ///
  /// In en, this message translates to:
  /// **'Session metadata'**
  String get sidePanelSessionMetadataHeader;

  /// No description provided for @sidePanelToolsHeader.
  ///
  /// In en, this message translates to:
  /// **'Workspace & extensions'**
  String get sidePanelToolsHeader;

  /// No description provided for @sidePanelShortcutsHint.
  ///
  /// In en, this message translates to:
  /// **'Customize shortcuts in Settings → Interface'**
  String get sidePanelShortcutsHint;

  /// No description provided for @sidePanelStatusRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get sidePanelStatusRunning;

  /// No description provided for @sidePanelStatusIdle.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get sidePanelStatusIdle;

  /// No description provided for @sidePanelTurnsSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} turns · {status}'**
  String sidePanelTurnsSummary(int count, String status);

  /// No description provided for @sidePanelContextHighWarning.
  ///
  /// In en, this message translates to:
  /// **'Context nearly full — consider compacting'**
  String get sidePanelContextHighWarning;

  /// No description provided for @sidePanelContextEstimateHint.
  ///
  /// In en, this message translates to:
  /// **'Local estimate ~{tokens} tokens (waiting for backend usage)'**
  String sidePanelContextEstimateHint(String tokens);

  /// No description provided for @sidePanelTotalTokensLabel.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get sidePanelTotalTokensLabel;

  /// No description provided for @sidePanelCacheHitLabel.
  ///
  /// In en, this message translates to:
  /// **'Cache hit {percent}%'**
  String sidePanelCacheHitLabel(int percent);

  /// No description provided for @sidePanelMessagesCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get sidePanelMessagesCountLabel;

  /// No description provided for @sidePanelCharactersLabel.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get sidePanelCharactersLabel;

  /// No description provided for @sidePanelEstimatedTokensLabel.
  ///
  /// In en, this message translates to:
  /// **'Est. tokens'**
  String get sidePanelEstimatedTokensLabel;

  /// No description provided for @sidePanelAttachmentsLabel.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get sidePanelAttachmentsLabel;

  /// No description provided for @sidePanelEnvKeysLabel.
  ///
  /// In en, this message translates to:
  /// **'Env vars'**
  String get sidePanelEnvKeysLabel;

  /// No description provided for @sidePanelSessionIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Session ID'**
  String get sidePanelSessionIdLabel;

  /// No description provided for @sidePanelCommandLabel.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get sidePanelCommandLabel;

  /// No description provided for @sidePanelCopiedValue.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get sidePanelCopiedValue;

  /// No description provided for @sidePanelViewAllAction.
  ///
  /// In en, this message translates to:
  /// **'View all ({count})'**
  String sidePanelViewAllAction(int count);

  /// No description provided for @sidePanelQueuedTurnsHeader.
  ///
  /// In en, this message translates to:
  /// **'Queued follow-ups ({count})'**
  String sidePanelQueuedTurnsHeader(int count);

  /// No description provided for @sidePanelPendingApprovalBanner.
  ///
  /// In en, this message translates to:
  /// **'Waiting for permission approval'**
  String get sidePanelPendingApprovalBanner;

  /// No description provided for @sidePanelPendingPlanBanner.
  ///
  /// In en, this message translates to:
  /// **'Plan awaiting review'**
  String get sidePanelPendingPlanBanner;

  /// No description provided for @sidePanelNoChangesYet.
  ///
  /// In en, this message translates to:
  /// **'No file changes recorded in this conversation yet.'**
  String get sidePanelNoChangesYet;

  /// No description provided for @sidePanelNoProgressYet.
  ///
  /// In en, this message translates to:
  /// **'No task checklist or queued follow-ups yet.'**
  String get sidePanelNoProgressYet;

  /// No description provided for @sidePanelCompactUnavailableHint.
  ///
  /// In en, this message translates to:
  /// **'Connect and finish the current turn to compact context.'**
  String get sidePanelCompactUnavailableHint;

  /// No description provided for @sidePanelNoConversationHint.
  ///
  /// In en, this message translates to:
  /// **'Start or select a conversation to inspect its live context, tokens, and files.'**
  String get sidePanelNoConversationHint;

  /// No description provided for @sidePanelModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Mode'**
  String get sidePanelModeLabel;

  /// No description provided for @sidePanelPermissionLabel.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get sidePanelPermissionLabel;

  /// No description provided for @persistentAuto.
  ///
  /// In en, this message translates to:
  /// **'Use a running Codex service automatically'**
  String get persistentAuto;

  /// No description provided for @foregroundSessionWarning.
  ///
  /// In en, this message translates to:
  /// **'Foreground session. Leaving the app may interrupt this task.'**
  String get foregroundSessionWarning;

  /// No description provided for @persistentSessionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep working on the host'**
  String get persistentSessionsTitle;

  /// No description provided for @persistentSessionsHint.
  ///
  /// In en, this message translates to:
  /// **'Codex only. Requires a running native app-server daemon on the host. Disconnecting leaves tasks running. Use a separate CODEX_HOME for each account; CLI overrides are not supported.'**
  String get persistentSessionsHint;

  /// No description provided for @persistentDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected. Remote work may continue. Reconnect to check before sending again.'**
  String get persistentDisconnected;

  /// No description provided for @persistentRunningHint.
  ///
  /// In en, this message translates to:
  /// **'Work runs on the host. Closing this app does not stop it.'**
  String get persistentRunningHint;

  /// No description provided for @persistentPrepare.
  ///
  /// In en, this message translates to:
  /// **'Start the existing host service'**
  String get persistentPrepare;

  /// No description provided for @persistentPrepared.
  ///
  /// In en, this message translates to:
  /// **'Host service started. Save settings, then connect.'**
  String get persistentPrepared;

  /// No description provided for @persistentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Host service unavailable. Prepare a compatible Codex daemon in the host terminal; no automatic install or upgrade was performed.'**
  String get persistentUnavailable;

  /// No description provided for @persistentConfigError.
  ///
  /// In en, this message translates to:
  /// **'Persistent mode requires a dedicated CODEX_HOME and no other CLI or environment overrides.'**
  String get persistentConfigError;

  /// No description provided for @persistentScopeError.
  ///
  /// In en, this message translates to:
  /// **'This conversation belongs to a different runtime configuration. Restore its original account configuration to reconnect.'**
  String get persistentScopeError;

  /// No description provided for @persistentUnknownSubmission.
  ///
  /// In en, this message translates to:
  /// **'A message has unconfirmed delivery. Inspect the recovered history before sending it again.'**
  String get persistentUnknownSubmission;

  /// No description provided for @previewWebFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this page.'**
  String get previewWebFailed;

  /// No description provided for @previewUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This reference cannot be opened here.'**
  String get previewUnavailable;

  /// No description provided for @previewUnknownHost.
  ///
  /// In en, this message translates to:
  /// **'Unknown host'**
  String get previewUnknownHost;

  /// No description provided for @previewHostWebUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This address belongs to {host}. It requires a host preview.'**
  String previewHostWebUnavailable(String host);

  /// No description provided for @previewFileOpen.
  ///
  /// In en, this message translates to:
  /// **'Open file'**
  String get previewFileOpen;

  /// No description provided for @previewFileViewerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No viewer could open this file. You can share it with another app.'**
  String get previewFileViewerUnavailable;

  /// No description provided for @previewOutsideWorkspace.
  ///
  /// In en, this message translates to:
  /// **'The file is outside the authorized workspace.'**
  String get previewOutsideWorkspace;

  /// No description provided for @previewMissing.
  ///
  /// In en, this message translates to:
  /// **'The file no longer exists at this path.'**
  String get previewMissing;

  /// No description provided for @previewDenied.
  ///
  /// In en, this message translates to:
  /// **'This file cannot be read with the current permission.'**
  String get previewDenied;

  /// No description provided for @previewUnsupported.
  ///
  /// In en, this message translates to:
  /// **'The file type or remote reader is unavailable.'**
  String get previewUnsupported;

  /// No description provided for @previewTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The file exceeds the preview size limit.'**
  String get previewTooLarge;

  /// No description provided for @previewSourceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The original host or workspace is unavailable. Reconnect to that host and retry.'**
  String get previewSourceUnavailable;

  /// No description provided for @previewOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get previewOpenFolder;

  /// No description provided for @previewLineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Line {line} is outside the displayed text.'**
  String previewLineUnavailable(int line);

  /// No description provided for @dismissKeyboardOnSend.
  ///
  /// In en, this message translates to:
  /// **'Dismiss keyboard after sending'**
  String get dismissKeyboardOnSend;

  /// No description provided for @quotaDashboardTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent quota & usage'**
  String get quotaDashboardTitle;

  /// No description provided for @quotaLocalUsage.
  ///
  /// In en, this message translates to:
  /// **'Usage recorded in this app'**
  String get quotaLocalUsage;

  /// No description provided for @quotaRefreshAll.
  ///
  /// In en, this message translates to:
  /// **'Refresh all Codex quotas'**
  String get quotaRefreshAll;

  /// No description provided for @quotaSwitchAgent.
  ///
  /// In en, this message translates to:
  /// **'Switch to this Agent'**
  String get quotaSwitchAgent;

  /// No description provided for @quotaRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh quota'**
  String get quotaRefreshFailed;

  /// No description provided for @quotaNoSnapshot.
  ///
  /// In en, this message translates to:
  /// **'No reported quota'**
  String get quotaNoSnapshot;

  /// No description provided for @quotaNoAgents.
  ///
  /// In en, this message translates to:
  /// **'No Agent profiles available'**
  String get quotaNoAgents;

  /// No description provided for @quotaSevenDays.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get quotaSevenDays;

  /// No description provided for @quotaThirtyDays.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get quotaThirtyDays;

  /// No description provided for @quotaAllTime.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get quotaAllTime;

  /// No description provided for @quotaLimitReached.
  ///
  /// In en, this message translates to:
  /// **'Limit reached'**
  String get quotaLimitReached;

  /// No description provided for @quotaLow.
  ///
  /// In en, this message translates to:
  /// **'Quota running low'**
  String get quotaLow;

  /// No description provided for @quotaRefreshNeeded.
  ///
  /// In en, this message translates to:
  /// **'Reset time passed · refresh for current quota'**
  String get quotaRefreshNeeded;

  /// No description provided for @quotaWindowMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String quotaWindowMinutes(int minutes);

  /// No description provided for @quotaTokenTotal.
  ///
  /// In en, this message translates to:
  /// **'{count} tokens'**
  String quotaTokenTotal(String count);

  /// No description provided for @quotaResetsAt.
  ///
  /// In en, this message translates to:
  /// **'Resets {time}'**
  String quotaResetsAt(String time);

  /// No description provided for @previewHostWebOpen.
  ///
  /// In en, this message translates to:
  /// **'Preview on original host'**
  String get previewHostWebOpen;

  /// No description provided for @previewHostWebReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Reads page text from this host and port. Links, scripts and forms are disabled.'**
  String get previewHostWebReadOnly;

  /// No description provided for @previewHostWebEmpty.
  ///
  /// In en, this message translates to:
  /// **'No visible page text'**
  String get previewHostWebEmpty;

  /// No description provided for @persistentStateUnknown.
  ///
  /// In en, this message translates to:
  /// **'Remote state unknown'**
  String get persistentStateUnknown;

  /// No description provided for @persistentStateIdle.
  ///
  /// In en, this message translates to:
  /// **'Host ready'**
  String get persistentStateIdle;

  /// No description provided for @persistentStateApproval.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your approval'**
  String get persistentStateApproval;

  /// No description provided for @persistentStateInput.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your answer'**
  String get persistentStateInput;

  /// No description provided for @persistentLastChecked.
  ///
  /// In en, this message translates to:
  /// **'Checked {time}'**
  String persistentLastChecked(String time);

  /// No description provided for @privacyContactTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy requests and support'**
  String get privacyContactTitle;

  /// No description provided for @chatNewContent.
  ///
  /// In en, this message translates to:
  /// **'New messages · jump to latest'**
  String get chatNewContent;

  /// No description provided for @settingsEntryGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsEntryGeneral;

  /// No description provided for @settingsGeneralSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance, language, input, alerts & reset'**
  String get settingsGeneralSubtitle;

  /// No description provided for @generalPageTitle.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get generalPageTitle;

  /// No description provided for @generalSectionDisplay.
  ///
  /// In en, this message translates to:
  /// **'Display & Interaction'**
  String get generalSectionDisplay;

  /// No description provided for @generalSectionInput.
  ///
  /// In en, this message translates to:
  /// **'Input & Sending'**
  String get generalSectionInput;

  /// No description provided for @generalSectionAlerts.
  ///
  /// In en, this message translates to:
  /// **'Task Alerts & Dynamic Island'**
  String get generalSectionAlerts;

  /// No description provided for @generalSectionSystem.
  ///
  /// In en, this message translates to:
  /// **'Permissions & Storage'**
  String get generalSectionSystem;

  /// No description provided for @generalResetDefaultsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset general preferences'**
  String get generalResetDefaultsTitle;

  /// No description provided for @generalResetDefaultsDesc.
  ///
  /// In en, this message translates to:
  /// **'Resets theme, language, interface, keyboard, notification and Live Activity preferences while keeping hosts, credentials and chats'**
  String get generalResetDefaultsDesc;

  /// No description provided for @generalResetDefaultsConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset general preferences?'**
  String get generalResetDefaultsConfirmTitle;

  /// No description provided for @generalResetDefaultsConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Theme, language, interface, keyboard, notification and Live Activity settings will return to defaults. Saved hosts, SSH credentials, chat history and command rules will be preserved.'**
  String get generalResetDefaultsConfirmBody;

  /// No description provided for @generalResetDefaultsAction.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get generalResetDefaultsAction;

  /// No description provided for @generalResetDefaultsDone.
  ///
  /// In en, this message translates to:
  /// **'General preferences reset to defaults'**
  String get generalResetDefaultsDone;

  /// No description provided for @settingsEntryNotificationsLiveActivity.
  ///
  /// In en, this message translates to:
  /// **'Notifications & Live Activity'**
  String get settingsEntryNotificationsLiveActivity;

  /// No description provided for @settingsNotificationsLiveActivitySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Task alerts, approvals & Dynamic Island'**
  String get settingsNotificationsLiveActivitySubtitle;

  /// No description provided for @notificationsLiveActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications & Live Activity'**
  String get notificationsLiveActivityTitle;

  /// No description provided for @notifSummaryEnabled.
  ///
  /// In en, this message translates to:
  /// **'Alerts on'**
  String get notifSummaryEnabled;

  /// No description provided for @notifSummaryDisabled.
  ///
  /// In en, this message translates to:
  /// **'Alerts off'**
  String get notifSummaryDisabled;

  /// No description provided for @liveActivitySummaryOn.
  ///
  /// In en, this message translates to:
  /// **'Island on'**
  String get liveActivitySummaryOn;

  /// No description provided for @liveActivitySummaryOff.
  ///
  /// In en, this message translates to:
  /// **'Island off'**
  String get liveActivitySummaryOff;

  /// No description provided for @notifPermSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'System permissions'**
  String get notifPermSectionTitle;

  /// No description provided for @permAllowLiveActivities.
  ///
  /// In en, this message translates to:
  /// **'Live Activities & Dynamic Island'**
  String get permAllowLiveActivities;

  /// No description provided for @permStatusUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Unsupported'**
  String get permStatusUnsupported;

  /// No description provided for @permActionEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get permActionEnable;

  /// No description provided for @notifTasksSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Task notifications'**
  String get notifTasksSectionTitle;

  /// No description provided for @notifMasterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable task notifications'**
  String get notifMasterTitle;

  /// No description provided for @notifMasterDesc.
  ///
  /// In en, this message translates to:
  /// **'Receive alerts for Agent progress while backgrounded or viewing another chat'**
  String get notifMasterDesc;

  /// No description provided for @notifEventCompletedTitle.
  ///
  /// In en, this message translates to:
  /// **'Task completed'**
  String get notifEventCompletedTitle;

  /// No description provided for @notifEventCompletedDesc.
  ///
  /// In en, this message translates to:
  /// **'Notify when an Agent turn finishes'**
  String get notifEventCompletedDesc;

  /// No description provided for @notifEventApprovalTitle.
  ///
  /// In en, this message translates to:
  /// **'Approval requests (Time-Sensitive)'**
  String get notifEventApprovalTitle;

  /// No description provided for @notifEventApprovalDesc.
  ///
  /// In en, this message translates to:
  /// **'High-priority alert when local or remote tools need approval'**
  String get notifEventApprovalDesc;

  /// No description provided for @notifEventQuestionPlanTitle.
  ///
  /// In en, this message translates to:
  /// **'Questions & plan reviews'**
  String get notifEventQuestionPlanTitle;

  /// No description provided for @notifEventQuestionPlanDesc.
  ///
  /// In en, this message translates to:
  /// **'Notify when an Agent asks a question or awaits plan review'**
  String get notifEventQuestionPlanDesc;

  /// No description provided for @notifEventFailureTitle.
  ///
  /// In en, this message translates to:
  /// **'Failures & disconnects'**
  String get notifEventFailureTitle;

  /// No description provided for @notifEventFailureDesc.
  ///
  /// In en, this message translates to:
  /// **'Notify if a running task fails or loses connection'**
  String get notifEventFailureDesc;

  /// No description provided for @notifOtherChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Notify for other chats in foreground'**
  String get notifOtherChatTitle;

  /// No description provided for @notifOtherChatDesc.
  ///
  /// In en, this message translates to:
  /// **'Show banner when a background chat needs attention while you are in another chat'**
  String get notifOtherChatDesc;

  /// No description provided for @notifMinDurationTitle.
  ///
  /// In en, this message translates to:
  /// **'Minimum duration for completion alert'**
  String get notifMinDurationTitle;

  /// No description provided for @notifMinDurationDesc.
  ///
  /// In en, this message translates to:
  /// **'Skip completion alerts for quick replies shorter than this threshold'**
  String get notifMinDurationDesc;

  /// No description provided for @notifMinDurationImmediate.
  ///
  /// In en, this message translates to:
  /// **'Always'**
  String get notifMinDurationImmediate;

  /// No description provided for @notifMinDurationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String notifMinDurationSeconds(int seconds);

  /// No description provided for @notifSoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Notification sound'**
  String get notifSoundTitle;

  /// No description provided for @notifSoundDesc.
  ///
  /// In en, this message translates to:
  /// **'Play the default alert sound when delivering notifications'**
  String get notifSoundDesc;

  /// No description provided for @notifPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock screen & banner privacy'**
  String get notifPrivacyTitle;

  /// No description provided for @notifPrivacySummary.
  ///
  /// In en, this message translates to:
  /// **'Redacted summary'**
  String get notifPrivacySummary;

  /// No description provided for @notifPrivacyStatusOnly.
  ///
  /// In en, this message translates to:
  /// **'Status only'**
  String get notifPrivacyStatusOnly;

  /// No description provided for @notifTestButtonTitle.
  ///
  /// In en, this message translates to:
  /// **'Send test notification'**
  String get notifTestButtonTitle;

  /// No description provided for @notifTestSentFeedback.
  ///
  /// In en, this message translates to:
  /// **'Test notification sent'**
  String get notifTestSentFeedback;

  /// No description provided for @liveActivitySectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Dynamic Island & Live Activities'**
  String get liveActivitySectionTitle;

  /// No description provided for @liveActivityMasterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable Live Activity progress'**
  String get liveActivityMasterTitle;

  /// No description provided for @liveActivityMasterDesc.
  ///
  /// In en, this message translates to:
  /// **'Show running phase, active tool and live timer in Dynamic Island and Lock Screen'**
  String get liveActivityMasterDesc;

  /// No description provided for @liveActivityUnsupportedHint.
  ///
  /// In en, this message translates to:
  /// **'Requires iOS 16.1 or newer for Live Activities and Dynamic Island'**
  String get liveActivityUnsupportedHint;

  /// No description provided for @liveActivityDisabledInOsHint.
  ///
  /// In en, this message translates to:
  /// **'Live Activities are disabled in iOS Settings. Tap the permission row above to enable.'**
  String get liveActivityDisabledInOsHint;

  /// No description provided for @liveActivityDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Display detail'**
  String get liveActivityDetailTitle;

  /// No description provided for @liveActivityDetailSteps.
  ///
  /// In en, this message translates to:
  /// **'Current step'**
  String get liveActivityDetailSteps;

  /// No description provided for @liveActivityDetailStatusOnly.
  ///
  /// In en, this message translates to:
  /// **'Status & timer only'**
  String get liveActivityDetailStatusOnly;

  /// No description provided for @liveActivityDismissalTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep after completion'**
  String get liveActivityDismissalTitle;

  /// No description provided for @liveActivityDismissImmediate.
  ///
  /// In en, this message translates to:
  /// **'Immediate'**
  String get liveActivityDismissImmediate;

  /// No description provided for @liveActivityDismissAfterSec.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String liveActivityDismissAfterSec(int seconds);

  /// No description provided for @liveActivityDismissManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get liveActivityDismissManual;

  /// No description provided for @liveActivityPreviewButtonTitle.
  ///
  /// In en, this message translates to:
  /// **'Preview Dynamic Island (10s)'**
  String get liveActivityPreviewButtonTitle;

  /// No description provided for @liveActivityPreviewStartedFeedback.
  ///
  /// In en, this message translates to:
  /// **'Live Activity preview started. Switch to Home or Lock Screen to view (auto-ends in 10s).'**
  String get liveActivityPreviewStartedFeedback;

  /// No description provided for @liveActivityPreviewUnavailableFeedback.
  ///
  /// In en, this message translates to:
  /// **'Unable to start Live Activity preview. Requires iOS 16.1+ with Live Activities enabled.'**
  String get liveActivityPreviewUnavailableFeedback;

  /// No description provided for @liveActivityBackgroundNote.
  ///
  /// In en, this message translates to:
  /// **'Live step updates run while connected; while suspended in the background, iOS keeps the native timer running and syncs the latest status on resume.'**
  String get liveActivityBackgroundNote;

  /// No description provided for @settingsGroupAgentHosts.
  ///
  /// In en, this message translates to:
  /// **'Agents & Hosts'**
  String get settingsGroupAgentHosts;

  /// No description provided for @settingsGroupSafetyAlerts.
  ///
  /// In en, this message translates to:
  /// **'Security & Alerts'**
  String get settingsGroupSafetyAlerts;

  /// No description provided for @settingsGroupAppAndData.
  ///
  /// In en, this message translates to:
  /// **'App & Data'**
  String get settingsGroupAppAndData;

  /// No description provided for @settingsEntryAgentHub.
  ///
  /// In en, this message translates to:
  /// **'Agent Hub'**
  String get settingsEntryAgentHub;

  /// No description provided for @settingsAgentHubSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Local & remote agents, channels, tools and usage'**
  String get settingsAgentHubSubtitle;

  /// No description provided for @settingsEntrySecurityPermissions.
  ///
  /// In en, this message translates to:
  /// **'Security & Permissions'**
  String get settingsEntrySecurityPermissions;

  /// No description provided for @settingsEntryDataBackup.
  ///
  /// In en, this message translates to:
  /// **'Data & Backup'**
  String get settingsEntryDataBackup;

  /// No description provided for @settingsEntryHelpAbout.
  ///
  /// In en, this message translates to:
  /// **'Help & About'**
  String get settingsEntryHelpAbout;

  /// No description provided for @generalSectionReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get generalSectionReset;

  /// No description provided for @agentHubLocalTarget.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get agentHubLocalTarget;

  /// No description provided for @agentHubLocalSection.
  ///
  /// In en, this message translates to:
  /// **'Local AI & Tools'**
  String get agentHubLocalSection;

  /// No description provided for @agentHubManageLocalAgents.
  ///
  /// In en, this message translates to:
  /// **'Manage Local Agents'**
  String get agentHubManageLocalAgents;

  /// No description provided for @agentHubManageLocalAgentsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Configure local assistants, prompts and default models'**
  String get agentHubManageLocalAgentsSubtitle;

  /// No description provided for @agentHubModelChannelsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage direct model providers, keys and model lists'**
  String get agentHubModelChannelsSubtitle;

  /// No description provided for @agentHubToolsTasksTitle.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get agentHubToolsTasksTitle;

  /// No description provided for @agentHubToolsTasksSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage local tool extensions and task workflows'**
  String get agentHubToolsTasksSubtitle;

  /// No description provided for @agentHubUsageAndEnvSection.
  ///
  /// In en, this message translates to:
  /// **'Usage & Environment'**
  String get agentHubUsageAndEnvSection;

  /// No description provided for @agentHubQuotaAllHostsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Inspect Agent quotas and usage across hosts'**
  String get agentHubQuotaAllHostsSubtitle;

  /// No description provided for @agentHubRemoteEnvTitle.
  ///
  /// In en, this message translates to:
  /// **'Remote Agent Environment'**
  String get agentHubRemoteEnvTitle;

  /// No description provided for @agentHubRemoteEnvSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Install, configure or upgrade Agent runtimes on remote hosts'**
  String get agentHubRemoteEnvSubtitle;

  /// No description provided for @agentHubConnectToInspectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect to inspect this host\'s Agents'**
  String get agentHubConnectToInspectTitle;

  /// No description provided for @agentHubMoreBackendsTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom & Manual Backends'**
  String get agentHubMoreBackendsTitle;

  /// No description provided for @agentHubMoreBackendsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Specify executable paths, directories or custom wrappers'**
  String get agentHubMoreBackendsSubtitle;

  /// No description provided for @agentHubMoreBackendsAction.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get agentHubMoreBackendsAction;

  /// No description provided for @securitySectionAgentExecution.
  ///
  /// In en, this message translates to:
  /// **'Agent Execution Policy'**
  String get securitySectionAgentExecution;

  /// No description provided for @securitySectionDevicePermissions.
  ///
  /// In en, this message translates to:
  /// **'Device System Permissions'**
  String get securitySectionDevicePermissions;

  /// No description provided for @securityCommandRulesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} protection rules & audit log'**
  String securityCommandRulesCount(int count);

  /// No description provided for @dataBackupEncryptedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Export or import end-to-end encrypted backup'**
  String get dataBackupEncryptedSubtitle;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
