import '../../../state/session_terminal.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import 'command_context.dart';
import 'input_options.dart';

/// One client per focus epoch. Never reuse an old connection on a new tab.
class TerminalImeBridge with TextInputClient {
  TerminalImeBridge(this.commit, this.send, this.preview, this.closed);
  final ValueChanged<String> commit, preview;
  final ValueChanged<TerminalKey> send;
  final VoidCallback closed;
  InputCounters? counters;
  static const seed = TextEditingValue(
    text: '  ',
    selection: TextSelection.collapsed(offset: 2),
  );
  TextEditingValue value = seed;
  TextInputConnection? connection;
  bool composing = false, disposed = false;
  String? lastReturn;
  Timer? expire;
  void open() {
    if (disposed) return;
    connection = TextInput.attach(
      this,
      const TextInputConfiguration(
        inputType: TextInputType.text,
        inputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
      ),
    );
    connection!
      ..setEditingState(seed)
      ..show();
  }

  void close() {
    disposed = true;
    expire?.cancel();
    connection?.close();
    connection = null;
  }

  void mark(String source) {
    lastReturn = source;
    expire?.cancel();
    expire = Timer(Duration.zero, () {
      lastReturn = null;
    });
  }

  void enter(String source) {
    if (disposed || composing) return;
    if (lastReturn != null && lastReturn != source) {
      lastReturn = null;
      return;
    }
    if (counters?.enabled == true) {
      counters!.submissions++;
    }
    mark(source);
    send(TerminalKey.enter);
  }

  @override
  TextEditingValue get currentTextEditingValue => value;
  @override
  AutofillScope? get currentAutofillScope => null;
  @override
  void updateEditingValue(TextEditingValue next) {
    if (disposed) return;
    if (counters?.enabled == true) {
      counters!.edits++;
    }
    value = next;
    final was = composing;
    composing = next.composing.isValid && !next.composing.isCollapsed;
    if (composing) {
      lastReturn = null;
      preview(next.composing.textInside(next.text));
      return;
    }
    if (was) preview('');
    final raw = next.text;
    final delta = raw.startsWith(seed.text) ? raw.substring(2) : raw;
    value = seed;
    if (next != seed) connection?.setEditingState(seed);
    if (was) {
      if (delta.isNotEmpty && raw != ' ') {
        commit(delta.replaceFirst(RegExp(r'[\r\n]+$'), ''));
      }
      mark('composition');
      return;
    }
    if (raw == ' ' || raw.isEmpty) {
      lastReturn = null;
      send(TerminalKey.backspace);
    } else if (delta == '\n' || delta == '\r' || delta == '\r\n') {
      enter('text');
    } else if (delta.isNotEmpty) {
      lastReturn = null;
      commit(delta);
    }
  }

  @override
  void performAction(TextInputAction action) {
    if (!disposed && counters?.enabled == true) {
      counters!.actions++;
    }
    if (action == TextInputAction.done ||
        action == TextInputAction.newline ||
        action == TextInputAction.send ||
        action == TextInputAction.go) {
      enter('action');
    }
  }

  @override
  void connectionClosed() {
    if (!disposed) {
      close();
      closed();
    }
  }

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}
  @override
  void showAutocorrectionPromptRect(int start, int end) {}
  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}
  @override
  void insertTextPlaceholder(Size size) {}
  @override
  void removeTextPlaceholder() {}
  @override
  void showToolbar() {}
}

class TerminalInput extends StatefulWidget {
  final SessionTerminal terminal;
  final GlobalKey<TerminalViewState> view;
  final FocusNode focus;
  final TerminalController selection;
  final ScrollController scroll;
  final InputOptions options;
  final bool enabled;
  final bool Function() valid;
  final Future<List<String>> Function(String) folders;
  final Future<List<String>> Function() sources;
  final ValueChanged<String> commit;
  final VoidCallback feedback;
  const TerminalInput({
    super.key,
    required this.terminal,
    required this.view,
    required this.focus,
    required this.selection,
    required this.scroll,
    required this.options,
    required this.enabled,
    required this.valid,
    required this.folders,
    required this.sources,
    required this.commit,
    required this.feedback,
  });
  @override
  State<TerminalInput> createState() => _InputState();
}

