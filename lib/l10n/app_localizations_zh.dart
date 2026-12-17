// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'AgentLink';

  @override
  String get chatsTab => '聊天';

  @override
  String get settingsTitle => '设置';

  @override
  String get hostsAndChats => '主机与会话';

  @override
  String get newChat => '新对话';

  @override
  String get searchChatsHint => '搜索对话或主机';

  @override
  String get noChatsYet => '还没有对话记录';

  @override
  String get emptyChatTitle => '想和 Agent 聊什么？';

  @override
  String get emptyChatSubtitle =>
      '通过 SSH 直连 Codex、Claude Code、OpenClaw、Hermes、Antigravity 或任意 ACP Agent。';

  @override
  String get emptyChatAction => '连接主机';

  @override
  String get connectYourAgent => '连接你的 Agent';

  @override
  String get setUpAction => '配置连接';

  @override
  String get connectAction => '连接';

  @override
  String get reconnectAction => '重新连接';

  @override
  String get disconnectAction => '断开连接';

  @override
  String get messagePlaceholder => '给 Agent 发消息…';

  @override
  String get connectBeforeMessaging => '请先连接一个 Agent';

  @override
  String get sendTooltip => '发送';

  @override
  String get stopTooltip => '停止';

  @override
  String get waitingReply => '思考中…';

  @override
  String get scrollToBottomTooltip => '回到底部';

  @override
  String get copyCode => '复制';

  @override
  String get copied => '已复制';

  @override
  String get copyMessage => '复制消息';

  @override
  String get archiveIssueBanner => '本机历史读取或保存失败；已保留既有存档。';

  @override
  String get longReplyPreviewNotice => '\n\n[长回复只显示前 64K 字符]';

  @override
  String get outputLimitNotice => '\n[已达显示上限]';

  @override
  String get viewLocalConversation => '本机对话';

  @override
  String get deleteLocalChatTooltip => '删除本机对话';

  @override
  String get deleteLocalChatTitle => '只删除这条本机对话？';

  @override
  String get deleteLocalChatBody => '仅清除本机记录，不影响远端主机。';

  @override
  String get cancelAction => '取消';

  @override
  String get deleteAction => '删除';

  @override
  String get forgetHostTooltip => '移除主机';

  @override
  String get forgetHostTitle => '从此设备移除此主机？';

  @override
  String get forgetHostBody => '不影响远端主机，已有聊天仍保留。';

  @override
  String get forgetAction => '移除';

  @override
  String get savedHostsSection => '已保存主机';

  @override
  String get addHostAction => '添加 SSH 主机';

  @override
  String get configureHostSection => 'SSH 主机连接';

  @override
  String get hostAddressLabel => 'Tailscale 或 SSH 地址';

  @override
  String get usernameLabel => 'SSH 用户名';

  @override
  String get portLabel => '端口';

  @override
  String get verifyFingerprintAction => '验证主机指纹';

  @override
  String get fingerprintCompareHint => '请与电脑本机或管理员提供的 SHA256 指纹比对。';

  @override
  String get verifiedFingerprintLabel => '已核对的 SHA256 指纹';

  @override
  String get passwordLabel => 'SSH 密码（仅本次运行有效）';

  @override
  String get testAndDiscoverAction => '测试 SSH 并查找 Agent';

  @override
  String get discoveredAgentsSection => '可用 Agent';

  @override
  String get noAgentsFoundHint => '未自动发现受支持的 Agent，可在下方手动配置。';

  @override
  String get manualBackendToggle => '手动配置后端';

  @override
  String get protocolLabel => '后端协议';

  @override
  String get executablePathLabel => '可执行文件绝对路径';

  @override
  String get workingDirLabel => '工作目录绝对路径';

  @override
  String get customBackendTitle => '自定义 Agent';

  @override
  String get openChatAction => '打开聊天';

  @override
  String get appearanceAndLanguageSection => '语言设置';

  @override
  String get languageSystem => '跟随系统';

  @override
  String get languageChinese => '简体中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get privacyNotice => '密码仅保存在内存中，不会落盘或发送给聊天模型；聊天历史仅保留在本机，不主动同步。';

  @override
  String get transportLabel => 'SSH';

  @override
  String get pooledLabel => '连接已复用';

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
  String get stageOffline => '尚未连接';

  @override
  String get stageFingerprint => '核对主机指纹中…';

  @override
  String get stageNetwork => '无法连接 SSH，请检查 Tailscale、主机地址及端口。';

  @override
  String get stageHandshake => 'SSH 握手失败，尚未完成验证。';

  @override
  String get stageUnverified => '核对下方指纹后，填入你从可信渠道取得的指纹。';

  @override
  String get stageMismatch => '主机指纹不匹配，登录凭据未发送。';

  @override
  String get stageAuthentication => 'SSH 登录未通过，请检查用户名和密码。';

  @override
  String get stageSsh => 'SSH 已验证';

  @override
  String get stageDiscovering => '正在查找已安装的 Agent…';

  @override
  String get stageDiscovery => '探测没有完成，可重试或手动指定路径。';

  @override
  String get stageAgentConnecting => '正在启动 Agent 并等待握手…';

  @override
  String get stageAgent => 'Agent 没有就绪，请检查其在主机上的登录、路径和 CLI 配置。';

  @override
  String get stageInvalidAgent => '路径或工作目录不合法，请使用不含控制字符的绝对路径。';

  @override
  String get stageOnline => 'Agent 在线';

  @override
  String get stageReconnecting => '正在重连 SSH…';

  @override
  String get stageStopped => '已停止';

  @override
  String get stageUnconfirmed => '结果未确认，不会重发。';

  @override
  String get stageDefault => '连接未完成，请查看设置。';

  @override
  String get recentChatsHeader => '近期对话';

  @override
  String get drawerHostsHeader => '主机';

  @override
  String get switchAgentTitle => '切换 Agent 或主机';

  @override
  String currentHostLabel(String host) {
    return '主机：$host';
  }

  @override
  String get settingsGroupConnections => '连接与后端';

  @override
  String get settingsGroupPreferences => '通用偏好';

  @override
  String get settingsGroupAbout => '关于与合规';

  @override
  String get settingsEntryHostConnection => 'SSH 主机与连接';

  @override
  String get settingsEntryAgentsBackends => 'Agent 与后端';

  @override
  String get settingsEntryDiagnostics => '网络与诊断';

  @override
  String get settingsEntryAppearance => '外观主题';

  @override
  String get settingsEntryLanguage => '语言设置';

  @override
  String get settingsEntryDataStorage => '数据与存储';

  @override
  String get settingsEntryAbout => '关于 AgentLink';

  @override
  String get settingsHostSummaryNone => '尚未配置';

  @override
  String settingsAgentsSummaryCount(int count) {
    return '已发现 $count 个';
  }

  @override
  String get settingsAgentsSummaryUnverified => '请先验证 SSH 主机';

  @override
  String settingsStorageSummary(int chats, int hosts) {
    return '$chats 条对话 · $hosts 台主机';
  }

  @override
  String get settingsManageAllBackends => '管理全部后端与手动配置';

  @override
  String get settingsAgentsNeedHostHint =>
      '请先在「SSH 主机与连接」完成主机验证，即可自动探测已安装的 Agent 或手动指定后端路径。';

  @override
  String get settingsGoToHostSetup => '前往配置 SSH 主机';

  @override
  String get settingsProtocolGuideTitle => '支持的后端协议';

  @override
  String get settingsProtocolAcpDesc =>
      'ACP v1 JSON-RPC 协议（支持 Antigravity、Hermes、OpenClaw 及 ACP 包装器）。';

  @override
  String get settingsProtocolCodexDesc =>
      'Codex CLI JSONL 流式协议，支持自动 thread 续聊。';

  @override
  String get settingsProtocolClaudeDesc =>
      'Claude Code stream-json NDJSON 流式协议，支持 session 续聊。';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get appearanceDescription => '选择应用在此设备上的显示外观，跟随系统将自动适配浅色与深色模式。';

  @override
  String get languageDescription => '选择应用界面显示语言，切换后立即生效。';

  @override
  String get diagnosticsOverviewSection => '连接状态';

  @override
  String get diagnosticsTransportLabel => '传输协议';

  @override
  String get diagnosticsPhaseLabel => '当前阶段';

  @override
  String get diagnosticsPoolingLabel => '连接复用';

  @override
  String get diagnosticsPoolingReused => '已启用 SSH 长连接复用';

  @override
  String get diagnosticsPoolingFresh => '直连 / 空闲';

  @override
  String get diagnosticsLatencyLabel => '最近 RTT 延迟';

  @override
  String get diagnosticsLatencyUnknown => '暂未测速';

  @override
  String get diagnosticsPingAction => '测量延迟（Ping）';

  @override
  String get diagnosticsCopyAction => '复制脱敏诊断信息';

  @override
  String get diagnosticsCopiedSnack => '已复制脱敏诊断信息';

  @override
  String get diagnosticsSanitizedNote => '复制的诊断摘要不包含密码、主机指纹、主机地址或任何聊天原文。';

  @override
  String get diagnosticsTailscaleTipsTitle => '私网连接排查建议';

  @override
  String get diagnosticsTailscaleTip1 => '确认手机与目标电脑的 Tailscale 均已开启并在线。';

  @override
  String get diagnosticsTailscaleTip2 =>
      '若 RTT 延迟高于 250 ms，可检查是否经过 DERP 中继而非直连 P2P。';

  @override
  String get diagnosticsTailscaleTip3 =>
      '切换 Wi-Fi 或蜂窝网络会安全断开空闲 SSH 连接，点击重连即可恢复。';

  @override
  String get storageSummaryTitle => '本地存档';

  @override
  String get storageConversationsLabel => '本机对话数';

  @override
  String get storageMessagesLabel => '存储消息数';

  @override
  String get storageSizeLabel => '存档文件大小';

  @override
  String get storageSavedHostsLabel => '已保存 SSH 主机';

  @override
  String get storageStatusLabel => '存档状态';

  @override
  String get storageStatusHealthy => '正常（原子写入 v2）';

  @override
  String get storageStatusReadOnly => '只读保护中';

  @override
  String get storageReadOnlyHint => '现有存档无法解析或来自更高版本，已禁止清空/覆盖以保护原始数据。';

  @override
  String get storageActionsSection => '数据管理';

  @override
  String get storageClearChatsAction => '清空本机对话历史';

  @override
  String get storageClearChatsSubtitle => '仅清除此设备上的对话记录，保留已保存主机。';

  @override
  String get storageClearChatsConfirmTitle => '清空全部本机对话？';

  @override
  String get storageClearChatsConfirmBody =>
      '此操作将永久删除本机全部聊天记录，不会影响已保存的 SSH 主机和远端电脑。';

  @override
  String get storageClearChatsDone => '已清空本机对话历史';

  @override
  String get storageResetPrefsAction => '重置外观与语言偏好';

  @override
  String get storageResetPrefsSubtitle => '将外观主题和界面语言恢复为跟随系统。';

  @override
  String get storageResetPrefsConfirmTitle => '重置偏好设置？';

  @override
  String get storageResetPrefsConfirmBody => '外观主题和界面语言将恢复为系统默认设置。';

  @override
  String get storageResetPrefsDone => '已恢复系统默认偏好';

  @override
  String get confirmAction => '确认';

  @override
  String get aboutVersionLabel => '版本';

  @override
  String get aboutTagline => '面向私网 SSH 与多协议 AI Agent 的跨平台通用聊天前端。';

  @override
  String get aboutSupportedStack => '传输协议：SSH（可扩展） · 后端：ACP、Codex、Claude Code';

  @override
  String get aboutLinksSection => '说明与合规';

  @override
  String get aboutChangelogTitle => '更新说明';

  @override
  String get aboutChangelogSubtitle => '版本历史与核心能力演进';

  @override
  String get aboutPrivacyTitle => '隐私与安全说明';

  @override
  String get aboutPrivacySubtitle => '凭据策略、主机指纹校验与本地存储边界';

  @override
  String get aboutLicensesTitle => '开源许可';

  @override
  String get aboutLicensesSubtitle => '第三方依赖库与开源协议声明';

  @override
  String get aboutReleaseInfoSection => '支持与上线信息';

  @override
  String get aboutHomepageLabel => '官方网站';

  @override
  String get aboutSupportLabel => '反馈支持';

  @override
  String get aboutLegalLabel => '合规与备案说明';

  @override
  String get changelogV030 =>
      '重构为通用多后端聊天架构：新增 SSH 单主机连接复用、Codex/Claude Code/ACP 适配器、对齐 Codex 的滑动抽屉、正式多语言与可扩展设置中心。';

  @override
  String get changelogV020 => '新增本机原子持久化存档、多会话搜索与管理、受控 Markdown 渲染与自动化 QA 门禁。';

  @override
  String get changelogV010 =>
      '首个面向 Android 与 iOS 的私网 Tailscale SSH + ACP v1 流式聊天 MVP。';

  @override
  String get privacyCardCredTitle => '密码仅驻留内存';

  @override
  String get privacyCardCredBody =>
      'SSH 登录密码仅在当前运行期保存于内存中，绝不写入本机磁盘、日志或诊断信息，也绝不发送给任何 AI 模型。';

  @override
  String get privacyCardTrustTitle => '强制 SHA256 主机指纹钉扎';

  @override
  String get privacyCardTrustBody =>
      '认证前强制核验远端主机密钥指纹；指纹缺失或不匹配时会立即中止连接，不发送登录凭据。';

  @override
  String get privacyCardLocalTitle => '聊天历史仅存本机';

  @override
  String get privacyCardLocalBody =>
      '对话内容与草稿仅保存在设备私有的应用支持目录中，采用原子写入并保护损坏存档，不主动上传或云同步。';

  @override
  String get privacyCardRenderTitle => '安全回复渲染与默认拒权';

  @override
  String get privacyCardRenderBody =>
      'Markdown 回复屏蔽远程图片拉取以防追踪，点击外链不会自动打开外部浏览器；远端 Agent 权限请求默认拒绝。';

  @override
  String get modelSheetTitle => '模型与思考强度';

  @override
  String get modelSectionTitle => '选择模型';

  @override
  String get reasoningEffortSectionTitle => '思考深度（Effort）';

  @override
  String get permissionModeSectionTitle => '权限模式';

  @override
  String get saveAsBackendDefault => '设为该后端的新对话默认';

  @override
  String get noDynamicModelsHint => '连接后将自动读取该后端支持的模型列表，或直接使用其默认模型。';

  @override
  String get effortNotSupportedHint => '当前后端或所选模型暂未暴露可调思考深度。';

  @override
  String get modelChipDefault => '模型';

  @override
  String get plusPanelTitle => '添加附件或操作';

  @override
  String get attachPhotos => '相册图片';

  @override
  String get attachCamera => '拍照';

  @override
  String get attachFile => '本地文件';

  @override
  String get fullscreenDraftTitle => '编辑消息';

  @override
  String get doneAction => '完成';

  @override
  String get attachmentLimitReached => '单条消息最多添加 9 个附件。';

  @override
  String get uploadingAttachments => '正在处理并上传附件…';

  @override
  String get sendModeTitle => 'Agent 正在回复中';

  @override
  String get sendModeQueue => '加入队列（本轮后发送）';

  @override
  String get sendModeInterrupt => '停止当前回复并立即发送';

  @override
  String queuedCountLabel(int count) {
    return '待发送 $count 条';
  }

  @override
  String get quoteAction => '引用';

  @override
  String get regenerateAction => '重新回答';

  @override
  String get thinkingLabel => '思考过程';

  @override
  String turnProcessSummary(int steps) {
    return '共 $steps 个步骤';
  }

  @override
  String toolGroupSummary(int count) {
    return '$count 次工具调用';
  }

  @override
  String get permissionCardTitle => '需要你的权限确认';

  @override
  String get permissionDeny => '拒绝';

  @override
  String get permissionAllowOnce => '允许本次';

  @override
  String get permissionAllowForChat => '本对话自动允许';

  @override
  String get permissionAllowForChatConfirmTitle => '开启本对话自动允许？';

  @override
  String get permissionAllowForChatConfirmBody =>
      '开启后，当前对话中后续的工具权限请求将自动放行，直到你手动关闭。';

  @override
  String get permissionAutoBanner => '当前对话已开启自动允许工具权限';

  @override
  String get permissionAutoDisable => '关闭';

  @override
  String get planReviewTitle => '执行计划待确认';

  @override
  String get planApproveAction => '同意计划';

  @override
  String get planDismissAction => '收起';

  @override
  String changesSummaryTitle(int count) {
    return '变更文件（$count）';
  }

  @override
  String get viewDiffAction => '查看 Diff';

  @override
  String get diffViewerTitle => '代码变更';

  @override
  String get copyPatchAction => '复制补丁';

  @override
  String get settingsEntryPermissionPolicy => '工具权限策略';

  @override
  String get permissionPolicyAsk => '每次询问（推荐）';

  @override
  String get permissionPolicyAskDesc => '远端 Agent 请求敏感操作时，在聊天中弹出审批卡片由你决定。';

  @override
  String get permissionPolicyStrictDeny => '严格只读（自动拒绝）';

  @override
  String get permissionPolicyStrictDenyDesc =>
      '不弹窗提示，自动拒绝远端 Agent 发来的全部工具权限请求。';

  @override
  String get permissionPolicyPageHint =>
      '用于设置新会话的默认权限策略；在对话过程中你仍可按单次或当前对话灵活调整。';

  @override
  String get tofuConnectAction => '直接连接（首次核验指纹）';

  @override
  String get tofuDialogTitle => '信任此 SSH 主机？';

  @override
  String get tofuDialogBody => '首次连接该主机。请核对下方 SHA256 指纹与你的电脑一致后再信任：';

  @override
  String get tofuTrustAndContinue => '信任并连接';

  @override
  String get stageFileUpload => '附件处理或上传失败，请重试。';

  @override
  String get slashCommandsHeader => '快捷命令';

  @override
  String get workspaceFilesHeader => '工作区文件';

  @override
  String get slashNewDesc => '开启一条新对话';

  @override
  String get slashModelDesc => '切换模型与思考深度';

  @override
  String get slashModeDesc => '切换权限模式或计划模式';

  @override
  String get slashClearDesc => '清空当前输入草稿';

  @override
  String get selectRemoteDirectory => '选择远端目录';

  @override
  String get toggleHiddenFiles => '显示/隐藏隐藏文件';

  @override
  String get parentDirectory => '上级目录';

  @override
  String get emptySubdirectories => '没有子目录';

  @override
  String get useThisDirectory => '使用当前目录';

  @override
  String get workspacesTitle => '工作区';

  @override
  String get addWorkspaceAction => '添加工作区';

  @override
  String get connectHostFirstForWorkspaces => '请先连接一台 SSH 主机，再浏览和管理工作区。';

  @override
  String get searchWorkspacesHint => '搜索工作区…';

  @override
  String get noWorkspacesYet => '暂未添加工作区';

  @override
  String get renameWorkspaceAction => '重命名工作区';

  @override
  String get browseFilesAction => '浏览文件';

  @override
  String get pinAction => '置顶';

  @override
  String get unpinAction => '取消置顶';

  @override
  String get removeAction => '移除';

  @override
  String get workspaceFilesTitle => '工作区文件';

  @override
  String get workspaceFilesShort => '文件';

  @override
  String get searchWorkspaceFilesHint => '按文件名搜索…';

  @override
  String get searchResultsLabel => '搜索结果';

  @override
  String get emptyDirectory => '空目录';

  @override
  String get mentionInChatAction => '在对话中引用';

  @override
  String get shareAction => '分享';

  @override
  String get filePreviewTruncatedNotice => '文件较大，预览仅展示前 512 KB。';

  @override
  String get refreshAction => '刷新';

  @override
  String get switchHostTitle => '切换主机';

  @override
  String get noSavedHostsYet => '暂无已保存的 SSH 主机';

  @override
  String get renameHostAction => '重命名主机';

  @override
  String get terminalTitle => '终端';

  @override
  String get pasteAction => '粘贴';

  @override
  String get copySelectionAction => '复制选中';

  @override
  String get clearAction => '清屏';

  @override
  String get fontSizeIncrease => '放大字号';

  @override
  String get fontSizeDecrease => '缩小字号';

  @override
  String get terminalPreferTmux => '优先用 tmux 保持会话';

  @override
  String get newTerminalTabAction => '新建标签页';

  @override
  String get searchChatsAndMessagesHint => '搜索对话标题与消息内容…';

  @override
  String get showArchivedLabel => '包含已归档';

  @override
  String get noMatchingChats => '没有匹配的对话';

  @override
  String get restoreAction => '恢复';

  @override
  String get conversationDetailsTitle => '对话详情';

  @override
  String get renameChatAction => '重命名对话';

  @override
  String get noActiveConversation => '请先打开一条对话查看详情。';

  @override
  String get turnsCountLabel => '轮次';

  @override
  String get toolCallsCountLabel => '工具调用';

  @override
  String get changedFilesCountLabel => '变更文件';

  @override
  String get elapsedTimeLabel => '耗时';

  @override
  String get exportConversationAction => '本地导出与分享';

  @override
  String get sessionContextHeader => '会话上下文';

  @override
  String get hostLabel => '主机';

  @override
  String get workspaceLabel => '工作区';

  @override
  String get backendLabel => '后端';

  @override
  String get exportAndShareTitle => '本地脱敏导出与分享';

  @override
  String get exportRedactionNotice =>
      '导出时自动遮罩 API Key、Token、私钥及本机主目录用户名，不经过任何云端。';

  @override
  String get exportScopeSingle => '仅此条回复';

  @override
  String get exportScopeConversation => '整段对话';

  @override
  String get includeThinkingLabel => '包含思考过程';

  @override
  String get includeToolsLabel => '包含工具调用摘要';

  @override
  String get filterAll => '全部';

  @override
  String get filterRunning => '运行中';

  @override
  String get filterNeedsApproval => '待审批';

  @override
  String get filterPinned => '已置顶';

  @override
  String get newFolderAction => '新建文件夹';

  @override
  String get folderNameHint => '文件夹名称';

  @override
  String get moveToFolderAction => '移到文件夹';

  @override
  String get noFolderOption => '不分组';

  @override
  String get archiveAction => '归档';

  @override
  String get archivedUndoNotice => '对话已归档';

  @override
  String get undoAction => '撤销';

  @override
  String get selectMultipleAction => '多选';

  @override
  String selectedCountLabel(int count) {
    return '已选 $count 项';
  }

  @override
  String get editAndResendAction => '编辑并重发';

  @override
  String get forkFromHereAction => '从此处分叉';

  @override
  String get wrapCodeLabel => '换行';

  @override
  String get settingsEntryShortcutsNotifications => '键盘与通知';

  @override
  String get hardwareKeyboardSection => '外接键盘';

  @override
  String get hardwareEnterSendsTitle => '按 Enter 直接发送';

  @override
  String get hardwareEnterSendsDesc =>
      '开启后 Enter 发送、Shift+Enter 换行；关闭时默认 Ctrl/Cmd+Enter 发送。';

  @override
  String get hardwareDoubleEscHint => '生成过程中 500ms 内连按两次 Esc 可停止当前回合。';

  @override
  String get notificationsSection => '后台本地通知';

  @override
  String get turnNotificationsTitle => '回合完成或待审批时提醒';

  @override
  String get turnNotificationsDesc => 'App 切到后台运行长任务时，完成后或等待工具审批时发送脱敏本地通知。';

  @override
  String get turnCompletedNotificationTitle => 'Agent 回复已完成';

  @override
  String get approvalNeededNotificationTitle => 'Agent 等待工具权限审批';

  @override
  String get stagePrivateKeyInvalid => 'SSH 私钥格式或口令无效，请检查后重试。';

  @override
  String get hostDisplayNameOptional => '主机备注名（可选）';

  @override
  String get authMethodLabel => '认证方式';

  @override
  String get authMethodPassword => '密码';

  @override
  String get authMethodPrivateKey => 'SSH 私钥';

  @override
  String get privateKeyPemLabel => 'SSH 私钥内容（PEM / OpenSSH）';

  @override
  String get importKeyFileAction => '从文件导入私钥';

  @override
  String get keyPassphraseOptionalLabel => '私钥口令（可选）';

  @override
  String get rememberCredentialsTitle => '在本机安全记住凭据';

  @override
  String get rememberCredentialsDesc => '使用系统钥匙串/密钥库加密保存密码或私钥，重启免重输。';

  @override
  String get autoReconnectLastHostTitle => '启动时自动重连上次主机';

  @override
  String get autoReconnectLastHostDesc => '已保存凭据时，打开 App 自动连回上次使用的主机。';

  @override
  String get advancedHostEnvTitle => '默认工作目录、PATH 与环境变量';

  @override
  String get defaultWorkingDirOptional => '默认工作目录（可选）';

  @override
  String get extraPathOptionalLabel => '额外 PATH 前缀（可选）';

  @override
  String get envVarsLabel => '环境变量（每行一条 KEY=VALUE）';

  @override
  String get linkStepTcp => 'TCP 建连';

  @override
  String get linkStepFingerprint => '主机指纹校验';

  @override
  String get linkStepAuth => 'SSH 身份认证';

  @override
  String get linkStepDiscovery => '探测远端 Agent';

  @override
  String get networkDetailsTitle => '连接与网络详情';

  @override
  String get connectionStatusLabel => '当前状态';

  @override
  String get latencyLabel => '网络延迟';

  @override
  String get freshConnectionLabel => '新建连接';

  @override
  String get measureLatencyAction => '测量延迟';

  @override
  String get customAgentsTitle => '自定义 Agent';

  @override
  String customAgentsCountSubtitle(int count) {
    return '当前主机已配置 $count 个自定义 CLI';
  }

  @override
  String get addCustomAgentAction => '添加自定义 Agent';

  @override
  String get editCustomAgentTitle => '编辑自定义 Agent';

  @override
  String get noCustomAgentsYet => '当前主机尚未添加自定义 Agent CLI。';

  @override
  String get agentDisplayNameLabel => '显示名称';

  @override
  String get commandLineLabel => '启动命令行';

  @override
  String get saveAction => '保存';

  @override
  String get savedNotice => '已保存';

  @override
  String get configureAgentTooltip => '配置此 Agent';

  @override
  String get defaultModelPolicySection => '新对话默认值策略';

  @override
  String get policyFollowLast => '沿用上次选择';

  @override
  String get policyPinnedDefault => '固定默认值';

  @override
  String get policyFollowLastDesc => '在聊天中切换模型或思考深度时，自动更新为后续新对话默认。';

  @override
  String get policyPinnedDefaultDesc => '聊天中的切换仅对本对话临时生效，不会覆盖此处固定的默认值。';

  @override
  String get instructionsAndOverridesSection => '指令文件与启动覆盖';

  @override
  String get instructionFilesTitle => '指令文件（AGENTS.md）';

  @override
  String get instructionFileEmptyHint => '文件尚不存在或为空，输入内容后点保存即可写入远端工作区。';

  @override
  String get instructionFileSaved => '指令文件已保存到远端主机';

  @override
  String get instructionFileSaveFailed => '保存指令文件失败';

  @override
  String get extraCliArgsLabel => '附加启动参数（可选）';

  @override
  String get handoffTitle => '换个 Agent 接着做';

  @override
  String get handoffSubtitle => '选择同一主机上的另一个 Agent，带走当前上下文无缝续聊。';

  @override
  String get handoffNoOtherAgents => '当前主机暂无其他可用的 Agent 后端。';

  @override
  String get handoffBriefLabel => '交接摘要（可编辑）';

  @override
  String get handoffStartAction => '在所选 Agent 中继续';

  @override
  String get usageSheetTitle => '上下文与 Token 用量';

  @override
  String get usageUnavailableHint => '当前后端暂未上报本轮 Token 用量信息。';

  @override
  String get contextWindowLabel => '上下文窗口';

  @override
  String get inputTokensLabel => '输入';

  @override
  String get outputTokensLabel => '输出';

  @override
  String get cachedTokensLabel => '缓存';

  @override
  String get compactContextAction => '压缩上下文（/compact）';

  @override
  String get slashHandoffDesc => '把当前对话交接给另一个 Agent 继续';

  @override
  String get slashCompactDesc => '让 Agent 汇总并压缩当前上下文';

  @override
  String get copyFullOutputAction => '复制完整输出';

  @override
  String get stepArgsHeader => '调用参数';

  @override
  String get stepOutputHeader => '执行输出';

  @override
  String get outputTruncatedNotice => '展示上限 60K（复制可获取全文）';

  @override
  String get stepNoOutput => '该步骤暂无文本输出。';

  @override
  String get agentQuestionTitle => 'Agent 需要你的回复';

  @override
  String get otherAnswerAction => '其他回答…';

  @override
  String get typeAnswerHint => '输入你的回答…';

  @override
  String get submitAnswerAction => '提交回答';

  @override
  String get answeredReceiptPrefix => '已回答';

  @override
  String get composerAnswerPendingHint => '直接发送文字将回答当前待答问题';

  @override
  String get retryTurnAction => '重试';

  @override
  String get continueTurnAction => '继续';

  @override
  String get starterRepoOverview => '帮我梳理当前仓库的整体架构';

  @override
  String get starterGitChanges => '查看并审查最近的 git 代码改动';

  @override
  String get starterRunTests => '运行测试并定位潜在问题';

  @override
  String get previewCodeAction => '预览';

  @override
  String get askAgentFixPreview => '让 Agent 调整';

  @override
  String get commandRulesTitle => '命令保护规则与审计';

  @override
  String get rulesTabLabel => '保护规则';

  @override
  String get auditLogTabLabel => '审计日志';

  @override
  String get addCommandRuleAction => '添加命令规则';

  @override
  String get commandPatternLabel => '正则或关键词匹配';

  @override
  String get ruleDescriptionLabel => '规则说明（可选）';

  @override
  String get ruleActionAllow => '放行';

  @override
  String get ruleActionAsk => '询问';

  @override
  String get ruleActionDeny => '拒绝';

  @override
  String get autoAllowReadOnlyTitle => '自动放行安全只读命令';

  @override
  String get autoAllowReadOnlyDesc =>
      '自动放行单条只读命令（如 git status、ls、rg、cat 等），加速日常查询。';

  @override
  String get builtInGuardrailsSection => '内置高危命令硬保护（不可绕过）';

  @override
  String get customRulesSection => '自定义规则';

  @override
  String get auditLogEmpty => '暂无工具审批审计记录。';

  @override
  String get generateEd25519KeyAction => '本机生成 Ed25519 密钥';

  @override
  String get generatedPublicKeyTitle => '已生成 Ed25519 密钥对';

  @override
  String get generatedPublicKeyHint => '私钥已自动填入表单。请在目标电脑运行下方命令添加公钥授权：';

  @override
  String get remoteSessionsTitle => '电脑历史会话接管';

  @override
  String get noRemoteSessionsFound => '该主机上暂未扫描到近期 Codex 或 Claude Code 会话。';

  @override
  String get takeOverSessionAction => '接管续聊';

  @override
  String get taskTimelineTitle => '任务进度';

  @override
  String get inChatSearchHint => '在当前对话中查找…';

  @override
  String get gitWorkspaceTitle => '工作区 Git';

  @override
  String get notAGitRepository => '当前工作区目录不是 Git 仓库。';

  @override
  String get askAgentReviewCommit => '审查并提交';

  @override
  String get workingTreeClean => '工作区干净，暂无未提交改动。';

  @override
  String get subagentsTitle => '子代理';

  @override
  String get noSubagentsActive => '当前对话未派生子代理。';

  @override
  String get agentInventoryTitle => 'MCP、技能与 CLI 版本';

  @override
  String get cliVersionsSection => '已检测 CLI 版本';

  @override
  String get mcpServersSection => 'MCP 服务器';

  @override
  String get skillsAndCommandsSection => '技能与工作流指令';

  @override
  String get noneDetectedLabel => '未检测到';

  @override
  String get encryptedBackupTitle => '加密备份与跨设备迁移';

  @override
  String get encryptedBackupDesc =>
      '使用 PBKDF2 + AES-256-GCM 导出或恢复主机与对话归档（.acfbak），不含明文密钥。';

  @override
  String get backupPassphraseLabel => '备份口令（至少 6 位）';

  @override
  String get backupPassphraseMinHint => '请输入至少 6 位备份口令。';

  @override
  String get exportEncryptedAction => '导出加密备份';

  @override
  String get importEncryptedAction => '导入恢复';

  @override
  String get backupExportSuccess => '加密备份已生成并可分享保存。';

  @override
  String backupImportSuccess(int count) {
    return '已成功从加密备份恢复 $count 条对话。';
  }

  @override
  String get backupImportFailed => '解密或校验失败，请确认口令和备份文件。';

  @override
  String get modelChannelsTitle => '模型渠道与直连网关';

  @override
  String get addModelChannelAction => '添加渠道';

  @override
  String get noModelChannelsYet => '暂未配置免 SSH 直连的 HTTP/WS 模型渠道。';

  @override
  String get channelNameLabel => '渠道名称';

  @override
  String get fetchModelsAction => '拉取模型列表';

  @override
  String get channelModelsCsvLabel => '模型 ID（英文逗号分隔）';

  @override
  String get autoResumeBannerText => '上一轮因断线中断，是否直接续接继续执行？';

  @override
  String get alternateEndpointsHint => '备用地址（可选，每行 host:port，如局域网/Tailscale）';

  @override
  String get greetingMorning => '早上好';

  @override
  String get greetingNoon => '中午好';

  @override
  String get greetingAfternoon => '下午好';

  @override
  String get greetingEvening => '晚上好';

  @override
  String get greetingNight => '夜深了';

  @override
  String get heroSubtitle => '今天想做点什么？';

  @override
  String get chatModeStandard => '标准模式';

  @override
  String get chatModePlan => '计划模式';

  @override
  String get chatModeAsk => '仅提问';

  @override
  String get chatPermissionSheetTitle => '这次对话的权限';

  @override
  String get permReadOnlyTitle => '仅可查看';

  @override
  String get permReadOnlyDesc => '只看文件，不做修改';

  @override
  String get permWorkspaceTitle => '工作区内修改';

  @override
  String get permWorkspaceDesc => '可改工作区内的文件，越界先问你';

  @override
  String get permFullAccessTitle => '完全权限';

  @override
  String get permFullAccessDesc => '不再确认，直接执行';

  @override
  String get defaultBadgeLabel => '默认';

  @override
  String get fullAccessConfirmTitle => '开启完全权限？';

  @override
  String get fullAccessConfirmBody =>
      '本次对话中的工具命令将自动执行；高危破坏性命令护栏（如 rm -rf /）仍会强制拦截。';

  @override
  String get starterWorkspaceTitle => '看看工作区';

  @override
  String get starterWorkspaceSubtitle => '列出文件和项目';

  @override
  String get starterScriptTitle => '写个小脚本';

  @override
  String get starterScriptSubtitle => '统计词频并跑一次';

  @override
  String get starterProjectTitle => '新建项目';

  @override
  String get starterProjectSubtitle => 'Node.js 带测试';

  @override
  String get starterGitTitle => '讲讲 Git';

  @override
  String get starterGitSubtitle => 'rebase 和 merge';

  @override
  String get tipPasteImage => '输入法里的截图和贴图，可以直接贴进输入框';

  @override
  String get tipSwipeQuickPanel => '在对话中从右向左滑，可随时呼出右侧快捷入口';

  @override
  String get tipConcurrentChats => '支持多对话并行运行：无需等当前回复结束即可新建或切换对话';

  @override
  String get tipSlashCommands => '输入 / 呼出斜杠命令，输入 @ 引用远端工作区文件';

  @override
  String composerMessageAgentHint(String agent) {
    return '给 $agent 发消息…';
  }

  @override
  String get headerNewChatTitle => '新对话';

  @override
  String headerConnectedLine(String host) {
    return '已连接 · $host · SSH';
  }

  @override
  String get headerDisconnectedLine => '未连接';

  @override
  String get interfaceSettingsTitle => '界面';

  @override
  String get interfaceSettingsSubtitle => '声音触感、左滑入口、表格底色与交互显示';

  @override
  String get feelSectionTitle => '声音与触感';

  @override
  String get feelHapticsTitle => '触感反馈';

  @override
  String get feelHapticsDesc => '点按和切换时轻震；完成、等你确认、提问、出错各有自己的节奏';

  @override
  String get feelStreamHapticsTitle => '回复输出时轻震';

  @override
  String get feelStreamHapticsDesc => '回复出来时跟着轻震：文字很轻，新段落稍重，代码更脆，工具开始和返回各一下';

  @override
  String get feelSoundsTitle => '界面音效';

  @override
  String get feelSoundsDesc => '发送、回复完成或停下、等你确认、提问、出错、拨开关和语音切换时的提示音；静音模式下不响';

  @override
  String get feelLaunchSoundTitle => '启动音';

  @override
  String get feelLaunchSoundDesc => '打开 App 时，启动画面配一段短音';

  @override
  String get quickPanelSectionTitle => '左滑快捷入口';

  @override
  String get quickPanelSwipeTitle => '左滑打开';

  @override
  String get quickPanelSwipeDesc => '在对话里从右向左滑。代码块、表格这些能横向滚动的内容不受影响。';

  @override
  String get quickPanelVisibleItemsTitle => '显示的入口';

  @override
  String get quickPanelTitle => '快捷入口';

  @override
  String get quickPanelEmptyHint => '未选择';

  @override
  String get quickItemInspector => '对话详情';

  @override
  String get quickItemGit => '工作区 Git';

  @override
  String get quickItemFiles => '工作区文件';

  @override
  String get quickItemTerminal => '远端终端';

  @override
  String get quickItemInventory => '插件与 MCP';

  @override
  String get quickItemRemoteSessions => '远端会话';

  @override
  String get quickItemSettings => '设置';

  @override
  String get tableTintSectionTitle => '表格底色';

  @override
  String get tableTintFollowTitle => '跟随主题';

  @override
  String get tableTintFollowDesc => '表头浅底，表身跟随正文';

  @override
  String get tableTintFillTitle => '淡底整表';

  @override
  String get tableTintFillDesc => '隔行淡一档，长表格更好扫读';

  @override
  String get tableTintNoneTitle => '无底色';

  @override
  String get tableTintNoneDesc => '只剩网格线，最轻';

  @override
  String get chatDisplaySectionTitle => '对话与步骤显示';

  @override
  String get showCodeWorkViewTitle => '显示代码工作视图';

  @override
  String get stepDisplayModeTitle => '工作步骤展示';

  @override
  String get stepModeCompact => '简洁';

  @override
  String get stepModeSummary => '摘要';

  @override
  String get stepModeDetailed => '详细';

  @override
  String get stepCollapseTimingTitle => '工作步骤收起时机';

  @override
  String get stepCollapseAfterTurn => '回答结束后';

  @override
  String get stepCollapseOnNextMsg => '有新消息时';

  @override
  String get collapsedReplyScopeTitle => '收起后显示的回复';

  @override
  String get collapsedReplyAll => '全部回复';

  @override
  String get collapsedReplyFinalOnly => '仅最终回答';

  @override
  String get telemetryDetailTitle => '性能与用量';

  @override
  String get telemetryCompact => '简洁';

  @override
  String get telemetryDetailed => '详细';

  @override
  String get chatSendingSectionTitle => '发送与交互';

  @override
  String get busySendModeTitle => 'AI 工作时发送';

  @override
  String get busySendModeDesc => 'Agent 对话也按这项';

  @override
  String get busySendQueue => '排队发送';

  @override
  String get busySendSteer => '插话发送';

  @override
  String get linkOpenModeTitle => '链接打开方式';

  @override
  String get linkOpenInApp => '应用内侧栏';

  @override
  String get linkOpenExternal => '默认浏览器';

  @override
  String get maxConcurrentUploadsTitle => '同时上传的文件数';

  @override
  String concurrentUploadsValue(int count) {
    return '$count 个';
  }

  @override
  String get systemPermissionsTitle => '系统权限';

  @override
  String get systemPermissionsSubtitle => '各项功能用到的系统权限';

  @override
  String get permGroupAlerts => '回复提醒';

  @override
  String get permAllowNotifications => '允许通知';

  @override
  String get permGroupVoice => '语音输入';

  @override
  String get permAllowMicrophone => '允许使用麦克风';

  @override
  String get permStatusEnabled => '已开启';

  @override
  String get permStatusDisabled => '未开启';

  @override
  String get openLinkExternalAction => '在浏览器打开';

  @override
  String get credentialSavedTag => '已保存凭据';

  @override
  String get credentialNotSavedTag => '未保存凭据';

  @override
  String get quickReconnectTooltip => '一键重连';

  @override
  String get cloneHostTooltip => '复制主机配置';

  @override
  String get hostClonedNotice => '已复制主机配置到表单，修改后即可连接。';

  @override
  String get cloneAndCreateAgentTooltip => '复制并创建 Agent';

  @override
  String get cloneAndCreateAgentTitle => '复制并创建 Agent';

  @override
  String get quickAddAgentOnHostAction => '在此主机快速添加其他 Agent';

  @override
  String get saveAndConnectAction => '保存并立即连接';

  @override
  String get copySuffixLabel => '副本';

  @override
  String get allHostsFilter => '全部主机';

  @override
  String get addNewHostTitle => '新增主机';

  @override
  String editingHostTitle(String host) {
    return '编辑主机：$host';
  }

  @override
  String get cloningHostTitle => '复制并新建主机';

  @override
  String get saveHostOnlyAction => '仅保存主机配置';

  @override
  String get hostSavedNotice => '已保存主机配置。';

  @override
  String get reuseSameHostCredsTitle => '沿用原主机凭据';

  @override
  String get reuseSameHostCredsDesc => '仅在地址、端口、用户名与指纹完全一致时生效。';

  @override
  String get hostStatusOnline => '在线';

  @override
  String get hostStatusReconnecting => '重连中';

  @override
  String get hostStatusError => '连接异常';

  @override
  String get hostStatusOffline => '未连接';

  @override
  String get currentHostBadge => '当前';

  @override
  String connectedHostsCount(int count) {
    return '已连接 $count 台';
  }

  @override
  String autoReconnectingBanner(String host, int attempt, int max) {
    return '正在自动重连 $host（第 $attempt/$max 次）…';
  }

  @override
  String autoReconnectFailedBanner(int max, String reason) {
    return '自动重连失败（已尝试 $max 次）：$reason';
  }

  @override
  String headerReconnectingLine(int attempt, int max, String host) {
    return '自动重连中 ($attempt/$max) · $host';
  }

  @override
  String headerReconnectFailedLine(String host) {
    return '重连失败 · $host';
  }

  @override
  String headerOfflineHostLine(String host) {
    return '未连接 · $host';
  }

  @override
  String get retryReconnectAction => '重试';

  @override
  String get hostSettingsAction => '主机配置';

  @override
  String get channelHttpsRequired => '请输入不含凭据、查询或片段的 HTTPS API 地址。';

  @override
  String get channelSecureStorageError => '无法安全保存 API 密钥，未添加此渠道。';
}
