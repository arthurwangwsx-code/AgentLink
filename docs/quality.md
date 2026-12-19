# Quality checks / 质量检查

The public preview has unit and widget tests for SSH identity, backend parsing, session routing, history, encrypted backup and user-interface state. Request tests use fake clients and do not call real providers.

公开预览版对 SSH 主机身份、后端解析、会话路由、历史记录、加密备份和界面状态做单元及组件测试。网络请求使用模拟客户端，不调用真实模型服务。

AgentLink 0.3.9+53 source checks / 应用源码检查： `flutter analyze` · `flutter test` (324 passed). Coverage below is historical. 下表为旧版基线，本次未重测覆盖率。

| Scope / 范围 | Baseline / 基线 |
| --- | --- |
| Automated checks / 自动化测试 | 114 passed / 通过（含覆盖率用全库载入检查） |
| Dart line coverage / Dart 行覆盖率 | 46.86% (7,472 / 15,945) |
| Target / 目标 | ≥80%, not yet met / 尚未达到 |

Only declaration-only files have no executable lines; generated Dart localization stays in scope. Native Swift/Kotlin and physical-device journeys are not represented by the Dart metric. Next priorities: chat/session state, the composer and attachment UI, the conversation view, and reconnection state transitions.

纯声明文件没有可执行行；生成的 Dart 本地化文件仍计入范围。此指标不包含 Swift、Kotlin 和真机流程。优先补齐会话状态、输入与附件、聊天页以及重连状态转换。

See [the release guide](../release/README.md) for reproducible coverage commands. / 复测命令见[发布指南](../release/README.md)。
