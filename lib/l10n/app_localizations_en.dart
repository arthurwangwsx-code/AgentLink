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
  String get settingsEntryAbout => 'About Agent Chat';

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
      'Choose how Agent Chat looks on this device. System mode adapts automatically.';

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
}
