import 'input/command_context.dart';

import 'package:flutter/gestures.dart' show PointerScrollEvent;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:xterm/xterm.dart';

import '../../feel/feel_service.dart';

enum TouchMode { read, navigation, arrows, mouse }

class TouchSettings extends ChangeNotifier {
  SharedPreferences? store;
  final FeelService? feel;
  TouchSettings(this.feel);
  String layout = '标准';
  String strength = '标准';
  int step = 24;
  bool doubleEnter = false;
  bool repeat = true;
  bool hideStatus = true;
  bool get showKeys => layout == '专业';
  bool _disposed = false;
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (_disposed) return;
    store = p;
    layout = p.getString('touch.layout') ?? layout;
    strength = p.getString('touch.strength') ?? strength;
    step = p.getInt('touch.step') ?? step;
    doubleEnter = p.getBool('touch.double') ?? false;
    hideStatus = p.getBool('term.hideStatus') ?? true;
    repeat = p.getBool('touch.repeat') ?? true;
    notifyListeners();
  }

  void save() {
    store?.setString('touch.layout', layout);
    store?.setString('touch.strength', strength);
    store?.setInt('touch.step', step);
    store?.setBool('touch.double', doubleEnter);
    store?.setBool('term.hideStatus', hideStatus);
    store?.setBool('touch.repeat', repeat);
    notifyListeners();
  }

  final clock = Stopwatch()..start();
  int last = -100;
  void pulse([HapticKind kind = HapticKind.tick]) {
    if (_disposed || strength == '关闭' || feel == null) return;
    final now = clock.elapsedMilliseconds;
    if (kind == HapticKind.tick && now - last < 65) return;
    last = now;
    feel!.moment(
      strength == '轻量'
          ? HapticKind.tick
          : strength == '增强' && kind == HapticKind.tick
          ? HapticKind.tap
          : kind,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class TouchPreferencesPage extends StatelessWidget {
  final TouchSettings prefs;
  const TouchPreferencesPage(this.prefs, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      Widget choices<T>(
        String label,
        List<T> values,
        T current,
        ValueChanged<T> update,
      ) => ListTile(
        title: Text(label),
        subtitle: Wrap(
          spacing: 8,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(
                  v is int ? {16: '快', 24: '中', 36: '慢'}[v]! : v.toString(),
                ),
                selected: current == v,
                onSelected: (_) {
                  update(v);
                  prefs.save();
                  prefs.pulse();
                },
              ),
          ],
        ),
      );
      return Scaffold(
        appBar: AppBar(title: const Text('终端 · 触控与布局')),
        body: ListView(
          children: [
            choices(
              '底部布局',
              ['极简', '标准', '专业'],
              prefs.layout,
              (v) => prefs.layout = v,
            ),
            const ListTile(subtitle: Text('极简隐藏快捷栏和次要操作，标准随键盘显示，专业常驻快捷栏。')),
            SwitchListTile(
              title: const Text('隐藏 tmux 状态行'),
              subtitle: const Text('仅对新建的 tmux 会话生效'),
              value: prefs.hideStatus,
              onChanged: (v) {
                prefs.hideStatus = v;
                prefs.save();
              },
            ),
            choices(
              '触感反馈',
              ['关闭', '轻量', '标准', '增强'],
              prefs.strength,
              (v) => prefs.strength = v,
            ),
            choices('方向滑动速度', [36, 24, 16], prefs.step, (v) => prefs.step = v),
            SwitchListTile(
              title: const Text('长按方向键连续移动'),
              value: prefs.repeat,
              onChanged: (v) {
                prefs.repeat = v;
                prefs.save();
              },
            ),
            SwitchListTile(
              title: const Text('全屏方向模式双击 Enter'),
              subtitle: const Text('可能确认当前选择或执行命令'),
              value: prefs.doubleEnter,
              onChanged: (v) {
                prefs.doubleEnter = v;
                prefs.save();
              },
            ),
            const ListTile(
              title: Text('操作说明'),
              subtitle: Text(
                '长按输出选词，拖动扩大选区。点输入可编辑后插入。导航板内滑动发送方向键。全屏方向模式下，点底栏方向图标退出。远程鼠标需要程序开启鼠标报告。',
              ),
            ),
            TextButton(
              onPressed: () {
                prefs.layout = '标准';
                prefs.strength = '标准';
                prefs.step = 24;
                prefs.repeat = true;
                prefs.hideStatus = true;
                prefs.doubleEnter = false;
                prefs.save();
              },
              child: const Text('恢复默认'),
            ),
          ],
        ),
      );
    },
  );
}

