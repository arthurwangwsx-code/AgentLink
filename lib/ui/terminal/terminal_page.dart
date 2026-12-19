import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'input/terminal_input.dart';
import 'input/input_options.dart';
import '../../feel/feel_service.dart';

import 'terminal_touch.dart';
import '../settings/pages/host_connection_page.dart';

import 'package:adaptive_ui/adaptive_ui.dart';

import '../../remote/shell_history.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../../l10n/app_localizations.dart';
import '../../state/terminal_controller.dart';
import 'remote_tools_page.dart';
import 'terminal_keys.dart';
import 'terminal_deck.dart';
import 'terminal_palette.dart';

part 'terminal_navigation.dart';
part 'terminal_settings.dart';

/// Multi-tab interactive SSH PTY terminal scoped to the active conversation /
/// workspace directory.
class TerminalPage extends StatefulWidget {
  final WorkspaceTerminalController controller;
  final FeelService? feel;
  final String scopeKey;
  final String cwd;
  final String? hostKey;
  final bool Function(String)? onAgent;

  const TerminalPage({
    super.key,
    required this.controller,
    required this.scopeKey,
    required this.cwd,
    this.hostKey,
    this.onAgent,
    this.feel,
  });

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  late String _hostKey;
  late String _scope = widget.scopeKey;
  late String _cwd = widget.cwd;

  final nav = TerminalWorkspaceCoordinator();
  void _bind(String host, String scope, String cwd) {
    _focusNode.unfocus();
    _modifiers.clear();
    setState(() {
      _hostKey = host;
      _scope = scope;
      _cwd = cwd;
    });
  }

  Future<void> _search(TerminalTabSession tab) async {
    final lines = tab.terminal.buffer.getText().split('\n');
    var query = '';
    await adaptiveSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final results = lines
              .where(
                (s) =>
                    s.toLowerCase().contains(query.toLowerCase()) &&
                    s.trim().isNotEmpty,
              )
              .toList()
              .reversed
              .toList();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: SizedBox(
              height: MediaQuery.sizeOf(c).height * .5,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      prefixIcon: const PlatformIcon(Icons.search),
                      hintText: 'Search',
                      suffixText: '${results.length}',
                    ),
                    onChanged: (s) => update(() => query = s),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (_, i) =>
                          ListTile(title: SelectableText(results[i])),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  late final prefs = TouchSettings(widget.feel);
  TouchMode mode = TouchMode.read;
  bool deck = false;
  final _drafts = <String, String>{};
  final _scrolls = <String?, ScrollController>{};
  ScrollController get _scroll => _scrolls.putIfAbsent(
    viewed,
    () => ScrollController(keepScrollOffset: false),
  );
  GlobalKey<TerminalViewState> view = GlobalKey();
  final _inputCounters = InputCounters();
  String? viewed;
  bool? previousKeyboardMode;
  TerminalController? observed;
  bool selecting = false;
  void selectionChanged() {
    final next = observed?.selection != null;
    if (next && !selecting) prefs.pulse(HapticKind.threshold);
    selecting = next;
  }

  void switchMode(TouchMode value) {
    _modifiers.clear();
    _focusNode.unfocus();
    setState(() {
      mode = value;
      deck = false;
    });
    prefs.pulse();
  }

  void toggle() {
    switchMode(TouchMode.read);
    setState(() => deck = true);
  }

  bool valid(TerminalTabSession tab, int generation) =>
      mounted &&
      tab.isConnected &&
      tab.generation == generation &&
      widget.controller.activeTabForScope(_scope) == tab;
  void key(TerminalTabSession tab, int generation, TerminalKey value) {
    if (!valid(tab, generation) || tab.xtermController.selection != null) {
      return;
    }
    tab.terminal.keyInput(value);
    prefs.pulse(
      value == TerminalKey.enter ? HapticKind.threshold : HapticKind.tick,
    );
  }

  void agent(TerminalTabSession tab, String text) {
    if (_scope == widget.scopeKey &&
        widget.controller.activeTabForScope(_scope) == tab &&
        widget.onAgent?.call(text) == true) {
      tab.xtermController.clearSelection();
      Navigator.pop(context);
    }
  }

  Future<void> edit(TerminalTabSession tab, [String? selected]) async {
    final generation = tab.generation;
    final old = _drafts[tab.id] ?? '';
    final initial = [old, selected ?? ''].where((e) => e.isNotEmpty).join('\n');
    _drafts[tab.id] = initial;
    tab.xtermController.clearSelection();
    switchMode(TouchMode.read);
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => CommandSheet(
        initial: initial,
        save: (s) => _drafts[tab.id] = s,
        agent: widget.onAgent != null && _scope == widget.scopeKey
            ? () => Navigator.pop(c, 'agent')
            : null,
      ),
    );
    final text = _drafts[tab.id] ?? '';
    if (action == null || text.isEmpty || !mounted) return;
    if (action == 'agent') {
      agent(tab, text);
      return;
    }
    if (!valid(tab, generation)) return;
    if (await _insert(tab, text) && valid(tab, generation)) {
      if (action == 'send' &&
          (!RegExp(r'[\r\n]$').hasMatch(text) ||
              tab.terminal.bracketedPasteMode)) {
        key(tab, generation, TerminalKey.enter);
      }
      _drafts.remove(tab.id);
    }
  }

