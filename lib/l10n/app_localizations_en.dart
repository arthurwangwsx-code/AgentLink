// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'AgentLink';

  @override
  String get chatsTab => 'Chats';

  @override
  String get settingsTitle => 'Settings';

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
  String get stageDefault => 'Connection incomplete. Check Settings.';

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

  @override
  String get settingsGroupConnections => 'Connections & Agents';

  @override
  String get settingsGroupPreferences => 'Preferences';

  @override
  String get settingsGroupAbout => 'About & Legal';

  @override
  String get settingsEntryHostConnection => 'SSH Hosts & Connection';

  @override
  String get settingsEntryAgentsBackends => 'Agents & Backends';

  @override
  String get settingsEntryDiagnostics => 'Network & Diagnostics';

  @override
  String get settingsEntryAppearance => 'Appearance';

  @override
  String get settingsEntryLanguage => 'Language';

  @override
  String get settingsEntryDataStorage => 'Data & Storage';

  @override
  String get settingsEntryAbout => 'About AgentLink';

  @override
  String get settingsHostSummaryNone => 'Not configured';

  @override
  String settingsAgentsSummaryCount(int count) {
    return '$count discovered';
  }

  @override
  String get settingsAgentsSummaryUnverified => 'Verify SSH host first';

  @override
  String settingsStorageSummary(int chats, int hosts) {
    return '$chats chats · $hosts hosts';
  }

  @override
  String get settingsManageAllBackends => 'Manage all backends & manual setup';

  @override
  String get settingsAgentsNeedHostHint =>
      'Verify an SSH host first to automatically discover installed agents or configure one manually.';

  @override
  String get settingsGoToHostSetup => 'Open SSH host setup';

  @override
  String get settingsProtocolGuideTitle => 'Supported protocols';

  @override
  String get settingsProtocolAcpDesc =>
      'ACP v1 JSON-RPC over stdio (Antigravity, Hermes, OpenClaw, and ACP wrappers).';

  @override
  String get settingsProtocolCodexDesc =>
      'Codex CLI JSONL streaming with automatic thread resume.';

  @override
  String get settingsProtocolClaudeDesc =>
      'Claude Code stream-json NDJSON streaming with session resume.';

  @override
  String get themeSystem => 'Follow system';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get appearanceDescription =>
      'Choose how AgentLink looks on this device. System mode adapts automatically.';

  @override
  String get languageDescription =>
      'Choose the interface language. Changes apply immediately.';

  @override
  String get diagnosticsOverviewSection => 'Connection status';

  @override
  String get diagnosticsTransportLabel => 'Transport protocol';

  @override
  String get diagnosticsPhaseLabel => 'Current phase';

  @override
  String get diagnosticsPoolingLabel => 'Connection reuse';

  @override
  String get diagnosticsPoolingReused => 'Active pooled SSH channel';

  @override
  String get diagnosticsPoolingFresh => 'Direct / idle';

  @override
  String get diagnosticsLatencyLabel => 'Latest RTT';

  @override
  String get diagnosticsLatencyUnknown => 'Not measured';

  @override
  String get diagnosticsPingAction => 'Measure RTT (Ping)';

  @override
  String get diagnosticsCopyAction => 'Copy sanitized diagnostics';

  @override
  String get diagnosticsCopiedSnack => 'Sanitized diagnostics copied';

  @override
  String get diagnosticsSanitizedNote =>
      'Copied diagnostics exclude passwords, fingerprints, hostnames, and chat messages.';

  @override
  String get diagnosticsTailscaleTipsTitle => 'Private network tips';

  @override
  String get diagnosticsTailscaleTip1 =>
      'Ensure Tailscale is active on both this phone and the target computer.';

  @override
  String get diagnosticsTailscaleTip2 =>
      'If RTT exceeds 250 ms, check whether Tailscale is routing via a DERP relay instead of direct P2P.';

  @override
  String get diagnosticsTailscaleTip3 =>
      'Switching Wi-Fi/cellular closes idle SSH links safely; tap Reconnect to resume.';

  @override
  String get storageSummaryTitle => 'Local archive';

  @override
  String get storageConversationsLabel => 'Local conversations';

  @override
  String get storageMessagesLabel => 'Stored messages';

  @override
  String get storageSizeLabel => 'Archive size';

  @override
  String get storageSavedHostsLabel => 'Saved SSH hosts';

  @override
  String get storageStatusLabel => 'Archive integrity';

  @override
  String get storageStatusHealthy => 'Healthy (atomic v2)';

  @override
  String get storageStatusReadOnly => 'Read-only protection active';

  @override
  String get storageReadOnlyHint =>
      'Existing archive could not be parsed or is from a newer version. Clearing is disabled to avoid overwriting your original data.';

  @override
  String get storageActionsSection => 'Management';

  @override
  String get storageClearChatsAction => 'Clear local chat history';

  @override
  String get storageClearChatsSubtitle =>
      'Removes conversations on this device only. Saved hosts remain.';

  @override
  String get storageClearChatsConfirmTitle => 'Clear all local conversations?';

  @override
  String get storageClearChatsConfirmBody =>
      'All local chat history on this device will be permanently removed. Your saved SSH hosts and remote computers are unaffected.';

  @override
  String get storageClearChatsDone => 'Local chat history cleared';

  @override
  String get storageResetPrefsAction => 'Reset theme & language';

  @override
  String get storageResetPrefsSubtitle =>
      'Restore appearance and language to follow system.';

  @override
  String get storageResetPrefsConfirmTitle => 'Reset preferences?';

  @override
  String get storageResetPrefsConfirmBody =>
      'Appearance and language will return to system defaults.';

  @override
  String get storageResetPrefsDone => 'Preferences reset to system defaults';

  @override
  String get confirmAction => 'Confirm';

  @override
  String get aboutVersionLabel => 'Version';

  @override
  String get aboutTagline =>
      'Universal cross-platform frontend for private SSH and multi-protocol AI agents.';

  @override
  String get aboutSupportedStack =>
      'Transports: SSH (extensible) · Backends: ACP, Codex, Claude Code';

  @override
  String get aboutLinksSection => 'Documentation & legal';

  @override
  String get aboutChangelogTitle => 'Release notes';

  @override
  String get aboutChangelogSubtitle => 'Version history and recent highlights';

  @override
  String get aboutPrivacyTitle => 'Privacy & security';

  @override
  String get aboutPrivacySubtitle =>
      'Credentials, host verification, and local-only storage';

  @override
  String get aboutLicensesTitle => 'Open-source licenses';

  @override
  String get aboutLicensesSubtitle => 'Third-party libraries and attributions';

  @override
  String get aboutReleaseInfoSection => 'Support & compliance';

  @override
  String get aboutHomepageLabel => 'Homepage';

  @override
  String get aboutSupportLabel => 'Support';

  @override
  String get aboutLegalLabel => 'Compliance notice';

  @override
  String get changelogV030 =>
      'Modular universal architecture with SSH connection pooling, Codex/Claude Code/ACP adapters, Codex-aligned swipe drawer, full i18n, and extensible Settings Hub.';

  @override
  String get changelogV020 =>
      'Added persistent atomic local archive, multi-conversation search/management, safe Markdown preview, and automated QA gates.';

  @override
  String get changelogV010 =>
      'Initial private Tailscale SSH + ACP v1 streaming chat MVP for Android and iOS.';

  @override
  String get privacyCardCredTitle => 'Memory-only credentials';

  @override
  String get privacyCardCredBody =>
      'SSH passwords live only in active memory for the current run. They are never written to disk, logs, diagnostics, or sent to any AI model.';

  @override
  String get privacyCardTrustTitle => 'Mandatory SHA256 host pinning';

  @override
  String get privacyCardTrustBody =>
      'Host keys are checked before authentication. Missing or mismatched fingerprints immediately abort connection without transmitting credentials.';

  @override
  String get privacyCardLocalTitle => 'Local-only chat history';

  @override
  String get privacyCardLocalBody =>
      'Conversations and drafts stay in your device\'s private application support storage with atomic writes and no background cloud sync.';

  @override
  String get privacyCardRenderTitle => 'Safe reply rendering';

  @override
  String get privacyCardRenderBody =>
      'Markdown replies block remote image fetching to prevent tracking and do not auto-open external links. Remote agent permission requests default to cancelled.';

  @override
  String get modelSheetTitle => 'Model & reasoning';

  @override
  String get modelSectionTitle => 'Model';

  @override
  String get reasoningEffortSectionTitle => 'Reasoning effort';

  @override
  String get permissionModeSectionTitle => 'Permission mode';

  @override
  String get saveAsBackendDefault => 'Save as default for this backend';

  @override
  String get noDynamicModelsHint =>
      'Connect to inspect models advertised by this backend, or use its default model.';

  @override
  String get effortNotSupportedHint =>
      'This backend or model does not expose adjustable reasoning effort.';

  @override
  String get modelChipDefault => 'Model';

  @override
  String get plusPanelTitle => 'Add to message';

  @override
  String get attachPhotos => 'Photos';

  @override
  String get attachCamera => 'Camera';

  @override
  String get attachFile => 'Files';

  @override
  String get fullscreenDraftTitle => 'Compose message';

  @override
  String get doneAction => 'Done';

  @override
  String get attachmentLimitReached => 'Up to 9 attachments per message.';

  @override
  String get uploadingAttachments => 'Preparing & uploading attachments…';

  @override
  String get sendModeTitle => 'While agent is running';

  @override
  String get sendModeQueue => 'Queue after current turn';

  @override
  String get sendModeInterrupt => 'Stop & send now';

  @override
  String queuedCountLabel(int count) {
    return '$count queued';
  }

  @override
  String get quoteAction => 'Quote';

  @override
  String get regenerateAction => 'Regenerate';

  @override
  String get thinkingLabel => 'Thinking';

  @override
  String turnProcessSummary(int steps) {
    return '$steps steps';
  }

  @override
  String toolGroupSummary(int count) {
    return '$count tool calls';
  }

  @override
  String get permissionCardTitle => 'Permission required';

  @override
  String get permissionDeny => 'Decline';

  @override
  String get permissionAllowOnce => 'Allow once';

  @override
  String get permissionAllowForChat => 'Allow for chat';

  @override
  String get permissionAllowForChatConfirmTitle =>
      'Auto-approve tool requests in this chat?';

  @override
  String get permissionAllowForChatConfirmBody =>
      'Subsequent permission requests in this conversation will be approved automatically until you turn it off.';

  @override
  String get permissionAutoBanner =>
      'Auto-approving tool permissions in this chat';

  @override
  String get permissionAutoDisable => 'Turn off';

  @override
  String get planReviewTitle => 'Plan ready for review';

  @override
  String get planApproveAction => 'Approve plan';

  @override
  String get planDismissAction => 'Dismiss';

  @override
  String changesSummaryTitle(int count) {
    return 'Changed files ($count)';
  }

  @override
  String get viewDiffAction => 'View diff';

  @override
  String get diffViewerTitle => 'Changes';

  @override
  String get copyPatchAction => 'Copy patch';

  @override
  String get settingsEntryPermissionPolicy => 'Tool permissions';

  @override
  String get permissionPolicyAuto => 'Auto-approve by default';

  @override
  String get permissionPolicyAutoDesc =>
      'Allow routine tool requests in all chats, including edits and commands. Read-only restrictions, custom rules, destructive safeguards and mandatory human confirmations still apply.';

  @override
  String get permissionPolicyAsk => 'Ask every time';

  @override
  String get permissionPolicyAskDesc =>
      'Show an approval card in chat before a remote agent runs privileged actions (recommended).';

  @override
  String get permissionPolicyStrictDeny => 'Strict read-only';

  @override
  String get permissionPolicyStrictDenyDesc =>
      'Automatically decline all remote agent permission requests without prompting.';

  @override
  String get permissionPolicyPageHint =>
      'Sets the default permission policy for new sessions. You can still allow or decline individual requests inside a chat.';

  @override
  String get tofuConnectAction => 'Connect (verify on first use)';

  @override
  String get tofuDialogTitle => 'Trust this SSH host?';

  @override
  String get tofuDialogBody =>
      'First time connecting to this host. Verify the SHA256 fingerprint below matches your computer before trusting:';

  @override
  String get tofuTrustAndContinue => 'Trust & connect';

  @override
  String get stageFileUpload => 'Attachment upload or image processing failed.';

  @override
  String get slashCommandsHeader => 'Commands';

  @override
  String get workspaceFilesHeader => 'Workspace files';

  @override
  String get slashNewDesc => 'Start a fresh conversation';

  @override
  String get slashModelDesc => 'Switch model and reasoning effort';

  @override
  String get slashModeDesc => 'Switch permission or plan mode';

  @override
  String get slashClearDesc => 'Clear current composer draft';

  @override
  String get selectRemoteDirectory => 'Select remote directory';

  @override
  String get toggleHiddenFiles => 'Toggle hidden files';

  @override
  String get parentDirectory => 'Parent directory';

  @override
  String get emptySubdirectories => 'No subdirectories';

  @override
  String get useThisDirectory => 'Use this directory';

  @override
  String get workspacesTitle => 'Workspaces';

  @override
  String get addWorkspaceAction => 'Add workspace';

  @override
  String get connectHostFirstForWorkspaces =>
      'Connect to an SSH host first to browse and manage workspaces.';

  @override
  String get searchWorkspacesHint => 'Search workspaces…';

  @override
  String get noWorkspacesYet => 'No workspaces added yet';

  @override
  String get renameWorkspaceAction => 'Rename workspace';

  @override
  String get browseFilesAction => 'Browse files';

  @override
  String get pinAction => 'Pin';

  @override
  String get unpinAction => 'Unpin';

  @override
  String get removeAction => 'Remove';

  @override
  String get workspaceFilesTitle => 'Workspace files';

  @override
  String get workspaceFilesShort => 'Files';

  @override
  String get searchWorkspaceFilesHint => 'Search files by name…';

  @override
  String get searchResultsLabel => 'Results';

  @override
  String get emptyDirectory => 'Empty directory';

  @override
  String get mentionInChatAction => 'Mention in chat';

  @override
  String get shareAction => 'Share';

  @override
  String get filePreviewTruncatedNotice =>
      'Large file truncated to 512 KB for preview.';

  @override
  String get refreshAction => 'Refresh';

  @override
  String get switchHostTitle => 'Switch host';

  @override
  String get noSavedHostsYet => 'No saved SSH hosts yet';

  @override
  String get renameHostAction => 'Rename host';

  @override
  String get terminalTitle => 'Terminal';

  @override
  String get pasteAction => 'Paste';

  @override
  String get copySelectionAction => 'Copy selection';

  @override
  String get clearAction => 'Clear';

  @override
  String get fontSizeIncrease => 'Larger text';

  @override
  String get fontSizeDecrease => 'Smaller text';

  @override
  String get terminalPreferTmux => 'Persist session with tmux';

  @override
  String get newTerminalTabAction => 'New tab';

  @override
  String get searchChatsAndMessagesHint => 'Search chats & messages…';

  @override
  String get showArchivedLabel => 'Show archived';

  @override
  String get noMatchingChats => 'No matching conversations';

  @override
  String get restoreAction => 'Restore';

  @override
  String get conversationDetailsTitle => 'Conversation details';

  @override
  String get renameChatAction => 'Rename conversation';

  @override
  String get noActiveConversation => 'Open a conversation to inspect details.';

  @override
  String get turnsCountLabel => 'Turns';

  @override
  String get toolCallsCountLabel => 'Tool calls';

  @override
  String get changedFilesCountLabel => 'Changed files';

  @override
  String get elapsedTimeLabel => 'Elapsed';

  @override
  String get exportConversationAction => 'Export & share';

  @override
  String get sessionContextHeader => 'Session context';

  @override
  String get hostLabel => 'Host';

  @override
  String get workspaceLabel => 'Workspace';

  @override
  String get backendLabel => 'Backend';

  @override
  String get exportAndShareTitle => 'Export & share locally';

  @override
  String get exportRedactionNotice =>
      'API keys, tokens, private keys, and local home usernames are automatically redacted.';

  @override
  String get exportScopeSingle => 'This reply';

  @override
  String get exportScopeConversation => 'Full chat';

  @override
  String get includeThinkingLabel => 'Include thinking';

  @override
  String get includeToolsLabel => 'Include tool summaries';

  @override
  String get filterAll => 'All';

  @override
  String get filterRunning => 'Running';

  @override
  String get filterNeedsApproval => 'Approval';

  @override
  String get filterPinned => 'Pinned';

  @override
  String get newFolderAction => 'New folder';

  @override
  String get folderNameHint => 'Folder name';

  @override
  String get moveToFolderAction => 'Move to folder';

  @override
  String get noFolderOption => 'No folder';

  @override
  String get archiveAction => 'Archive';

  @override
  String get archivedUndoNotice => 'Conversation archived';

  @override
  String get undoAction => 'Undo';

  @override
  String get selectMultipleAction => 'Select';

  @override
  String selectedCountLabel(int count) {
    return '$count selected';
  }

  @override
  String get editAndResendAction => 'Edit & resend';

  @override
  String get forkFromHereAction => 'Fork from here';

  @override
  String get wrapCodeLabel => 'Wrap';

  @override
  String get settingsEntryShortcutsNotifications => 'Keyboard & notifications';

  @override
  String get hardwareKeyboardSection => 'External keyboard';

  @override
  String get hardwareEnterSendsTitle => 'Enter sends message';

  @override
  String get hardwareEnterSendsDesc =>
      'Send with Enter and insert newline with Shift+Enter. Otherwise Ctrl/Cmd+Enter sends.';

  @override
  String get hardwareDoubleEscHint =>
      'Double-press Esc within 500ms to stop an active agent turn.';

  @override
  String get notificationsSection => 'Background notifications';

  @override
  String get turnNotificationsTitle =>
      'Notify when turn completes or needs approval';

  @override
  String get turnNotificationsDesc =>
      'Send a redacted local notification if the app is backgrounded while an agent is working.';

  @override
  String get turnCompletedNotificationTitle => 'Agent reply finished';

  @override
  String get approvalNeededNotificationTitle => 'Agent awaiting tool approval';

  @override
  String get stagePrivateKeyInvalid =>
      'Private key format or passphrase is invalid.';

  @override
  String get hostDisplayNameOptional => 'Display name (optional)';

  @override
  String get authMethodLabel => 'Authentication';

  @override
  String get authMethodPassword => 'Password';

  @override
  String get authMethodPrivateKey => 'Private key';

  @override
  String get privateKeyPemLabel => 'SSH private key (PEM / OpenSSH)';

  @override
  String get importKeyFileAction => 'Import key file';

  @override
  String get keyPassphraseOptionalLabel => 'Key passphrase (optional)';

  @override
  String get rememberCredentialsTitle => 'Remember credentials securely';

  @override
  String get rememberCredentialsDesc =>
      'Store password or private key in OS Keychain / Keystore on this device.';

  @override
  String get autoReconnectLastHostTitle => 'Auto-reconnect last host';

  @override
  String get autoReconnectLastHostDesc =>
      'Reconnect automatically on launch when credentials are saved.';

  @override
  String get advancedHostEnvTitle => 'Default directory, PATH & environment';

  @override
  String get defaultWorkingDirOptional =>
      'Default working directory (optional)';

  @override
  String get extraPathOptionalLabel => 'Extra PATH prefix (optional)';

  @override
  String get envVarsLabel => 'Environment variables (KEY=VALUE per line)';

  @override
  String get linkStepTcp => 'TCP connection';

  @override
  String get linkStepFingerprint => 'Host fingerprint verification';

  @override
  String get linkStepAuth => 'SSH authentication';

  @override
  String get linkStepDiscovery => 'Discovering remote agents';

  @override
  String get networkDetailsTitle => 'Connection & network details';

  @override
  String get connectionStatusLabel => 'Status';

  @override
  String get latencyLabel => 'Latency';

  @override
  String get freshConnectionLabel => 'Fresh';

  @override
  String get measureLatencyAction => 'Measure latency';

  @override
  String get customAgentsTitle => 'Custom agents';

  @override
  String customAgentsCountSubtitle(int count) {
    return '$count custom CLI(s) on this host';
  }

  @override
  String get addCustomAgentAction => 'Add custom agent';

  @override
  String get editCustomAgentTitle => 'Edit custom agent';

  @override
  String get noCustomAgentsYet =>
      'No custom agent CLIs configured for this host yet.';

  @override
  String get agentDisplayNameLabel => 'Display name';

  @override
  String get commandLineLabel => 'Command line';

  @override
  String get saveAction => 'Save';

  @override
  String get savedNotice => 'Saved';

  @override
  String get configureAgentTooltip => 'Configure agent';

  @override
  String get defaultModelPolicySection => 'New chat defaults';

  @override
  String get policyFollowLast => 'Follow last used';

  @override
  String get policyPinnedDefault => 'Pinned default';

  @override
  String get policyFollowLastDesc =>
      'Switching model or effort in chat updates the default for future new chats.';

  @override
  String get policyPinnedDefaultDesc =>
      'In-chat switches stay temporary and will not overwrite your saved default.';

  @override
  String get instructionsAndOverridesSection =>
      'Instructions & launch overrides';

  @override
  String get instructionFilesTitle => 'Instruction files (AGENTS.md)';

  @override
  String get instructionFileEmptyHint =>
      'File is empty or does not exist yet. Type instructions and tap Save to create it.';

  @override
  String get instructionFileSaved => 'Instruction file saved to remote host';

  @override
  String get instructionFileSaveFailed => 'Failed to save instruction file';

  @override
  String get extraCliArgsLabel => 'Extra CLI arguments (optional)';

  @override
  String get handoffTitle => 'Continue in another Agent';

  @override
  String get handoffSubtitle =>
      'Pick another Agent on this host to hand over the current context.';

  @override
  String get handoffNoOtherAgents =>
      'No other Agent backends available on this host yet.';

  @override
  String get handoffBriefLabel => 'Handoff summary (editable)';

  @override
  String get handoffStartAction => 'Open in selected Agent';

  @override
  String get usageSheetTitle => 'Context & token usage';

  @override
  String get usageUnavailableHint =>
      'This backend has not reported token usage for the current turn yet.';

  @override
  String get contextWindowLabel => 'Context window';

  @override
  String get inputTokensLabel => 'Input';

  @override
  String get outputTokensLabel => 'Output';

  @override
  String get cachedTokensLabel => 'Cached';

  @override
  String get compactContextAction => 'Compact context (/compact)';

  @override
  String get slashHandoffDesc => 'Hand off this conversation to another Agent';

  @override
  String get slashCompactDesc => 'Ask the Agent to summarize & compact context';

  @override
  String get copyFullOutputAction => 'Copy full output';

  @override
  String get stepArgsHeader => 'Arguments';

  @override
  String get stepOutputHeader => 'Output';

  @override
  String get outputTruncatedNotice =>
      'Display capped at 60K (Copy gets full text)';

  @override
  String get stepNoOutput => 'No output recorded for this step.';

  @override
  String get agentQuestionTitle => 'Agent needs your input';

  @override
  String get otherAnswerAction => 'Other…';

  @override
  String get typeAnswerHint => 'Type your answer…';

  @override
  String get submitAnswerAction => 'Submit answer';

  @override
  String get answeredReceiptPrefix => 'Answered';

  @override
  String get composerAnswerPendingHint =>
      'Sending text will answer the pending question';

  @override
  String get retryTurnAction => 'Retry';

  @override
  String get continueTurnAction => 'Continue';

  @override
  String get starterRepoOverview => 'Summarize this repository structure';

  @override
  String get starterGitChanges => 'Review recent git changes';

  @override
  String get starterRunTests => 'Run tests and diagnose any issues';

  @override
  String get previewCodeAction => 'Preview';

  @override
  String get askAgentFixPreview => 'Ask Agent to adjust';

  @override
  String get commandRulesTitle => 'Command guardrails & audit';

  @override
  String get rulesTabLabel => 'Rules';

  @override
  String get auditLogTabLabel => 'Audit log';

  @override
  String get addCommandRuleAction => 'Add command rule';

  @override
  String get commandPatternLabel => 'Regex or keyword pattern';

  @override
  String get ruleDescriptionLabel => 'Description (optional)';

  @override
  String get ruleActionAllow => 'Allow';

  @override
  String get ruleActionAsk => 'Ask';

  @override
  String get ruleActionDeny => 'Deny';

  @override
  String get autoAllowReadOnlyTitle => 'Auto-allow safe read-only commands';

  @override
  String get autoAllowReadOnlyDesc =>
      'Automatically allow single read-only commands like git status, ls, rg, and cat.';

  @override
  String get builtInGuardrailsSection => 'Mandatory destructive guardrails';

  @override
  String get customRulesSection => 'Custom rules';

  @override
  String get auditLogEmpty => 'No tool permission decisions recorded yet.';

  @override
  String get generateEd25519KeyAction => 'Generate Ed25519 key';

  @override
  String get generatedPublicKeyTitle => 'Ed25519 key generated';

  @override
  String get generatedPublicKeyHint =>
      'Private key filled into form. Run this command on your computer to authorize the public key:';

  @override
  String get remoteSessionsTitle => 'Remote desktop sessions';

  @override
  String get noRemoteSessionsFound =>
      'No recent Codex or Claude Code sessions found on this host.';

  @override
  String get takeOverSessionAction => 'Take over';

  @override
  String get taskTimelineTitle => 'Task progress';

  @override
  String get inChatSearchHint => 'Find in conversation…';

  @override
  String get gitWorkspaceTitle => 'Workspace Git';

  @override
  String get notAGitRepository =>
      'Current workspace directory is not a Git repository.';

  @override
  String get askAgentReviewCommit => 'Review & commit';

  @override
  String get workingTreeClean => 'Working tree clean — no modified files.';

  @override
  String get subagentsTitle => 'Subagents';

  @override
  String get noSubagentsActive => 'No subagents spawned in this conversation.';

  @override
  String get agentInventoryTitle => 'MCP, skills & CLI versions';

  @override
  String get cliVersionsSection => 'Detected CLI versions';

  @override
  String get mcpServersSection => 'MCP servers';

  @override
  String get skillsAndCommandsSection => 'Skills & workflow commands';

  @override
  String get noneDetectedLabel => 'None detected';

  @override
  String get encryptedBackupTitle => 'Encrypted backup & migration';

  @override
  String get encryptedBackupDesc =>
      'Export or restore hosts and conversations using PBKDF2 + AES-256-GCM (.acfbak). Plaintext secrets stay out of backups.';

  @override
  String get backupPassphraseLabel => 'Backup passphrase (min 6 chars)';

  @override
  String get backupPassphraseMinHint =>
      'Please enter a passphrase of at least 6 characters.';

  @override
  String get exportEncryptedAction => 'Export backup';

  @override
  String get importEncryptedAction => 'Import backup';

  @override
  String get backupExportSuccess => 'Encrypted backup ready to share.';

  @override
  String backupImportSuccess(int count) {
    return 'Restored $count conversation(s) from encrypted backup.';
  }

  @override
  String get backupImportFailed =>
      'Failed to decrypt or verify backup. Check passphrase and file.';

  @override
  String get modelChannelsTitle => 'Model channels';

  @override
  String get addModelChannelAction => 'Add channel';

  @override
  String get noModelChannelsYet =>
      'Add a cloud or LAN model for your assistants.';

  @override
  String get channelNameLabel => 'Channel name';

  @override
  String get fetchModelsAction => 'Fetch models';

  @override
  String get channelModelsCsvLabel => 'Model IDs (comma separated)';

  @override
  String get autoResumeBannerText =>
      'Turn was interrupted by disconnect. Continue from where it stopped?';

  @override
  String get alternateEndpointsHint =>
      'Alternate endpoints (optional, host:port per line, e.g. LAN/Tailscale)';

  @override
  String get greetingMorning => 'Good morning';

  @override
  String get greetingNoon => 'Good afternoon';

  @override
  String get greetingAfternoon => 'Good afternoon';

  @override
  String get greetingEvening => 'Good evening';

  @override
  String get greetingNight => 'Late night';

  @override
  String get heroSubtitle => 'What would you like to do today?';

  @override
  String get chatModeStandard => 'Standard';

  @override
  String get chatModePlan => 'Plan mode';

  @override
  String get chatModeAsk => 'Ask only';

  @override
  String get chatPermissionSheetTitle => 'Permissions for this chat';

  @override
  String get permReadOnlyTitle => 'Read only';

  @override
  String get permReadOnlyDesc => 'Inspect files only, make no edits';

  @override
  String get permWorkspaceTitle => 'Edit workspace';

  @override
  String get permWorkspaceDesc => 'Edit files inside workspace, ask outside';

  @override
  String get permFullAccessTitle => 'Full access';

  @override
  String get permFullAccessDesc => 'Execute directly without asking';

  @override
  String get defaultBadgeLabel => 'Default';

  @override
  String get fullAccessConfirmTitle => 'Enable full access?';

  @override
  String get fullAccessConfirmBody =>
      'Tools will run automatically in this conversation. Mandatory destructive command guardrails still apply.';

  @override
  String get starterWorkspaceTitle => 'Explore workspace';

  @override
  String get starterWorkspaceSubtitle => 'List files and projects';

  @override
  String get starterScriptTitle => 'Write a quick script';

  @override
  String get starterScriptSubtitle => 'Count word frequency & run it';

  @override
  String get starterProjectTitle => 'New project';

  @override
  String get starterProjectSubtitle => 'Node.js with tests';

  @override
  String get starterGitTitle => 'Explain Git';

  @override
  String get starterGitSubtitle => 'rebase vs merge';

  @override
  String get tipPasteImage =>
      'Screenshots and stickers from your keyboard can be pasted right into the input';

  @override
  String get tipSwipeQuickPanel =>
      'Swipe left anywhere in chat to open the Quick Panel without interrupting streaming';

  @override
  String get tipConcurrentChats =>
      'Create or switch conversations anytime — active turns keep running in the background';

  @override
  String get tipSlashCommands =>
      'Type / for slash commands or @ to mention remote workspace files';

  @override
  String composerMessageAgentHint(String agent) {
    return 'Message $agent…';
  }

  @override
  String get headerNewChatTitle => 'New chat';

  @override
  String headerConnectedLine(String host) {
    return 'Connected · $host · SSH';
  }

  @override
  String get headerDisconnectedLine => 'Not connected';

  @override
  String get interfaceSettingsTitle => 'Interface';

  @override
  String get interfaceSettingsSubtitle =>
      'Haptics, sounds, swipe panel, tables & display';

  @override
  String get feelSectionTitle => 'Sound & haptics';

  @override
  String get feelHapticsTitle => 'Haptic feedback';

  @override
  String get feelHapticsDesc =>
      'Subtle taps on buttons & switches; distinct rhythms for done, approval, question, and errors';

  @override
  String get feelStreamHapticsTitle => 'Streaming output haptics';

  @override
  String get feelStreamHapticsDesc =>
      'Gentle pulses while replies stream: faint for prose, firmer for paragraphs, crisp for code & tools';

  @override
  String get feelSoundsTitle => 'Interface sounds';

  @override
  String get feelSoundsDesc =>
      'Subtle chimes for send, done, approval, question, error & toggles; obeys silent mode';

  @override
  String get feelLaunchSoundTitle => 'Startup chime';

  @override
  String get feelLaunchSoundDesc =>
      'Play a short subtle tone when the app launches';

  @override
  String get quickPanelSectionTitle => 'Swipe-left quick entry';

  @override
  String get quickPanelSwipeTitle => 'Swipe left to open';

  @override
  String get quickPanelSwipeDesc =>
      'Swipe right-to-left in chat. Horizontally scrollable code blocks and tables are unaffected.';

  @override
  String get quickPanelVisibleItemsTitle => 'Visible entries';

  @override
  String get quickPanelTitle => 'Quick panel';

  @override
  String get quickPanelEmptyHint => 'None selected';

  @override
  String get quickItemInspector => 'Session details';

  @override
  String get quickItemGit => 'Workspace Git';

  @override
  String get quickItemFiles => 'Workspace files';

  @override
  String get quickItemTerminal => 'Remote terminal';

  @override
  String get quickItemInventory => 'MCP & plugins';

  @override
  String get quickItemRemoteSessions => 'Remote sessions';

  @override
  String get quickItemSettings => 'Settings';

  @override
  String get tableTintSectionTitle => 'Table background';

  @override
  String get tableTintFollowTitle => 'Follow theme';

  @override
  String get tableTintFollowDesc =>
      'Tinted header, body follows page background';

  @override
  String get tableTintFillTitle => 'Tinted stripes';

  @override
  String get tableTintFillDesc =>
      'Alternating soft row tint for easier scanning';

  @override
  String get tableTintNoneTitle => 'No fill';

  @override
  String get tableTintNoneDesc => 'Clean grid lines only, lightest look';

  @override
  String get chatDisplaySectionTitle => 'Chat & work view display';

  @override
  String get showCodeWorkViewTitle => 'Show code work view';

  @override
  String get stepDisplayModeTitle => 'Work step detail';

  @override
  String get stepModeCompact => 'Compact';

  @override
  String get stepModeSummary => 'Summary';

  @override
  String get stepModeDetailed => 'Detailed';

  @override
  String get stepCollapseTimingTitle => 'Collapse work steps';

  @override
  String get stepCollapseAfterTurn => 'After reply finishes';

  @override
  String get stepCollapseOnNextMsg => 'On next message';

  @override
  String get collapsedReplyScopeTitle => 'Show when collapsed';

  @override
  String get collapsedReplyAll => 'All replies';

  @override
  String get collapsedReplyFinalOnly => 'Final answer only';

  @override
  String get telemetryDetailTitle => 'Performance & usage';

  @override
  String get telemetryCompact => 'Compact';

  @override
  String get telemetryDetailed => 'Detailed';

  @override
  String get chatSendingSectionTitle => 'Sending & interaction';

  @override
  String get busySendModeTitle => 'Send while AI works';

  @override
  String get busySendModeDesc => 'Applies to Agent conversations';

  @override
  String get busySendQueue => 'Queue';

  @override
  String get busySendSteer => 'Interrupt & send';

  @override
  String get linkOpenModeTitle => 'Open links in';

  @override
  String get linkOpenInApp => 'In-app sheet';

  @override
  String get linkOpenExternal => 'Default browser';

  @override
  String get maxConcurrentUploadsTitle => 'Concurrent file uploads';

  @override
  String concurrentUploadsValue(int count) {
    return '$count files';
  }

  @override
  String get systemPermissionsTitle => 'System permissions';

  @override
  String get systemPermissionsSubtitle => 'Permissions used by app features';

  @override
  String get permGroupAlerts => 'Reply alerts';

  @override
  String get permAllowNotifications => 'Allow notifications';

  @override
  String get permGroupVoice => 'Voice input';

  @override
  String get permAllowMicrophone => 'Allow microphone';

  @override
  String get permStatusEnabled => 'Enabled';

  @override
  String get permStatusDisabled => 'Not enabled';

  @override
  String get openLinkExternalAction => 'Open in browser';

  @override
  String get credentialSavedTag => 'Credentials saved';

  @override
  String get credentialNotSavedTag => 'Password not saved';

  @override
  String get quickReconnectTooltip => 'Reconnect now';

  @override
  String get cloneHostTooltip => 'Clone host config';

  @override
  String get hostClonedNotice =>
      'Host config copied to form. Adjust fields and connect.';

  @override
  String get cloneAndCreateAgentTooltip => 'Clone & create Agent';

  @override
  String get cloneAndCreateAgentTitle => 'Clone & create Agent';

  @override
  String get quickAddAgentOnHostAction =>
      'Quick add another Agent on this host';

  @override
  String get saveAndConnectAction => 'Save & connect';

  @override
  String get copySuffixLabel => 'Copy';

  @override
  String get allHostsFilter => 'All hosts';

  @override
  String get addNewHostTitle => 'New host';

  @override
  String editingHostTitle(String host) {
    return 'Editing: $host';
  }

  @override
  String get cloningHostTitle => 'New host (copied)';

  @override
  String get saveHostOnlyAction => 'Save host profile';

  @override
  String get hostSavedNotice => 'Host profile saved.';

  @override
  String get reuseSameHostCredsTitle => 'Reuse credentials from original host';

  @override
  String get reuseSameHostCredsDesc =>
      'Only applies when address, port, user and fingerprint match.';

  @override
  String get hostStatusOnline => 'Online';

  @override
  String get hostStatusReconnecting => 'Reconnecting';

  @override
  String get hostStatusError => 'Error';

  @override
  String get hostStatusOffline => 'Offline';

  @override
  String get currentHostBadge => 'Active';

  @override
  String connectedHostsCount(int count) {
    return '$count connected';
  }

  @override
  String autoReconnectingBanner(String host, int attempt, int max) {
    return 'Reconnecting to $host (attempt $attempt/$max)…';
  }

  @override
  String autoReconnectFailedBanner(int max, String reason) {
    return 'Auto-reconnect failed after $max attempts: $reason';
  }

  @override
  String headerReconnectingLine(int attempt, int max, String host) {
    return 'Reconnecting ($attempt/$max) · $host';
  }

  @override
  String headerReconnectFailedLine(String host) {
    return 'Reconnect failed · $host';
  }

  @override
  String headerOfflineHostLine(String host) {
    return 'Offline · $host';
  }

  @override
  String get retryReconnectAction => 'Retry';

  @override
  String get hostSettingsAction => 'Host setup';

  @override
  String get onboardingSkipAction => 'Skip';

  @override
  String get onboardingNextAction => 'Next';

  @override
  String get onboardingStep1Title => 'Your private AI Agents, in your pocket';

  @override
  String get onboardingStep1Body =>
      'Connect directly over SSH or Tailscale to Codex, Claude Code, OpenClaw, Hermes, and AGY running on your own Mac or Linux machines. No cloud relay — credentials stay in your device Keychain.';

  @override
  String get onboardingStep2Title =>
      'Multi-host, concurrent chats & fast gestures';

  @override
  String get onboardingStep2Body =>
      'Manage multiple computers side by side, run concurrent chats without blocking, swipe from the left edge for hosts & history, and swipe from the right edge for Git, Files, and Terminal.';

  @override
  String get onboardingStep3Title => 'How would you like to start?';

  @override
  String get onboardingStep3Body =>
      'Connect your own host right away, read the 2-minute computer setup guide, or explore everything immediately in Offline Demo Mode.';

  @override
  String get onboardingConnectHostAction => 'Connect my first host';

  @override
  String get onboardingTryDemoAction => 'Try Interactive Demo (Offline)';

  @override
  String get onboardingOpenGuideAction => 'Computer setup & SSH guide';

  @override
  String get onboardingLegalNotice =>
      'By continuing, you acknowledge our Privacy Policy and Terms of Service. All chats and SSH credentials remain local on your device.';

  @override
  String get demoModeBannerTitle => 'Interactive Demo Mode (Offline Sandbox)';

  @override
  String get demoModeBannerSubtitle =>
      'Simulated multi-host & streaming workspace — no SSH server required.';

  @override
  String get exitDemoAction => 'Exit demo';

  @override
  String get exitDemoAndConnectAction => 'Connect my host';

  @override
  String get settingsEntryOnboardingHelp => 'New user guide & demo';

  @override
  String get settingsOnboardingHelpSubtitle =>
      'Welcome tour, SSH setup commands, troubleshooting & demo mode';

  @override
  String get replayOnboardingTitle => 'Replay welcome tour';

  @override
  String get replayOnboardingSubtitle =>
      'Walk through AgentLink\'s core workflow and gestures again';

  @override
  String get quickStartGuideTitle => 'Setup guide & troubleshooting';

  @override
  String get quickStartGuideSubtitle =>
      'Mac/Linux SSH, Tailscale, Agent CLI commands & Connection Doctor';

  @override
  String get demoModeToggleTitle => 'Interactive Demo Mode';

  @override
  String get demoModeToggleSubtitleOn =>
      'Currently running offline sandbox — tap to exit';

  @override
  String get demoModeToggleSubtitleOff =>
      'Try multi-host chats, model switching & diffs without an SSH server';

  @override
  String get guideTabSsh => 'SSH & Network';

  @override
  String get guideTabAgents => 'Agent CLIs';

  @override
  String get guideTabTips => 'Gestures & Multi-Host';

  @override
  String get guideTabDoctor => 'Troubleshoot';

  @override
  String get guideMacSshTitle => '1. Enable SSH on macOS';

  @override
  String get guideMacSshBody =>
      'Open System Settings → General → Sharing → enable Remote Login, then allow your user account.';

  @override
  String get guideLinuxSshTitle => '2. Enable SSH on Ubuntu / Linux';

  @override
  String get guideLinuxSshBody =>
      'Install and start OpenSSH Server so AgentLink can reach your host on LAN or Tailscale.';

  @override
  String get guideTailscaleTitle =>
      '3. Connect securely anywhere with Tailscale';

  @override
  String get guideTailscaleBody =>
      'Install Tailscale on both your phone and computer, then run this command on your computer to copy its private 100.x IP address:';

  @override
  String get guideKeyAuthTitle => '4. Recommended: One-tap Ed25519 SSH Key';

  @override
  String get guideKeyAuthBody =>
      'In SSH Host & Connection → Private Key, tap Generate Ed25519 Key and paste the copied command on your computer for passwordless auto-reconnect.';

  @override
  String get guideAgentsCheckTitle =>
      'Verify installed Agent CLIs on your computer';

  @override
  String get guideAgentsCheckBody =>
      'AgentLink automatically discovers Codex, Claude Code, OpenClaw, Hermes, and AGY in your PATH. Run this command to check which binaries are available:';

  @override
  String get guidePathTipTitle =>
      'Agent installed via nvm / Homebrew / uv not found?';

  @override
  String get guidePathTipBody =>
      'Non-interactive SSH shells may omit user PATH entries. Open SSH Host → Advanced Environment and add your bin folder (for example `/opt/homebrew/bin:~/.local/bin`).';

  @override
  String get guideGesturesTitle => 'Core gestures & productivity shortcuts';

  @override
  String get guideGesturesBody =>
      '• Swipe from the left edge: open multi-host filter & conversation drawer.\n• Swipe from the right edge: open quick tools (Git, Files, Terminal, Inspector).\n• Type `@` in the composer: mention files from your remote workspace.\n• Clone host / Clone Agent: duplicate an existing server or backend in one tap.';

  @override
  String get doctorHeaderTitle => 'Connection Doctor';

  @override
  String get doctorHeaderSubtitle =>
      'Match your connection status below to see the exact cause and fix command.';

  @override
  String get doctorCurrentIssueTag => 'Current issue';

  @override
  String get doctorNetworkTitle => 'Network unreachable / timeout';

  @override
  String get doctorNetworkFix =>
      'Verify Tailscale or Wi-Fi is active on both devices, confirm port 22 is listening, and test reachability:';

  @override
  String get doctorAuthTitle => 'Authentication or private key rejected';

  @override
  String get doctorAuthFix =>
      'Check username, password, or `~/.ssh/authorized_keys` permissions on the remote host:';

  @override
  String get doctorFingerprintTitle => 'Host key unverified or mismatch';

  @override
  String get doctorFingerprintFix =>
      'Compare the SHA256 fingerprint shown in AgentLink against your computer\'s host key before trusting:';

  @override
  String get doctorDiscoveryTitle => 'SSH connected, but no Agents discovered';

  @override
  String get doctorDiscoveryFix =>
      'Verify at least one supported CLI is installed or add a custom command in Custom Agents:';

  @override
  String get copyCommandAction => 'Copy command';

  @override
  String get commandCopiedNotice => 'Command copied to clipboard.';

  @override
  String get hostNeedHelpAction => 'Setup guide & troubleshooting';

  @override
  String get aboutTermsTitle => 'Terms of Service';

  @override
  String get aboutTermsSubtitle =>
      'Usage scope, remote host responsibility & local data ownership';

  @override
  String get termsCard1Title => 'Direct Private Client';

  @override
  String get termsCard1Body =>
      'AgentLink is a client-side terminal and AI Agent interface that connects directly to remote computers you explicitly configure. We do not operate cloud relays or host AI models on your behalf.';

  @override
  String get termsCard2Title => 'Authorized Host Access Only';

  @override
  String get termsCard2Body =>
      'You are responsible for ensuring you have authorization to connect to each configured SSH host and for reviewing commands, file edits, and tool approvals executed by AI Agents on your machines.';

  @override
  String get termsCard3Title => 'Local Data & Backup Ownership';

  @override
  String get termsCard3Body =>
      'All chat archives, host settings, and encrypted credentials are stored locally on your device. You can export encrypted backups or wipe all local data at any time in Settings → Data & Storage.';

  @override
  String get termsCard4Title => 'Third-Party CLIs & Open Source';

  @override
  String get termsCard4Body =>
      'Third-party backends (such as Codex, Claude Code, OpenClaw, Hermes, and AGY) and their model providers are governed by their respective terms and licenses.';

  @override
  String get changelogV034 =>
      'Added multi-host management & cross-host conversation routing, automatic exponential-backoff reconnection with cold-start conversation resume, Quick Clone for hosts and Agents, First-Launch Onboarding Wizard, Offline Interactive Demo Mode, Setup Guide & Connection Doctor, and App Store / Google Play compliance hardening.';

  @override
  String get sidePanelTabOverview => 'Overview';

  @override
  String get sidePanelTabContext => 'Context';

  @override
  String get sidePanelTabChanges => 'Changes';

  @override
  String get sidePanelTabProgress => 'Progress';

  @override
  String get sidePanelTabTools => 'Tools';

  @override
  String get sidePanelRuntimeHeader => 'Runtime & controls';

  @override
  String get sidePanelContextSectionHeader => 'Context footprint';

  @override
  String get sidePanelContextActionsHeader => 'Context actions';

  @override
  String get sidePanelSessionMetadataHeader => 'Session metadata';

  @override
  String get sidePanelToolsHeader => 'Workspace & extensions';

  @override
  String get sidePanelShortcutsHint =>
      'Customize shortcuts in Settings → Interface';

  @override
  String get sidePanelStatusRunning => 'Running';

  @override
  String get sidePanelStatusIdle => 'Ready';

  @override
  String sidePanelTurnsSummary(int count, String status) {
    return '$count turns · $status';
  }

  @override
  String get sidePanelContextHighWarning =>
      'Context nearly full — consider compacting';

  @override
  String sidePanelContextEstimateHint(String tokens) {
    return 'Local estimate ~$tokens tokens (waiting for backend usage)';
  }

  @override
  String get sidePanelTotalTokensLabel => 'Total';

  @override
  String sidePanelCacheHitLabel(int percent) {
    return 'Cache hit $percent%';
  }

  @override
  String get sidePanelMessagesCountLabel => 'Messages';

  @override
  String get sidePanelCharactersLabel => 'Characters';

  @override
  String get sidePanelEstimatedTokensLabel => 'Est. tokens';

  @override
  String get sidePanelAttachmentsLabel => 'Attachments';

  @override
  String get sidePanelEnvKeysLabel => 'Env vars';

  @override
  String get sidePanelSessionIdLabel => 'Session ID';

  @override
  String get sidePanelCommandLabel => 'Command';

  @override
  String get sidePanelCopiedValue => 'Copied to clipboard';

  @override
  String sidePanelViewAllAction(int count) {
    return 'View all ($count)';
  }

  @override
  String sidePanelQueuedTurnsHeader(int count) {
    return 'Queued follow-ups ($count)';
  }

  @override
  String get sidePanelPendingApprovalBanner =>
      'Waiting for permission approval';

  @override
  String get sidePanelPendingPlanBanner => 'Plan awaiting review';

  @override
  String get sidePanelNoChangesYet =>
      'No file changes recorded in this conversation yet.';

  @override
  String get sidePanelNoProgressYet =>
      'No task checklist or queued follow-ups yet.';

  @override
  String get sidePanelCompactUnavailableHint =>
      'Connect and finish the current turn to compact context.';

  @override
  String get sidePanelNoConversationHint =>
      'Start or select a conversation to inspect its live context, tokens, and files.';

  @override
  String get sidePanelModeLabel => 'Mode';

  @override
  String get sidePanelPermissionLabel => 'Permissions';

  @override
  String get persistentAuto => 'Use a running Codex service automatically';

  @override
  String get foregroundSessionWarning =>
      'Foreground session. Leaving the app may interrupt this task.';

  @override
  String get persistentSessionsTitle => 'Keep working on the host';

  @override
  String get persistentSessionsHint =>
      'Codex only. Requires a running native app-server daemon on the host. Disconnecting leaves tasks running. Use a separate CODEX_HOME for each account; CLI overrides are not supported.';

  @override
  String get persistentDisconnected =>
      'Disconnected. Remote work may continue. Reconnect to check before sending again.';

  @override
  String get persistentRunningHint =>
      'Work runs on the host. Closing this app does not stop it.';

  @override
  String get persistentPrepare => 'Start the existing host service';

  @override
  String get persistentPrepared =>
      'Host service started. Save settings, then connect.';

  @override
  String get persistentUnavailable =>
      'Host service unavailable. Prepare a compatible Codex daemon in the host terminal; no automatic install or upgrade was performed.';

  @override
  String get persistentConfigError =>
      'Persistent mode requires a dedicated CODEX_HOME and no other CLI or environment overrides.';

  @override
  String get persistentScopeError =>
      'This conversation belongs to a different runtime configuration. Restore its original account configuration to reconnect.';

  @override
  String get persistentUnknownSubmission =>
      'A message has unconfirmed delivery. Inspect the recovered history before sending it again.';

  @override
  String get previewWebFailed => 'Could not open this page.';

  @override
  String get previewUnavailable => 'This reference cannot be opened here.';

  @override
  String get previewUnknownHost => 'Unknown host';

  @override
  String previewHostWebUnavailable(String host) {
    return 'This address belongs to $host. It requires a host preview.';
  }

  @override
  String get previewFileOpen => 'Open file';

  @override
  String get previewFileViewerUnavailable =>
      'No viewer could open this file. You can share it with another app.';

  @override
  String get previewOutsideWorkspace =>
      'The file is outside the authorized workspace.';

  @override
  String get previewMissing => 'The file no longer exists at this path.';

  @override
  String get previewDenied =>
      'This file cannot be read with the current permission.';

  @override
  String get previewUnsupported =>
      'The file type or remote reader is unavailable.';

  @override
  String get previewTooLarge => 'The file exceeds the preview size limit.';

  @override
  String get previewSourceUnavailable =>
      'The original host or workspace is unavailable. Reconnect to that host and retry.';

  @override
  String get previewOpenFolder => 'Open folder';

  @override
  String previewLineUnavailable(int line) {
    return 'Line $line is outside the displayed text.';
  }

  @override
  String get dismissKeyboardOnSend => 'Dismiss keyboard after sending';

  @override
  String get quotaDashboardTitle => 'Agent quota & usage';

  @override
  String get quotaLocalUsage => 'Usage recorded in this app';

  @override
  String get quotaRefreshAll => 'Refresh all Codex quotas';

  @override
  String get quotaSwitchAgent => 'Switch to this Agent';

  @override
  String get quotaRefreshFailed => 'Could not refresh quota';

  @override
  String get quotaNoSnapshot => 'No reported quota';

  @override
  String get quotaNoAgents => 'No Agent profiles available';

  @override
  String get quotaSevenDays => 'Last 7 days';

  @override
  String get quotaThirtyDays => 'Last 30 days';

  @override
  String get quotaAllTime => 'All time';

  @override
  String get quotaLimitReached => 'Limit reached';

  @override
  String get quotaLow => 'Quota running low';

  @override
  String get quotaRefreshNeeded =>
      'Reset time passed · refresh for current quota';

  @override
  String quotaWindowMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String quotaTokenTotal(String count) {
    return '$count tokens';
  }

  @override
  String quotaResetsAt(String time) {
    return 'Resets $time';
  }

  @override
  String get previewHostWebOpen => 'Preview on original host';

  @override
  String get previewHostWebReadOnly =>
      'Reads page text from this host and port. Links, scripts and forms are disabled.';

  @override
  String get previewHostWebEmpty => 'No visible page text';

  @override
  String get persistentStateUnknown => 'Remote state unknown';

  @override
  String get persistentStateIdle => 'Host ready';

  @override
  String get persistentStateApproval => 'Waiting for your approval';

  @override
  String get persistentStateInput => 'Waiting for your answer';

  @override
  String persistentLastChecked(String time) {
    return 'Checked $time';
  }

  @override
  String get privacyContactTitle => 'Privacy requests and support';

  @override
  String get chatNewContent => 'New messages · jump to latest';

  @override
  String get settingsEntryGeneral => 'General';

  @override
  String get settingsGeneralSubtitle =>
      'Appearance, language, input, alerts & reset';

  @override
  String get generalPageTitle => 'General';

  @override
  String get generalSectionDisplay => 'Display & Interaction';

  @override
  String get generalSectionInput => 'Input & Sending';

  @override
  String get generalSectionAlerts => 'Task Alerts & Dynamic Island';

  @override
  String get generalSectionSystem => 'Permissions & Storage';

  @override
  String get generalResetDefaultsTitle => 'Reset general preferences';

  @override
  String get generalResetDefaultsDesc =>
      'Resets theme, language, interface, keyboard, notification and Live Activity preferences while keeping hosts, credentials and chats';

  @override
  String get generalResetDefaultsConfirmTitle => 'Reset general preferences?';

  @override
  String get generalResetDefaultsConfirmBody =>
      'Theme, language, interface, keyboard, notification and Live Activity settings will return to defaults. Saved hosts, SSH credentials, chat history and command rules will be preserved.';

  @override
  String get generalResetDefaultsAction => 'Reset';

  @override
  String get generalResetDefaultsDone =>
      'General preferences reset to defaults';

  @override
  String get settingsEntryNotificationsLiveActivity =>
      'Notifications & Live Activity';

  @override
  String get settingsNotificationsLiveActivitySubtitle =>
      'Task alerts, approvals & Dynamic Island';

  @override
  String get notificationsLiveActivityTitle => 'Notifications & Live Activity';

  @override
  String get notifSummaryEnabled => 'Alerts on';

  @override
  String get notifSummaryDisabled => 'Alerts off';

  @override
  String get liveActivitySummaryOn => 'Island on';

  @override
  String get liveActivitySummaryOff => 'Island off';

  @override
  String get notifPermSectionTitle => 'System permissions';

  @override
  String get permAllowLiveActivities => 'Live Activities & Dynamic Island';

  @override
  String get permStatusUnsupported => 'Unsupported';

  @override
  String get permActionEnable => 'Enable';

  @override
  String get notifTasksSectionTitle => 'Task notifications';

  @override
  String get notifMasterTitle => 'Enable task notifications';

  @override
  String get notifMasterDesc =>
      'Receive alerts for Agent progress while backgrounded or viewing another chat';

  @override
  String get notifEventCompletedTitle => 'Task completed';

  @override
  String get notifEventCompletedDesc => 'Notify when an Agent turn finishes';

  @override
  String get notifEventApprovalTitle => 'Approval requests (Time-Sensitive)';

  @override
  String get notifEventApprovalDesc =>
      'High-priority alert when local or remote tools need approval';

  @override
  String get notifEventQuestionPlanTitle => 'Questions & plan reviews';

  @override
  String get notifEventQuestionPlanDesc =>
      'Notify when an Agent asks a question or awaits plan review';

  @override
  String get notifEventFailureTitle => 'Failures & disconnects';

  @override
  String get notifEventFailureDesc =>
      'Notify if a running task fails or loses connection';

  @override
  String get notifOtherChatTitle => 'Notify for other chats in foreground';

  @override
  String get notifOtherChatDesc =>
      'Show banner when a background chat needs attention while you are in another chat';

  @override
  String get notifMinDurationTitle => 'Minimum duration for completion alert';

  @override
  String get notifMinDurationDesc =>
      'Skip completion alerts for quick replies shorter than this threshold';

  @override
  String get notifMinDurationImmediate => 'Always';

  @override
  String notifMinDurationSeconds(int seconds) {
    return '${seconds}s';
  }

  @override
  String get notifSoundTitle => 'Notification sound';

  @override
  String get notifSoundDesc =>
      'Play the default alert sound when delivering notifications';

  @override
  String get notifPrivacyTitle => 'Lock screen & banner privacy';

  @override
  String get notifPrivacySummary => 'Redacted summary';

  @override
  String get notifPrivacyStatusOnly => 'Status only';

  @override
  String get notifTestButtonTitle => 'Send test notification';

  @override
  String get notifTestSentFeedback => 'Test notification sent';

  @override
  String get liveActivitySectionTitle => 'Dynamic Island & Live Activities';

  @override
  String get liveActivityMasterTitle => 'Enable Live Activity progress';

  @override
  String get liveActivityMasterDesc =>
      'Show running phase, active tool and live timer in Dynamic Island and Lock Screen';

  @override
  String get liveActivityUnsupportedHint =>
      'Requires iOS 16.1 or newer for Live Activities and Dynamic Island';

  @override
  String get liveActivityDisabledInOsHint =>
      'Live Activities are disabled in iOS Settings. Tap the permission row above to enable.';

  @override
  String get liveActivityDetailTitle => 'Display detail';

  @override
  String get liveActivityDetailSteps => 'Current step';

  @override
  String get liveActivityDetailStatusOnly => 'Status & timer only';

  @override
  String get liveActivityDismissalTitle => 'Keep after completion';

  @override
  String get liveActivityDismissImmediate => 'Immediate';

  @override
  String liveActivityDismissAfterSec(int seconds) {
    return '${seconds}s';
  }

  @override
  String get liveActivityDismissManual => 'Manual';

  @override
  String get liveActivityPreviewButtonTitle => 'Preview Dynamic Island (10s)';

  @override
  String get liveActivityPreviewStartedFeedback =>
      'Live Activity preview started. Switch to Home or Lock Screen to view (auto-ends in 10s).';

  @override
  String get liveActivityPreviewUnavailableFeedback =>
      'Unable to start Live Activity preview. Requires iOS 16.1+ with Live Activities enabled.';

  @override
  String get liveActivityBackgroundNote =>
      'Live step updates run while connected; while suspended in the background, iOS keeps the native timer running and syncs the latest status on resume.';

  @override
  String get settingsGroupAgentHosts => 'Agents & Hosts';

  @override
  String get settingsGroupSafetyAlerts => 'Security & Alerts';

  @override
  String get settingsGroupAppAndData => 'App & Data';

  @override
  String get settingsEntryAgentHub => 'Agent Hub';

  @override
  String get settingsAgentHubSubtitle =>
      'Local & remote agents, channels, tools and usage';

  @override
  String get settingsEntrySecurityPermissions => 'Security & Permissions';

  @override
  String get settingsEntryDataBackup => 'Data & Backup';

  @override
  String get settingsEntryHelpAbout => 'Help & About';

  @override
  String get generalSectionReset => 'Reset';

  @override
  String get agentHubLocalTarget => 'Local';

  @override
  String get agentHubLocalSection => 'Local AI & Tools';

  @override
  String get agentHubManageLocalAgents => 'Manage Local Agents';

  @override
  String get agentHubManageLocalAgentsSubtitle =>
      'Configure local assistants, prompts and default models';

  @override
  String get agentHubModelChannelsSubtitle =>
      'Manage direct model providers, keys and model lists';

  @override
  String get agentHubToolsTasksTitle => 'Capabilities';

  @override
  String get agentHubToolsTasksSubtitle =>
      'Manage local tool extensions and task workflows';

  @override
  String get agentHubUsageAndEnvSection => 'Usage & Environment';

  @override
  String get agentHubQuotaAllHostsSubtitle =>
      'Inspect Agent quotas and usage across hosts';

  @override
  String get agentHubRemoteEnvTitle => 'Remote Agent Environment';

  @override
  String get agentHubRemoteEnvSubtitle =>
      'Install, configure or upgrade Agent runtimes on remote hosts';

  @override
  String get agentHubConnectToInspectTitle =>
      'Connect to inspect this host\'s Agents';

  @override
  String get agentHubMoreBackendsTitle => 'Custom & Manual Backends';

  @override
  String get agentHubMoreBackendsSubtitle =>
      'Specify executable paths, directories or custom wrappers';

  @override
  String get agentHubMoreBackendsAction => 'Advanced';

  @override
  String get securitySectionAgentExecution => 'Agent Execution Policy';

  @override
  String get securitySectionDevicePermissions => 'Device System Permissions';

  @override
  String securityCommandRulesCount(int count) {
    return '$count protection rules & audit log';
  }

  @override
  String get dataBackupEncryptedSubtitle =>
      'Export or import end-to-end encrypted backup';
}