class ArrowSurface extends StatefulWidget {
  final TouchSettings prefs;
  final ValueChanged<TerminalKey> send;
  final Widget child;
  final bool fullscreen;
  const ArrowSurface({
    super.key,
    required this.prefs,
    required this.send,
    required this.child,
    this.fullscreen = false,
  });
  @override
  State<ArrowSurface> createState() => _ArrowState();
}

class _ArrowState extends State<ArrowSurface> {
  Offset delta = Offset.zero;
  bool? horizontal;
  bool first = true;
  final pointers = <int>{};
  bool cancelled = false;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      pointers.add(e.pointer);
      cancelled = pointers.length > 1;
    },
    onPointerUp: (e) => pointers.remove(e.pointer),
    onPointerCancel: (e) {
      pointers.remove(e.pointer);
      cancelled = true;
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: widget.fullscreen && widget.prefs.doubleEnter
          ? () => widget.send(TerminalKey.enter)
          : null,
      onPanStart: (_) {
        delta = Offset.zero;
        horizontal = null;
        first = true;
      },
      onPanUpdate: (e) {
        if (cancelled) return;
        delta += e.delta;
        if (delta.distance < 12) return;
        horizontal ??= delta.dx.abs() > delta.dy.abs();
        final dx = horizontal!;
        var d = dx ? delta.dx : delta.dy;
        while (d.abs() >= (first ? 12 : widget.prefs.step)) {
          widget.send(
            dx
                ? (d < 0 ? TerminalKey.arrowLeft : TerminalKey.arrowRight)
                : (d < 0 ? TerminalKey.arrowUp : TerminalKey.arrowDown),
          );
          d -= d.sign * (first ? 12 : widget.prefs.step);
          first = false;
        }
        delta = dx ? Offset(d, 0) : Offset(0, d);
      },
      child: widget.child,
    ),
  );
}

class NavigationPad extends StatefulWidget {
  final TouchSettings prefs;
  final ValueChanged<TerminalKey> send;
  final VoidCallback interrupt;
  const NavigationPad({
    super.key,
    required this.prefs,
    required this.send,
    required this.interrupt,
  });
  @override
  State<NavigationPad> createState() => _PadState();
}

class _PadState extends State<NavigationPad> with WidgetsBindingObserver {
  Timer? timer;
  void stop() => timer?.cancel();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => stop();
  Widget arrow(IconData icon, TerminalKey key) => GestureDetector(
    onLongPressStart: widget.prefs.repeat
        ? (_) {
            stop();
            widget.send(key);
            timer = Timer.periodic(
              const Duration(milliseconds: 110),
              (_) => widget.send(key),
            );
          }
        : null,
    onLongPressEnd: (_) => stop(),
    onLongPressCancel: stop,
    onTap: () => widget.send(key),
    behavior: HitTestBehavior.opaque,
    child: Tooltip(
      message: key.name,
      triggerMode: TooltipTriggerMode.manual,
      child: SizedBox.square(dimension: 46, child: Icon(icon)),
    ),
  );
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 112,
    child: Row(
      children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton(
              onPressed: () => widget.send(TerminalKey.escape),
              child: const Text('Esc'),
            ),
            TextButton(onPressed: widget.interrupt, child: const Text('^C')),
          ],
        ),
        Expanded(
          child: ArrowSurface(
            prefs: widget.prefs,
            send: widget.send,
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  arrow(Icons.arrow_back, TerminalKey.arrowLeft),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      arrow(Icons.arrow_upward, TerminalKey.arrowUp),
                      arrow(Icons.arrow_downward, TerminalKey.arrowDown),
                    ],
                  ),
                  arrow(Icons.arrow_forward, TerminalKey.arrowRight),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(6),
          child: FilledButton(
            onPressed: () => widget.send(TerminalKey.enter),
            child: const Text('Enter'),
          ),
        ),
      ],
    ),
  );
}