class _InputState extends State<TerminalInput> with WidgetsBindingObserver {
  TerminalImeBridge? bridge;
  final command = CommandContext();
  final paths = PathLookup();
  String composing = '', query = '';
  List<String> items = [], extra = [];
  int index = -1, revision = 0;
  Timer? debounce;
  bool queued = false;
  SessionTerminal get term => widget.terminal;
  bool get active =>
      mounted &&
      widget.enabled &&
      widget.valid() &&
      widget.focus.hasPrimaryFocus &&
      widget.selection.selection == null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    term.intercept = intercept;
    term.invalidate = clear;
    term.typing = typed;
    term.addListener(refresh);
    widget.focus.addListener(focus);
    widget.selection.addListener(focus);
    widget.scroll.addListener(repaint);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus();
    });
  }

  @override
  void didUpdateWidget(TerminalInput old) {
    super.didUpdateWidget(old);
    if (widget.enabled != old.enabled) {
      focus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bridge?.close();
    debounce?.cancel();
    paths.cancel();
    widget.focus.removeListener(focus);
    widget.selection.removeListener(focus);
    widget.scroll.removeListener(repaint);
    term.removeListener(refresh);
    if (term.intercept == intercept) {
      term.intercept = null;
      term.invalidate = null;
      term.typing = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      widget.focus.unfocus();
      stop();
    }
  }

  void stop() {
    if (composing.isNotEmpty) repaint();
    bridge?.close();
    bridge = null;
    composing = '';
    extra = [];
    clear();
  }

  void focus() {
    if (!active) {
      stop();
      return;
    }
    if (bridge != null || !widget.options.enabled('bridge', true)) return;
    bridge =
        TerminalImeBridge(
            (text) {
              if (!active) return;
              widget.commit(text);
              bottom();
            },
            (key) {
              if (active) {
                term.keyInput(key);
                bottom();
              }
            },
            (s) {
              composing = s;
              clear();
              repaint();
            },
            () {
              if (mounted) widget.focus.unfocus();
            },
          )
          ..counters = widget.options.counters
          ..open();
    repaint();
  }

  void bottom() {
    if (widget.scroll.hasClients) {
      widget.scroll.jumpTo(widget.scroll.position.maxScrollExtent);
    }
  }

  void repaint() {
    if (queued || !mounted) return;
    queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      queued = false;
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void clear() {
    revision++;
    paths.cancel();
    debounce?.cancel();
    command.reset();
    query = '';
    index = -1;
    if (items.isNotEmpty) {
      items = [];
      repaint();
    }
  }

  void typed(String s) {
    if (!active || !widget.options.enabled('suggest', true)) {
      clear();
      return;
    }
    command.type(term, s);
    refresh();
  }

  void refresh() {
    if (!active || !widget.options.enabled('suggest', true)) {
      if (query.isNotEmpty) clear();
      return;
    }
    final q = command.echo(term) ?? '';
    if (q == query) return;
    query = q;
    index = -1;
    paths.cancel();
    debounce?.cancel();
    final ticket = ++revision;
    items = suggestions(q, extra);
    repaint();
    if (q.length < 2 || unsafeCommand.hasMatch(q)) return;
    final path = term.directory;
    if (path != null &&
        widget.options.enabled('paths') &&
        RegExp(r'^cd [\w.-]*$').hasMatch(q)) {
      paths.query(path, q, widget.folders, (names) {
        if (mounted && active && ticket == revision && path == term.directory) {
          items = suggestions(q, [...names, ...extra]);
          index = -1;
          repaint();
        }
      });
    } else if (extra.isEmpty &&
        (widget.options.enabled('snippets') ||
            widget.options.read('history', 'off') != 'off')) {
      debounce = Timer(const Duration(milliseconds: 180), () async {
        if (!active || ticket != revision) return;
        try {
          final values = await widget.sources().timeout(
            const Duration(milliseconds: 800),
          );
          if (!mounted || !active || ticket != revision) return;
          extra = values
              .where((s) => !unsafeCommand.hasMatch(s))
              .take(200)
              .toList();
          items = suggestions(q, extra);
          index = -1;
          repaint();
        } on Exception {
          return;
        }
      });
    }
  }

  bool intercept(TerminalKey key) {
    if (!widget.valid() ||
        widget.selection.selection != null ||
        composing.isNotEmpty) {
      return true;
    }
    if (items.isNotEmpty && active && key == TerminalKey.escape) {
      clear();
      return true;
    }
    if (items.isNotEmpty && index >= 0 && active) {
      if (key == TerminalKey.arrowUp || key == TerminalKey.arrowDown) {
        index = (index + (key == TerminalKey.arrowUp ? -1 : 1)) % items.length;
        repaint();
        return true;
      }
      if (key == TerminalKey.enter || key == TerminalKey.tab) {
        accept(items[index]);
        return true;
      }
    }
    final code = widget.options.encode(key);
    if (code != null && widget.valid()) {
      clear();
      term.onOutput?.call(code);
      return true;
    }
    return false;
  }

  void accept(String item) {
    if (!active ||
        !items.contains(item) ||
        query.isEmpty ||
        command.echo(term) != query ||
        !item.startsWith(query)) {
      return;
    }
    final rest = item.substring(query.length);
    clear();
    term.textInput(rest);
    widget.feedback();
  }

  @override
  Widget build(BuildContext context) {
    final render = widget.view.currentState?.renderTerminal;
    if (!active || render == null || !render.hasSize) {
      return const SizedBox.shrink();
    }
    final point = render.cursorOffset;
    final h = render.lineHeight;
    if (bridge?.connection?.attached == true) {
      bridge!.connection!
        ..setEditableSizeAndTransform(render.size, render.getTransformTo(null))
        ..setCaretRect(point & render.cellSize);
    }
    if (point.dy < 0 ||
        point.dy + h > render.size.height + 1 ||
        items.isEmpty && composing.isEmpty) {
      return const SizedBox.shrink();
    }
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final hint = widget.options.enabled('hint', true);
    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth.clamp(0.0, 246.0);
        final space = (point.dy > c.maxHeight - point.dy - h
            ? point.dy
            : c.maxHeight - point.dy - h);
        final dock = widget.options.enabled('bottom') || space < 86;
        final height = (composing.isNotEmpty ? 40.0 : items.length * 40.0 + 36)
            .clamp(0.0, dock ? c.maxHeight : space);
        final y = dock
            ? c.maxHeight - height
            : point.dy + h + height <= c.maxHeight
            ? point.dy + h
            : point.dy - height;
        return Stack(
          children: [
            Positioned(
              left: point.dx.clamp(0.0, c.maxWidth - width),
              top: y,
              width: width,
              height: height,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: composing.isNotEmpty
                    ? Center(child: Text(composing, maxLines: 1))
                    : ListView(
                        padding: EdgeInsets.zero,
                        primary: false,
                        children: [
                          SizedBox(
                            height: 36,
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextButton(
                                    onPressed: () => setState(
                                      () => index = index < 0 ? 0 : -1,
                                    ),
                                    child: Text(
                                      index >= 0
                                          ? '↑ ↓   Tab / Enter'
                                          : hint
                                          ? (zh ? '点击补齐，不执行' : 'Insert only')
                                          : '↑ ↓',
                                      maxLines: 1,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: zh ? '关闭建议' : 'Dismiss',
                                  onPressed: clear,
                                  icon: const Icon(Icons.close, size: 16),
                                ),
                              ],
                            ),
                          ),
                          for (final s in items)
                            SizedBox(
                              height: 40,
                              child: InkWell(
                                onTap: () => accept(s),
                                child: ColoredBox(
                                  color: items.indexOf(s) == index
                                      ? Theme.of(context)
                                            .colorScheme
                                            .primaryContainer
                                      : Colors.transparent,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        s,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
