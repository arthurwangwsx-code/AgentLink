# AgentLink

[English](README.md) · [本机构建与发布](release/README.md)

AgentLink 是 iOS 和 Android 客户端，通过 SSH 连接你管理的电脑或服务器，用聊天界面操作远程 Agent。它不是托管 Agent 服务：先在远端安装并登录对应 CLI。手机可经现有局域网或私网连接；Tailscale 等组网工具不是必需的。

## 主要功能

- 添加、切换 SSH 主机和对话，流式接收回复，自动发现或手动配置 ACP、Codex JSONL 和 Claude Code。具体能力取决于远端 CLI 及其版本。
- 搜索本机历史、阅读 Markdown 和代码块，打开远程工作区浏览器或终端。
- 支持 SSH 密码或私钥。只有主动选择保存，才会将凭据放入系统凭据库。

## 第一次连接

1. 确认手机能访问 SSH 主机，并在主机上安装要使用的 Agent CLI。
2. 在「设置 → 主机」填写地址、用户和端口。从另一条可信渠道核对主机指纹，再进行认证。建议使用单独的低权限 SSH 账号。
3. 测试连接，选择已发现的 Agent，先在无敏感数据的目录里试用。批准 Agent 操作前先查看它要做什么。

Agent 命令在目标主机执行，发给 Agent 的附件也会传到该主机。远端 CLI 可能把提示词和文件发送给其模型服务商。不要把密钥发到聊天或问题反馈里。建议通过私网连接，不要为此开放公网 SSH 中转。

主机和 Agent 的环境变量字段不是密钥库。API Key 应保存在远端主机上，或填入模型渠道专用的密钥字段。直连模型渠道须使用 HTTPS，不跟随重定向。

## 本地开发

准备符合 `pubspec.yaml` Dart 约束的 Flutter、Android SDK 和 JDK；构建 iOS 还需要 macOS 与 Xcode。

```sh
flutter pub get
flutter analyze
flutter test
```

[本机构建与发布说明](release/README.md)包含测试、覆盖率、Android 预览 APK 和未签名 iOS IPA 的操作步骤。

[质量检查](docs/quality.md)记录当前基线和待补场景。源码公开可读；项目目前未授予通用开源许可证。