class SelectionTools extends StatelessWidget {
  final GlobalKey<TerminalViewState> view;
  final TerminalController controller;
  final VoidCallback copy, edit, all;
  final VoidCallback? agent;
  final ScrollController scroll;
  const SelectionTools({
    super.key,
    required this.view,
    required this.controller,
    required this.copy,
    required this.edit,
    required this.all,
    this.agent,
    required this.scroll,
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, scroll]),
    builder: (context, _) {
      final range = controller.selection?.normalized;
      final render = view.currentState?.renderTerminal;
      if (range == null || render == null || !render.hasSize) {
        return const SizedBox.shrink();
      }
      final start = render.getOffset(range.begin),
          end = render.getOffset(range.end);
      final size = render.size;
      final h = render.lineHeight;
      Widget handle(bool first) {
        final point = first ? start : end;
        return Positioned(
          left: (point.dx - 18).clamp(0.0, (size.width - 36).abs()),
          top: point.dy + (first ? -28 : h - 8),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (e) {
              final p = render.globalToLocal(e.globalPosition);
              if (scroll.hasClients && (p.dy < 20 || p.dy > size.height - 20)) {
                scroll.jumpTo(
                  (scroll.offset + (p.dy < 20 ? -h : h)).clamp(
                    scroll.position.minScrollExtent,
                    scroll.position.maxScrollExtent,
                  ),
                );
              }
              final other = controller.selection?.normalized;
              if (other == null) return;
              final a = render.getOffset(other.begin);
              final b =
                  render.getOffset(other.end) -
                  Offset(render.cellSize.width * .5, 0);
              render.selectCharacters(
                first ? p + Offset(0, 12) : a,
                first ? b : p - Offset(0, 12),
              );
            },
            child: const SizedBox.square(
              dimension: 36,
              child: Icon(Icons.circle, size: 16, color: Colors.tealAccent),
            ),
          ),
        );
      }