  void changed() {
    if (mounted) setState(() {});
  }

  final _pointers = <int, Offset>{};
  double _initialDistance = 0, _initialSize = 0;
  double get _distance =>
      (_pointers.values.first - _pointers.values.last).distance;

  final _modifiers = TerminalModifiers();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    prefs.addListener(changed);
    unawaited(prefs.load());
    _hostKey =
        widget.hostKey ??
        widget.controller.connection.verifiedHost?.hostKey ??
        '__unbound__';
    unawaited(
      widget.controller.ensureTab(
        hostKey: _hostKey,
        scopeKey: _scope,
        cwd: _cwd,
      ),
    );
  }

  @override
  void dispose() {
    observed?.removeListener(selectionChanged);
    for (final item in _scrolls.values) {
      item.dispose();
    }
    prefs.dispose();
    _modifiers.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pasteTo(TerminalTabSession tab) async {
    final generation = tab.generation;
    final text = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted && generation == tab.generation) {
      await _insert(tab, text?.text ?? '');
    }
  }

  Future<bool> _insert(TerminalTabSession tab, String text) async {
    final generation = tab.generation;
    if (text.isEmpty || !tab.isConnected) return false;
    final controls = _pref('paste') == 'off'
        ? text.replaceAll(RegExp(r'[\r\n]'), '')
        : text;
    if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(controls)) {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(zh ? '粘贴可能直接执行命令' : 'Paste may execute commands'),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(AppLocalizations.of(c).pasteAction),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return false;
    }
    if (tab.generation == generation &&
        tab.isConnected &&
        widget.controller.activeTabForScope(_scope) == tab) {
      tab.terminal.paste(text);
      return true;
    }
    return false;
  }

  Future<void> _copySelection(
    TerminalTabSession tab,
    AppLocalizations l10n,
  ) async {
    final sel = tab.xtermController.selection;
    if (sel == null) return;
    final text = tab.terminal.buffer.getText(sel);
    if (text.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      prefs.pulse(HapticKind.error);
      return;
    }
    if (!mounted || widget.controller.activeTabForScope(_scope) != tab) return;
    prefs.pulse(HapticKind.success);
    tab.xtermController.clearSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 98),
        duration: const Duration(milliseconds: 900),
        content: Text(l10n.copied),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final palette = _palette(
      widget.controller.modeFor(_hostKey) ?? Theme.of(context).brightness,
    );

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final active = widget.controller.activeTabForScope(_scope);

        final generation = active?.generation ?? 0;
        final options = InputOptions(
          prefs.store,
          active?.hostKey ?? _hostKey,
          _inputCounters,
        );
        final enhanced = options.enabled('bridge', true);
        if (previousKeyboardMode != enhanced) {
          previousKeyboardMode = enhanced;
          view = GlobalKey();
        }
        final zh = Localizations.localeOf(context).languageCode == 'zh';

        if (viewed != active?.id) {
          _inputCounters
            ..reset()
            ..enabled = false;
          observed?.removeListener(selectionChanged);
          observed = active?.xtermController;
          observed?.addListener(selectionChanged);
          selecting = observed?.selection != null;
          viewed = active?.id;
          nav.visit(viewed);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final live = widget.controller.allTabs.map((t) => t.id).toSet();
            _scrolls.removeWhere((id, item) {
              if (live.contains(id) || item.hasClients) return false;
              item.dispose();
              return true;
            });
          });
          view = GlobalKey();
          mode = TouchMode.read;
          deck = false;
          _pointers.clear();
          if (_modifiers.any) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _modifiers.clear();
            });
          }
        }
        active?.terminal.mouseHandler =
            mode == TouchMode.mouse && active.isConnected
            ? const TouchMouseHandler()
            : null;
        final menu = PopupMenuButton<String>(
          icon: PlatformIcon(deck ? Icons.expand_more : Icons.grid_view),
          tooltip: zh ? '终端工具' : 'Terminal tools',
          onSelected: (action) async {
            switch (action) {
              case 'cli':
                switchMode(TouchMode.navigation);
                return;
              case 'input':
                _focusNode.unfocus();
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => InputSettings(options, changed),
                  ),
                );
                return;
              case 'settings':
                _settings();
              case 'deck':
                if (deck) {
                  switchMode(TouchMode.read);
                } else {
                  toggle();
                }
              case 'sessions':
                _sessions();
              case 'keyboard':
                _keyboard(enhanced);
              case 'editor':
                if (active != null) await edit(active);
              case 'arrows':
                switchMode(TouchMode.arrows);
              case 'mouse':
                if (active?.terminal.mouseMode == MouseMode.none) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('当前程序未开启鼠标报告')));
                } else {
                  switchMode(TouchMode.mouse);
                }
              case 'paste':
                if (active != null) await _pasteTo(active);
              case 'search':
                if (active != null) await _search(active);
              case 'services':
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RemoteToolsPage(
                      host: _hostKey,
                      cwd: active?.cwd ?? _cwd,
                      tools: widget.controller.tools,
                    ),
                  ),
                );
              case 'agent':
                final selection = active?.xtermController.selection;
                if (selection == null || active == null) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('请先选中终端输出')));
                } else if (widget.onAgent?.call(
                      active.terminal.buffer.getText(selection),
                    ) ==
                    true) {
                  Navigator.pop(context);
                }
              case 'rename':
                String title = '';
                final name = await showDialog<String>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('会话名称'),
                    content: TextField(
                      autofocus: true,
                      maxLength: 48,
                      onChanged: (v) => title = v,
                    ),
                    actions: [
                      FilledButton(
                        onPressed: () => Navigator.pop(c, title),
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                );
                if (active != null && name != null && mounted) {
                  widget.controller.rename(active, name);
                }
              case 'copy':
                if (active != null) _copySelection(active, l10n);
              case 'close':
                if (active != null) {
                  await _close([active]);
                }
              case 'reconnect':
                if (active != null) {
                  await widget.controller.reconnectTab(active);
                }
              case 'clear':
                active?.terminal.write('\x1b[2J\x1b[H');
              case 'zoom_in':
                widget.controller.setFontSize(widget.controller.fontSize + 1.5);
              case 'zoom_out':
                widget.controller.setFontSize(widget.controller.fontSize - 1.5);
              case 'tmux':
                widget.controller.setPreferTmux(!widget.controller.preferTmux);
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'deck',
              child: Text(
                zh ? '快捷键与片段' : 'Keys & snippets',
                key: const Key('terminalDeckToggle'),
              ),
            ),
            PopupMenuItem(
              value: 'sessions',
              child: Text(zh ? '全部会话与主机' : 'Sessions & hosts'),
            ),
            PopupMenuItem(
              value: 'keyboard',
              child: Text(zh ? '键盘' : 'Keyboard'),
            ),
            PopupMenuItem(
              value: 'input',
              child: Text(zh ? '输入与补全' : 'Input & completion'),
            ),
            const PopupMenuItem(value: 'editor', child: Text('编辑命令')),
            PopupMenuItem(
              value: 'cli',
              child: Text(
                zh ? 'Codex · 选择与确认' : 'Codex · Navigate and confirm',
              ),
            ),
            const PopupMenuItem(value: 'arrows', child: Text('全屏方向手势')),
            const PopupMenuItem(value: 'mouse', child: Text('远程鼠标')),
            if (active != null)
              const PopupMenuItem(value: 'close', child: Text('关闭当前会话')),
            const PopupMenuItem(value: 'settings', child: Text('终端设置')),
            PopupMenuItem(value: 'paste', child: Text(l10n.pasteAction)),
            const PopupMenuItem(value: 'search', child: Text('搜索终端输出')),
            const PopupMenuItem(value: 'services', child: Text('SFTP · 端口转发')),
            if (active != null)
              const PopupMenuItem(value: 'rename', child: Text('重命名会话')),
            if (_scope == widget.scopeKey && widget.onAgent != null)
              const PopupMenuItem(value: 'agent', child: Text('选区加入 Agent 草稿')),
            PopupMenuItem(value: 'copy', child: Text(l10n.copySelectionAction)),
            PopupMenuItem(
              value: 'reconnect',
              child: Text(l10n.reconnectAction),
            ),
            PopupMenuItem(value: 'clear', child: Text(l10n.clearAction)),
            PopupMenuItem(value: 'zoom_in', child: Text(l10n.fontSizeIncrease)),
            PopupMenuItem(
              value: 'zoom_out',
              child: Text(l10n.fontSizeDecrease),
            ),
            CheckedPopupMenuItem(
              value: 'tmux',
              checked: widget.controller.preferTmux,
              child: Text(l10n.terminalPreferTmux),
            ),
          ],
        );
        final dark = palette != TerminalPalette.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: Theme(
            data: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: Theme.of(context).colorScheme.primary,
                brightness: dark ? Brightness.dark : Brightness.light,
                surface: palette.background,
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
            ),
            child: Scaffold(
              backgroundColor: palette.background,
              body: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: active == null
                          ? AdaptiveEmptyState(
                              icon: Icons.terminal,
                              title: l10n.terminalTitle,
                              action: FilledButton.icon(
                                onPressed: () => widget.controller.createTab(
                                  hostKey: _hostKey,
                                  scopeKey: _scope,
                                  cwd: _cwd,
                                ),
                                icon: const PlatformIcon(
                                  Icons.terminal_rounded,
                                ),
                                label: Text(l10n.newTerminalTabAction),
                              ),
                            )
                          : Container(
                              key: PageStorageKey(active.id),
                              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                              color: palette.background,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Listener(
                                    onPointerDown: (e) {
                                      _pointers[e.pointer] = e.position;
                                      if (_pointers.length == 2) {
                                        _initialDistance = _distance;
                                        _initialSize =
                                            widget.controller.fontSize;
                                      }
                                    },
                                    onPointerMove: (e) {
                                      if (!_pointers.containsKey(e.pointer)) {
                                        return;
                                      }
                                      _pointers[e.pointer] = e.position;
                                      if (_pointers.length == 2 &&
                                          _initialDistance > 0) {
                                        widget.controller.setFontSize(
                                          (_initialSize *
                                                  _distance /
                                                  _initialDistance)
                                              .roundToDouble(),
                                        );
                                      }
                                    },
                                    onPointerUp: (e) =>
                                        _pointers.remove(e.pointer),
                                    onPointerCancel: (e) =>
                                        _pointers.remove(e.pointer),
                                    child: TerminalView(
                                      active.terminal,
                                      cursorType: TerminalCursorType.values
                                          .byName(_pref("cursor", "block")),
                                      key: view,
                                      scrollController: _scroll,
                                      simulateScroll: false,
                                      deleteDetection: true,
                                      onKeyEvent: (node, e) {
                                        if (!valid(active, generation) ||
                                            e is KeyUpEvent) {
                                          return KeyEventResult.handled;
                                        }
                                        if (enhanced &&
                                            e.character != null &&
                                            e.character!.length == 1 &&
                                            e.character!.codeUnitAt(0) >= 32 &&
                                            e.character!.codeUnitAt(0) != 127 &&
                                            !HardwareKeyboard
                                                .instance
                                                .isControlPressed &&
                                            !HardwareKeyboard
                                                .instance
                                                .isAltPressed &&
                                            !HardwareKeyboard
                                                .instance
                                                .isMetaPressed) {
                                          if (active
                                                  .xtermController
                                                  .selection ==
                                              null) {
                                            final mods = _modifiers.consume();
                                            active.terminal.textInput(
                                              withTerminalModifiers(
                                                e.character!,
                                                ctrl: mods.ctrl,
                                                alt: mods.alt,
                                              ),
                                            );
                                          }
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      hardwareKeyboardOnly:
                                          enhanced ||
                                          mode == TouchMode.navigation ||
                                          deck,
                                      controller: active.xtermController,
                                      focusNode: _focusNode,
                                      autofocus: false,
                                      theme: palette,
                                      textStyle: TerminalStyle(
                                        fontFamily: 'monospace',
                                        fontSize: widget.controller.fontSize,
                                      ),
                                      onSecondaryTapDown: (_, _) =>
                                          _copySelection(active, l10n),
                                    ),
                                  ),
                                  TerminalInput(
                                    key: ValueKey((
                                      active.id,
                                      generation,
                                      enhanced,
                                    )),
                                    terminal: active.terminal,
                                    focus: _focusNode,
                                    selection: active.xtermController,
                                    scroll: _scroll,
                                    view: view,
                                    options: options,
                                    enabled:
                                        mode == TouchMode.read &&
                                        !deck &&
                                        active.isConnected,
                                    valid: () => valid(active, generation),
                                    commit: (s) {
                                      if (RegExp(r'[\x00-\x1f\x7f]')
                                          .hasMatch(s)) {
                                        unawaited(_insert(active, s));
                                        return;
                                      }
                                      final mods = _modifiers.consume();
                                      active.terminal.textInput(
                                        withTerminalModifiers(
                                          s,
                                          ctrl: mods.ctrl,
                                          alt: mods.alt,
                                        ),
                                      );
                                    },
                                    feedback: prefs.pulse,
                                    folders: (path) =>
                                        widget.controller.tools.files(
                                          active.hostKey!,
                                          (client) async =>
                                              (await client.listdir(path))
                                                  .where(
                                                    (f) => f.attr.isDirectory,
                                                  )
                                                  .map((f) => f.filename)
                                                  .toList(),
                                        ),
                                    sources: () async {
                                      final host = active.hostKey;
                                      if (host == null) return [];
                                      final out = <String>[];
                                      if (options.enabled('snippets')) {
                                        final raw =
                                            await const FlutterSecureStorage().read(
                                              key:
                                                  'deck1_${base64Url.encode(utf8.encode(host))}',
                                            );
                                        if (raw != null) {
                                          out.addAll(
                                            (jsonDecode(raw) as List)
                                                .whereType<String>(),
                                          );
                                        }
                                      }
                                      final source = HistorySource.values
                                          .where(
                                            (v) =>
                                                v.name ==
                                                options.read('history', 'off'),
                                          )
                                          .firstOrNull;
                                      if (source != null &&
                                          valid(active, generation)) {
                                        out.addAll(
                                          await widget.controller.tools.files(
                                            host,
                                            (c) => readShellHistory(c, source),
                                          ),
                                        );
                                      }
                                      return out;
                                    },
                                  ),
                                  if (mode == TouchMode.arrows)
                                    ArrowSurface(
                                      prefs: prefs,
                                      fullscreen: true,
                                      send: (k) => key(active, generation, k),
                                      child: const Align(
                                        alignment: Alignment.topRight,
                                        child: Chip(label: Text('↔ ↕')),
                                      ),
                                    ),
                                  if (mode == TouchMode.mouse)
                                    RemoteMouseSurface(
                                      report: (position, button) {
                                        final terminal = active.terminal;
                                        final render =
                                            view.currentState?.renderTerminal;
                                        if (!valid(active, generation) ||
                                            mode != TouchMode.mouse ||
                                            terminal.mouseMode ==
                                                MouseMode.none ||
                                            render == null ||
                                            active.xtermController.selection !=
                                                null) {
                                          return;
                                        }
                                        final cell = render.getCellOffset(
                                          position,
                                        );
                                        final y =
                                            cell.y -
                                            (terminal.buffer.height -
                                                terminal.viewHeight);
                                        if (y < 0 || y >= terminal.viewHeight) {
                                          return;
                                        }
                                        final at = CellOffset(cell.x, y);
                                        if (terminal.mouseInput(
                                          button,
                                          TerminalMouseButtonState.down,
                                          at,
                                        )) {
                                          if (!button.isWheel) {
                                            terminal.mouseInput(
                                              button,
                                              TerminalMouseButtonState.up,
                                              at,
                                            );
                                          }
                                          prefs.pulse();
                                        }
                                      },
                                    ),
                                  SelectionTools(
                                    view: view,
                                    scroll: _scroll,
                                    controller: active.xtermController,
                                    copy: () => _copySelection(active, l10n),
                                    all: () {
                                      final buf = active.terminal.buffer;
                                      active.xtermController.setSelection(
                                        buf.createAnchorFromOffset(
                                          const CellOffset(0, 0),
                                        ),
                                        buf.createAnchorFromOffset(
                                          CellOffset(
                                            active.terminal.viewWidth,
                                            buf.height - 1,
                                          ),
                                        ),
                                      );
                                    },
                                    edit: () => edit(
                                      active,
                                      active.terminal.buffer.getText(
                                        active.xtermController.selection,
                                      ),
                                    ),
                                    agent:
                                        widget.onAgent != null &&
                                            _scope == widget.scopeKey
                                        ? () => agent(
                                            active,
                                            active.terminal.buffer.getText(
                                              active.xtermController.selection,
                                            ),
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                    ),
                    if (active != null &&
                        (mode == TouchMode.navigation ||
                            mode == TouchMode.arrows))
                      NavigationPad(
                        key: ValueKey((active.id, generation)),
                        prefs: prefs,
                        send: (k) => key(active, generation, k),
                        interrupt: () {
                          if (valid(active, generation) &&
                              active.xtermController.selection == null) {
                            active.writeInput('\x03');
                            prefs.pulse(HapticKind.press);
                          }
                        },
                      ),
                    Material(
                      color: Color.alphaBlend(
                        palette.foreground.withValues(alpha: .06),
                        palette.background,
                      ),
                      child: SizedBox(
                        height: 48,
                        child: IconTheme(
                          data: IconThemeData(color: palette.foreground),
                          child: _bar(active, menu, enhanced),
                        ),
                      ),
                    ),
                    if (active != null && deck)
                      SizedBox(
                        height:
                            (MediaQuery.sizeOf(context).height -
                                MediaQuery.viewInsetsOf(context).bottom) *
                            0.35,
                        child: TerminalDeck(
                          feedback: prefs.pulse,
                          key: ValueKey((active.id, generation)),
                          host: _hostKey,
                          terminal: active.terminal,
                          send: (s) async {
                            await _insert(active, s);
                          },
                          loadHistory: (source) =>
                              widget.controller.tools.files(
                                active.hostKey!,
                                (s) => readShellHistory(s, source),
                              ),
                          brightness: (mode) => setState(
                            () => widget.controller.setMode(_hostKey, mode),
                          ),
                          zoom: (delta) => widget.controller.setFontSize(
                            widget.controller.fontSize + delta,
                          ),
                        ),
                      ),
                    if (active != null &&
                        !deck &&
                        mode == TouchMode.read &&
                        (prefs.showKeys ||
                            prefs.layout != '极简' &&
                                MediaQuery.viewInsetsOf(context).bottom > 0))
                      TerminalExtraKeysBar(
                        key: ValueKey((active.id, generation)),
                        repeatDelete: options.enabled('repeat', true),
                        canSend: () =>
                            valid(active, generation) &&
                            active.xtermController.selection == null,
                        feedback: prefs.pulse,
                        terminal: active.terminal,
                        modifiers: _modifiers,
                        onSendRaw: active.writeInput,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
