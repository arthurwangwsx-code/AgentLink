import 'package:adaptive_ui/gallery.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/theme_controller.dart';

class AppearancePage extends StatelessWidget {
  final ThemeController themeController;

  const AppearancePage({super.key, required this.themeController});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final t = themeController;
        final zh = l10n.localeName.startsWith('zh');
        String tr(String a, String b) => zh ? a : b;
        final current = themeController.selectionCode;
        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.settingsEntryAppearance),
            actions: [
              if (kDebugMode)
                IconButton(
                  tooltip: 'Component gallery',
                  icon: const PlatformIcon(Icons.widgets_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (ctx) => Scaffold(
                        body: Stack(
                          children: [
                            const Gallery(),
                            SafeArea(
                              child: BackButton(
                                onPressed: () => Navigator.pop(ctx),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                SettingsSectionGroup(
                  title: tr('显示模式', 'Mode'),
                  children: [
                    SettingsRadioRow(
                      key: const Key('themeOption_system'),
                      title: l10n.themeSystem,
                      selected: current == 'system',
                      onTap: () => themeController.setThemeCode('system'),
                    ),
                    SettingsRadioRow(
                      key: const Key('themeOption_light'),
                      title: l10n.themeLight,
                      selected: current == 'light',
                      onTap: () => themeController.setThemeCode('light'),
                    ),
                    SettingsRadioRow(
                      key: const Key('themeOption_dark'),
                      title: l10n.themeDark,
                      selected: current == 'dark',
                      onTap: () => themeController.setThemeCode('dark'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SettingsSectionGroup(
                  title: tr('主题色', 'Accent'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                child: Text(
                                  tr('你好，帮我检查一下', 'Check this for me'),
                                  style: TextStyle(
                                    color: colors.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          AccentPicker(
                            value: t.dynamicColor ? null : t.seed,
                            onChanged: (v) => t.update(color: v),
                            labels: zh
                                ? const [
                                    '经典蓝',
                                    '极光紫',
                                    '翡翠绿',
                                    '活力橙',
                                    '玫瑰粉',
                                    '海洋青',
                                    '石墨灰',
                                    '黑白',
                                  ]
                                : const [
                                    'Blue',
                                    'Purple',
                                    'Emerald',
                                    'Orange',
                                    'Rose',
                                    'Teal',
                                    'Graphite',
                                    'Mono',
                                  ],
                          ),
                        ],
                      ),
                    ),
                    if (t.systemSeed != null)
                      SwitchListTile.adaptive(
                        title: Text(tr('系统动态色', 'System accent')),
                        value: t.dynamicColor,
                        onChanged: (v) => t.update(dynamicSeed: v),
                      ),
                    ListTile(
                      leading: PlatformIcon(
                        Icons.palette_outlined,
                        color: colors.primary,
                      ),
                      title: Text(tr('自定义颜色', 'Custom color')),
                      trailing: Text(
                        '#${t.seed.toRadixString(16).substring(2).toUpperCase()}',
                      ),
                      onTap: () async {
                        final v = await pickHex(
                          context,
                          t.seed,
                          tr('自定义颜色', 'Custom color'),
                        );
                        if (v != null) t.update(color: v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SettingsSectionGroup(
                  title: tr('材质与辅助显示', 'Surface and accessibility'),
                  children: [
                    ListTile(
                      title: Text(tr('界面材质', 'Surface')),
                      trailing: DropdownButton<SurfaceStyle>(
                        value: t.style,
                        underline: const SizedBox(),
                        items: [
                          for (final v in SurfaceStyle.values)
                            DropdownMenuItem(
                              value: v,
                              child: Text(
                                [
                                  tr('跟随平台', 'Platform'),
                                  tr('通透', 'Glass'),
                                  tr('纯色', 'Solid'),
                                ][v.index],
                              ),
                            ),
                        ],
                        onChanged: (v) => t.update(surface: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      title: Text(tr('减少透明度', 'Reduce transparency')),
                      value: t.reduceTransparency,
                      onChanged: (v) => t.update(opaque: v),
                    ),
                    SwitchListTile.adaptive(
                      title: Text(tr('增强对比度', 'High contrast')),
                      value: t.contrast,
                      onChanged: (v) => t.update(high: v),
                    ),
                    SwitchListTile.adaptive(
                      title: Text(tr('减少动态效果', 'Reduce motion')),
                      value: t.reduceMotion,
                      onChanged: (v) => t.update(motion: v),
                    ),
                  ],
                ),
                AdaptiveAction(
                  label: tr('恢复默认外观', 'Reset appearance'),
                  onPressed: t.reset,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