      return Stack(
        children: [
          handle(true),
          handle(false),
          Positioned(
            left: 6,
            right: 6,
            top: (start.dy >= 82 ? start.dy - 78 : end.dy + h + 25).clamp(
              0.0,
              (size.height - 48).abs(),
            ),
            child: Center(
              child: Material(
                elevation: 5,
                borderRadius: BorderRadius.circular(20),
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(onPressed: copy, child: const Text('复制')),
                      TextButton(onPressed: all, child: const Text('全选')),
                      TextButton(onPressed: edit, child: const Text('输入')),
                      if (agent != null)
                        TextButton(
                          onPressed: agent,
                          child: const Text('Agent'),
                        ),
                      IconButton(
                        onPressed: controller.clearSelection,
                        icon: const Icon(Icons.close, size: 16),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class CommandSheet extends StatefulWidget {
  final String initial;
  final ValueChanged<String> save;
  final VoidCallback? agent;
  const CommandSheet({
    super.key,
    required this.initial,
    required this.save,
    this.agent,
  });
  @override
  State<CommandSheet> createState() => _CommandState();
}

class _CommandState extends State<CommandSheet> {
  late final text = TextEditingController(text: widget.initial)
    ..selection = TextSelection.collapsed(offset: widget.initial.length);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('terminalDraft'),
              controller: text,
              onChanged: widget.save,
              autocorrect: false,
              enableSuggestions: false,
              autofocus: true,
              minLines: 2,
              maxLines: 6,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                labelText: '终端草稿',
                border: OutlineInputBorder(),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: text,
              builder: (_, value, _) {
                final q = value.text;
                if (q.length < 2 || !value.composing.isCollapsed) {
                  return const SizedBox.shrink();
                }
                return Wrap(
                  spacing: 6,
                  children: [
                    for (final cmd in suggestions(q))
                      ActionChip(
                        label: Text(cmd),
                        onPressed: () {
                          text.value = TextEditingValue(
                            text: cmd,
                            selection: TextSelection.collapsed(
                              offset: cmd.length,
                            ),
                          );
                          widget.save(cmd);
                        },
                      ),
                  ],
                );
              },
            ),
            Wrap(
              children: [
                IconButton(
                  tooltip: '粘贴',
                  icon: const Icon(Icons.content_paste),
                  onPressed: () async {
                    final s = (await Clipboard.getData(Clipboard.kTextPlain))
                        ?.text;
                    if (!mounted || s == null) return;
                    final r = text.selection;
                    final start = r.isValid ? r.start : text.text.length;
                    text.value = TextEditingValue(
                      text: text.text.replaceRange(
                        start,
                        r.isValid ? r.end : start,
                        s,
                      ),
                      selection: TextSelection.collapsed(
                        offset: start + s.length,
                      ),
                    );
                    widget.save(text.text);
                  },
                ),
                if (widget.agent != null)
                  TextButton(
                    onPressed: widget.agent,
                    child: const Text('Agent'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context, 'insert'),
                  child: const Text('插入'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, 'send'),
                  child: const Text('发送 ↵'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Consume a complete gesture before reporting it, so scrolling never clicks.
class RemoteMouseSurface extends StatefulWidget {
  final void Function(Offset, TerminalMouseButton) report;
  const RemoteMouseSurface({super.key, required this.report});
  @override
  State<RemoteMouseSurface> createState() => _RemoteMouseState();
}

class _RemoteMouseState extends State<RemoteMouseSurface> {
  double delta = 0;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (e) {
      if (e is PointerScrollEvent && e.scrollDelta.dy != 0) {
        widget.report(
          e.localPosition,
          e.scrollDelta.dy > 0
              ? TerminalMouseButton.wheelDown
              : TerminalMouseButton.wheelUp,
        );
      }
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (e) => widget.report(e.localPosition, TerminalMouseButton.left),
      onSecondaryTapUp: (e) =>
          widget.report(e.localPosition, TerminalMouseButton.right),
      onLongPressStart: (e) =>
          widget.report(e.localPosition, TerminalMouseButton.right),
      onVerticalDragStart: (_) => delta = 0,
      onVerticalDragUpdate: (e) {
        delta += e.delta.dy;
        while (delta.abs() >= 24) {
          widget.report(
            e.localPosition,
            delta < 0
                ? TerminalMouseButton.wheelDown
                : TerminalMouseButton.wheelUp,
          );
          delta -= delta.sign * 24;
        }
      },
      child: const Align(
        alignment: Alignment.topRight,
        child: IgnorePointer(child: Chip(label: Text('鼠标 · 长按右键'))),
      ),
    ),
  );
}

/// xterm 4 exposes wheel button IDs 68/69 internally. SGR uses 64/65.
class TouchMouseHandler implements TerminalMouseHandler {
  const TouchMouseHandler();
  @override
  String? call(TerminalMouseEvent event) {
    if (event.button.isWheel &&
        event.state.mouseReportMode == MouseReportMode.sgr) {
      if (!event.state.mouseMode.reportScroll ||
          event.buttonState == TerminalMouseButtonState.up) {
        return null;
      }
      final point = event.position;
      return '\x1b[<${event.button.id - 4};${point.x + 1};${point.y + 1}M';
    }
    return defaultMouseHandler(event);
  }
}
