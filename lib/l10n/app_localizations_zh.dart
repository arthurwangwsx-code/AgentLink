// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Agent Chat';

  @override
  String get chatsTab => '聊天';

  @override
  String get settingsTitle => '连接与设置';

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
  String get stageDefault => '连接未完成，请查看连接与设置。';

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
}
