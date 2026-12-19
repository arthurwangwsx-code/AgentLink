# AgentLink

[English](README.md)

AgentLink 是一款 Flutter 客户端，可以在手机上连接自己的 AI 模型，也可以通过 SSH 连接可信电脑，继续使用 Codex 等在电脑上运行的 Agent。

- 配置模型渠道，自主选择发送给模型的上下文和工具权限。
- 连接电脑，使用远程 Agent 会话、终端和文件浏览。
- 对支持持久运行的会话，断线后回到原任务，确认状态后再继续发送。

目前重点验收 iOS。应用内的互动演示无需配置主机或模型密钥。

[快速开始（英文）](docs/getting-started.md) · [本地 AI 与 SSH](docs/local-ai.md) · [架构（英文）](docs/architecture.md) · [文档索引](docs/index.md) · [技术支持](docs/public/support.md) · [隐私政策](docs/public/privacy.md)

[English](README.md) · [本机构建与发布](release/README.md)

## 主要功能

- 在支持持久会话的主机上恢复 Codex 对话，离线阅读已同步的消息。重连后可核实任务最新状态。
- 体验离线演示、平台自适应聊天控件和模型渠道直连。

- 添加、切换 SSH 主机和对话，流式接收回复，自动发现或手动配置 ACP、Codex JSONL 和 Claude Code。具体能力取决于远端 CLI 及其版本。
- 搜索本机历史、阅读 Markdown 和代码块，打开远程工作区浏览器或终端。
- 支持 SSH 密码或私钥。只有主动选择保存，才会将凭据放入系统凭据库。

## 第一次连接

1. 确认手机能访问 SSH 主机，并在主机上安装要使用的 Agent CLI。
2. 在「设置 → 主机」填写地址、用户和端口。从另一条可信渠道核对主机指纹，再进行认证。建议使用单独的低权限 SSH 账号。
3. 测试连接，选择已发现的 Agent，先在无敏感数据的目录里试用。批准 Agent 操作前先查看它要做什么。

Agent 命令在目标主机执行，发给 Agent 的附件也会传到该主机。远端 CLI 可能把提示词和文件发送给其模型服务商。不要把密钥发到聊天或问题反馈里。建议通过私网连接，不要为此开放公网 SSH 中转。

主机和 Agent 的环境变量字段不是密钥库。API Key 应保存在远端主机上，或填入模型渠道专用的密钥字段。模型直连建议使用 HTTPS。无密钥的本地 HTTP 连接可能在网络上暴露提示和回复。请求不跟随重定向。运行工具前请检查当前权限策略。

## 本地开发

准备符合 `pubspec.yaml` Dart 约束的 Flutter、Android SDK 和 JDK；构建 iOS 还需要 macOS 与 Xcode。

```sh
flutter pub get
flutter analyze
flutter test
```

[本机构建与发布说明](release/README.md)包含测试、覆盖率、Android 预览 APK 和未签名 iOS IPA 的操作步骤。

[质量检查](docs/quality.md)记录当前基线和待补场景。源码公开可读；项目目前未授予通用开源许可证。
