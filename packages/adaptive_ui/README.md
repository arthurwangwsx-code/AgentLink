# Adaptive UI

在 Flutter 应用中用 path 引用此包，导入 package:adaptive_ui/adaptive_ui.dart。
通过 UiTokens().theme(Brightness.light, seed: 0xff2b59ff) 和对应 dark 方案配置 MaterialApp。
使用 Theme.of(context).colorScheme 和 textTheme，留白优先使用 UiTokens.gaps，圆角使用 UiTokens.radii。
正文与列表保持实底。AdaptiveSurface 仅包裹固定导航控件。默认无需原生代码，启用 nativeGlass 前需在 iOS 26 注册 adaptive_ui/glass 原生视图，参数为是否深色的布尔值。
选择状态用图标配合颜色。状态语义与品牌色分开，专业内容如 ANSI 保留自身色板。
SettingsSectionGroup、SettingsNavRow、SettingsRadioRow、SettingsInfoRow 用于分组和选择。AccentPicker 的 labels 按 accents 顺序提供八个本地化名称，pickHex 返回不透明 ARGB 或取消。AdaptiveAction 接受空回调表示禁用。
独立示例位于 example/lib/main.dart，可在 Flutter 宿主中运行。示例通过切换平台预览主题，不加载 AgentLink 业务。

弹层用 adaptiveSheet<T>，通过 Navigator.pop(context, value) 返回选择结果。自绘透明弹层自行提供拖动提示。空列表用 AdaptiveEmptyState，可传入 action。滑动操作使用 SwipeActionSurface。成功、提醒和文件图标分别使用 colorScheme.success、caution 和 iconOnSurface，文件图标传入不透明色。

PlatformIcon 支持传入现有 IconData，iOS 根据 UiGlyph.byIcon 调用 adaptive_ui/symbols 的 render 方法，参数为系统名称和像素尺寸，返回 PNG 字节。未注册、符号缺失或非 iOS 环境使用 Flutter 图标。可通过 semanticLabel 提供无障碍名称。相同符号与像素尺寸共享请求，最多缓存 48 项。
