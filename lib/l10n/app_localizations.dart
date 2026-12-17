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
  /// **'Agent Chat'**
  String get appTitle;

  /// No description provided for @chatsTab.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chatsTab;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Connections & Settings'**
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
  /// **'Connection incomplete. Check Connections & Settings.'**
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
