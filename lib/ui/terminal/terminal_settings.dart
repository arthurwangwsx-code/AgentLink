part of 'terminal_page.dart';

extension _Preferences on _TerminalPageState {
  String _pref(String name, [String fallback = 'auto']) =>
      prefs.store?.getString('terminal.nav.$name') ?? fallback;
  TerminalTheme _palette(Brightness brightness) => switch (_pref('theme')) {
    'dark' => TerminalPalette.dark,
    'light' => TerminalPalette.light,
    'black' => TerminalPalette.blackTheme,
    'green' => TerminalPalette.greenTheme,
    'system' => TerminalPalette.forBrightness(Theme.of(context).brightness),
    _ => TerminalPalette.forBrightness(brightness),
  };
  Future<void> _settings({bool quick = false}) async {
    _focusNode.unfocus();
    Widget content(BuildContext c) => StatefulBuilder(
      builder: (c, refresh) {
        void update() {
          changed();
          if (c.mounted) refresh(() {});
        }

        Widget choice(
          String title,
          String name,
          Map<String, String> values, {
          String initial = 'auto',
          void Function(String)? save,
        }) {
          return ListTile(
            title: Text(title),
            trailing: DropdownButton<String>(
              value: save == null ? _pref(name, initial) : initial,
              items: [
                for (final v in values.entries)
                  DropdownMenuItem(value: v.key, child: Text(v.value)),
              ],
              onChanged: (v) {
                if (v == null) return;
                if (save != null) {
                  save(v);
                  prefs.save();
                } else {
                  prefs.store?.setString('terminal.nav.$name', v);
                }
                update();
              },
            ),
          );
        }

        Widget flag(String name, String title) => SwitchListTile(
          title: Text(title),
          value: _pref(name) != 'off',
          onChanged: (v) {
            prefs.store?.setString('terminal.nav.$name', v ? 'on' : 'off');
            update();
          },
        );
        return ListView(
          shrinkWrap: quick,
          children: [
            ListTile(
              title: Text(tr('字号', 'Font size')),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: () {
                      ctrl.setFontSize(ctrl.fontSize - 1);
                      update();
                    },
                    icon: const Icon(Icons.remove),
                  ),
                  Text(ctrl.fontSize.toString()),
                  IconButton(
                    onPressed: () {
                      ctrl.setFontSize(ctrl.fontSize + 1);
                      update();
                    },
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            choice(
              tr('布局', 'Layout'),
              'layout',
              {
                '极简': tr('极简', 'Minimal'),
                '标准': tr('标准', 'Standard'),
                '专业': tr('专业', 'Pro'),
              },
              initial: prefs.layout,
              save: (v) => prefs.layout = v,
            ),
            choice(tr('主题', 'Theme'), 'theme', {
              'auto': tr('沿用主机', 'Host'),
              'system': tr('跟随应用', 'App'),
              'dark': tr('深色', 'Dark'),
              'light': tr('浅色', 'Light'),
              'black': tr('纯黑', 'Black'),
              'green': tr('经典绿', 'Green'),
            }),
            choice(
              tr('触感', 'Haptics'),
              'strength',
              {
                '关闭': tr('关闭', 'Off'),
                '轻量': tr('轻量', 'Light'),
                '标准': tr('标准', 'Standard'),
                '增强': tr('增强', 'Strong'),
              },
              initial: prefs.strength,
              save: (v) => prefs.strength = v,
            ),
            if (quick)
              ListTile(
                title: Text(tr('全部设置', 'All settings')),
                onTap: () => Navigator.pop(c, true),
              )
            else ...[
              choice(tr('光标', 'Cursor'), 'cursor', {
                'block': tr('方块', 'Block'),
                'verticalBar': tr('竖线', 'Bar'),
                'underline': tr('下划线', 'Underline'),
              }, initial: 'block'),
              choice(tr('加号操作', 'Plus button'), 'plus', {
                'auto': tr('当前主机新建', 'New shell'),
                'pick': tr('选择主机', 'Choose host'),
                'resume': tr('上一个会话', 'Previous tab'),
              }),
              choice(tr('新建目录', 'Directory'), 'cwd', {
                'auto': tr('工作目录', 'Workspace'),
                'here': tr('当前目录', 'Current'),
              }),
              choice(tr('标签', 'Labels'), 'label', {
                'auto': tr('简短', 'Short'),
                'host': tr('主机名', 'Host'),
                'full': tr('完整', 'Full'),
              }),
              choice(tr('关闭按钮', 'Close icon'), 'close', {
                'auto': tr('隐藏', 'Hidden'),
                'active': tr('当前', 'Active'),
                'all': tr('全部', 'All'),
              }),
              flag('follow', tr('定位当前标签', 'Reveal active tab')),
              flag('resume', tr('进入时自动重连断开的会话', 'Reconnect on entry')),
              flag('paste', tr('多行粘贴前确认', 'Confirm multiline paste')),
              flag('badge', tr('后台输出提示', 'Background activity')),
              SwitchListTile(
                title: const Text('tmux'),
                value: ctrl.preferTmux,
                onChanged: (v) {
                  ctrl.setPreferTmux(v);
                  update();
                },
              ),
              ListTile(
                title: Text(tr('触控、状态栏与操作说明', 'Gestures, status & help')),
                onTap: () async {
                  await Navigator.push(
                    c,
                    MaterialPageRoute<void>(
                      builder: (_) => TouchPreferencesPage(prefs),
                    ),
                  );
                  update();
                },
              ),
              ListTile(
                title: Text(tr('输入、补全与诊断', 'Input, suggestions & diagnostics')),
                onTap: () => Navigator.push(
                  c,
                  MaterialPageRoute<void>(
                    builder: (_) => InputSettings(
                      InputOptions(prefs.store, _hostKey, _inputCounters),
                      changed,
                    ),
                  ),
                ),
              ),
              ListTile(
                title: Text(tr('恢复导航与外观默认值', 'Reset navigation & appearance')),
                onTap: () async {
                  final store = prefs.store;
                  if (store == null) return;
                  for (final k in store.getKeys().where(
                    (k) => k.startsWith('terminal.nav.'),
                  )) {
                    await store.remove(k);
                  }
                  if (!mounted) return;
                  prefs.layout = '标准';
                  prefs.save();
                  ctrl.setFontSize(13);
                  update();
                },
              ),
            ],
          ],
        );
      },
    );
    if (quick) {
      final full = await adaptiveSheet<bool>(
        context: context,
        builder: content,
      );
      if (full == true && mounted) await _settings();
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (c) => Scaffold(
            appBar: AppBar(title: Text(tr('终端设置', 'Terminal settings'))),
            body: SafeArea(child: content(c)),
          ),
        ),
      );
    }
  }
}
