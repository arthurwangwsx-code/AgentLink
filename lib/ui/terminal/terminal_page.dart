import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../../l10n/app_localizations.dart';
import '../../state/terminal_controller.dart';
import 'terminal_keys.dart';
import 'terminal_palette.dart';

/// Multi-tab interactive SSH PTY terminal scoped to the active conversation /
/// workspace directory.
class TerminalPage extends StatefulWidget {
  final WorkspaceTerminalController controller;
  final String scopeKey;
  final String cwd;

  const TerminalPage({
    super.key,
    required this.controller,
    required this.scopeKey,
    required this.cwd,
  });

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final _modifiers = TerminalModifiers();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.controller.ensureTab(scopeKey: widget.scopeKey, cwd: widget.cwd),
    );
  }

  @override
  void dispose() {
    _modifiers.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pasteTo(TerminalTabSession tab) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) {
      tab.writeInput(text);
    }
  }

  void _copySelection(TerminalTabSession tab, AppLocalizations l10n) {
    final sel = tab.xtermController.selection;
    if (sel == null) return;
    final text = tab.terminal.buffer.getText(sel);
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    tab.xtermController.clearSelection();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.copied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final palette = TerminalPalette.forBrightness(Theme.of(context).brightness);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final tabs = widget.controller.tabsForScope(widget.scopeKey);
        final active = widget.controller.activeTabForScope(widget.scopeKey);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.terminalTitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  widget.cwd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontFamily: 'monospace',
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              if (active != null)
                IconButton(
                  tooltip: l10n.pasteAction,
                  icon: const Icon(Icons.content_paste_rounded, size: 20),
                  onPressed: () => _pasteTo(active),
                ),
              PopupMenuButton<String>(
                onSelected: (action) async {
                  switch (action) {
                    case 'copy':
                      if (active != null) _copySelection(active, l10n);
                    case 'reconnect':
                      if (active != null) {
                        await widget.controller.reconnectTab(active);
                      }
                    case 'clear':
                      active?.writeInput('clear\n');
                    case 'zoom_in':
                      widget.controller.setFontSize(
                        widget.controller.fontSize + 1.5,
                      );
                    case 'zoom_out':
                      widget.controller.setFontSize(
                        widget.controller.fontSize - 1.5,
                      );
                    case 'tmux':
                      widget.controller.setPreferTmux(
                        !widget.controller.preferTmux,
                      );
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'copy',
                    child: Text(l10n.copySelectionAction),
                  ),
                  PopupMenuItem(
                    value: 'reconnect',
                    child: Text(l10n.reconnectAction),
                  ),
                  PopupMenuItem(value: 'clear', child: Text(l10n.clearAction)),
                  PopupMenuItem(
                    value: 'zoom_in',
                    child: Text(l10n.fontSizeIncrease),
                  ),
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
              ),
            ],
          ),
          body: Column(
            children: [
              // Multi-tab strip
              Container(
                height: 40,
                color: colors.surfaceContainerLow,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        itemCount: tabs.length,
                        itemBuilder: (context, index) {
                          final tab = tabs[index];
                          final selected = tab.id == active?.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChip(
                              selected: selected,
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: switch (tab.status) {
                                        TerminalTabStatus.connected =>
                                          Colors.green,
                                        TerminalTabStatus.connecting =>
                                          Colors.amber,
                                        _ => colors.error,
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(tab.title),
                                ],
                              ),
                              onSelected: (_) => widget.controller.selectTab(
                                widget.scopeKey,
                                tab.id,
                              ),
                              onDeleted: () => widget.controller.closeTab(
                                widget.scopeKey,
                                tab.id,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          );
                        },
                      ),
                    ),
                    IconButton(
                      key: const Key('terminalAddTab'),
                      tooltip: l10n.newTerminalTabAction,
                      icon: const Icon(Icons.add_rounded, size: 20),
                      onPressed: () => widget.controller.createTab(
                        scopeKey: widget.scopeKey,
                        cwd: widget.cwd,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: active == null
                    ? Center(
                        child: FilledButton.icon(
                          onPressed: () => widget.controller.createTab(
                            scopeKey: widget.scopeKey,
                            cwd: widget.cwd,
                          ),
                          icon: const Icon(Icons.terminal_rounded),
                          label: Text(l10n.newTerminalTabAction),
                        ),
                      )
                    : Container(
                        color: palette.background,
                        child: TerminalView(
                          active.terminal,
                          controller: active.xtermController,
                          focusNode: _focusNode,
                          autofocus: true,
                          theme: palette,
                          textStyle: TerminalStyle(
                            fontFamily: 'monospace',
                            fontSize: widget.controller.fontSize,
                          ),
                          onSecondaryTapDown: (_, _) =>
                              _copySelection(active, l10n),
                        ),
                      ),
              ),
              if (active != null)
                TerminalExtraKeysBar(
                  terminal: active.terminal,
                  modifiers: _modifiers,
                  onSendRaw: active.writeInput,
                ),
            ],
          ),
        );
      },
    );
  }
}
