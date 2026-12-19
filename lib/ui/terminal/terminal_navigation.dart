part of 'terminal_page.dart';

class TerminalWorkspaceCoordinator {
  final recent = <String>[];
  final order = <String>[];
  int request = 0;
  void visit(String? id) {
    if (id == null) return;
    recent
      ..remove(id)
      ..insert(0, id);
  }

  List<TerminalTabSession> sorted(
    Iterable<TerminalTabSession> source,
    List<String> pins,
  ) {
    final tabs = source.toList();
    final ids = tabs.map((t) => t.id).toSet();
    order.removeWhere((id) => !ids.contains(id));
    recent.removeWhere((id) => !ids.contains(id));
    order.addAll(ids.difference(order.toSet()));
    int rank(String id) =>
        pins.contains(id) ? pins.indexOf(id) : pins.length + order.indexOf(id);
    return tabs..sort((a, b) => rank(a.id).compareTo(rank(b.id)));
  }
}

extension _Navigation on _TerminalPageState {
  WorkspaceTerminalController get ctrl => widget.controller;
  String tr(String cn, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? cn : en;
  List<String> get pins => prefs.store?.getStringList('terminal.pins') ?? [];
  String label(TerminalTabSession t) =>
      ctrl.connection.hostDisplayLabel(t.hostKey) ?? 'SSH';
  void _keyboard(bool enhanced) {
    final hide = _focusNode.hasFocus;
    switchMode(TouchMode.read);
    if (!hide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (enhanced) {
          _focusNode.requestFocus();
        } else {
          view.currentState?.requestKeyboard();
        }
      });
    }
  }

  void _activate(TerminalTabSession t) {
    if (!ctrl.allTabs.contains(t) || t.hostKey == null) return;
    nav.request++;
    _bind(t.hostKey!, t.scopeKey, t.cwd);
    prefs.pulse();
    ctrl.selectTab(t.scopeKey, t.id);
  }

  Future<void> _new({
    TerminalTabSession? source,
    String? host,
    bool here = false,
  }) async {
    final connection = ctrl.connection;
    final key = host ?? source?.hostKey ?? _hostKey;
    final h = connection.resolveHost(key);
    if (h == null) {
      await _sessions();
      return;
    }
    final token = ++nav.request;
    final scope = host != null ? 'host/$key' : source?.scopeKey ?? _scope;
    final cwd =
        (here ? source?.terminal.directory : null) ??
        source?.cwd ??
        (host != null ? h.defaultCwd : _cwd);
    if (source?.isConnected != true &&
        !connection.connectedHosts.any((e) => e.hostKey == key)) {
      final ok = await connection.autoReconnectHost(
        key,
        force: true,
        resumeAgent: false,
      );
      if (!mounted || token != nav.request) return;
      if (!ok) {
        prefs.pulse(HapticKind.press);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('连接失败，请检查主机凭据和指纹', 'Check credentials and host fingerprint'),
            ),
            action: SnackBarAction(
              label: tr('重试', 'Retry'),
              onPressed: () => _new(host: key),
            ),
          ),
        );
        return;
      }
    }
    if (host != null) {
      ctrl.restoreTabs(scope, key);
    }
    final previous = ctrl.activeTabForScope(_scope);
    _bind(key, scope, cwd.isEmpty ? '/' : cwd);
    final tab = await ctrl.createTab(hostKey: key, scopeKey: scope, cwd: _cwd);
    if (!mounted || token != nav.request) return;
    if (tab?.isConnected == true) {
      prefs.pulse();
    } else if (previous != null && previous.hostKey != key) {
      _activate(previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('终端连接失败', 'Terminal connection failed'))),
      );
    }
  }

  void _add() {
    final current = ctrl.activeTabForScope(_scope);
    if (current == null || _pref('plus') == 'pick') {
      _sessions();
      return;
    }
    if (_pref('plus') == 'resume') {
      for (final id in nav.recent.skip(1)) {
        for (final t in ctrl.allTabs) {
          if (t.id == id && t.hostKey == _hostKey) {
            _activate(t);
            return;
          }
        }
      }
    }
    _new(source: current, here: _pref('cwd') == 'here');
  }

  Future<void> _sessions() async {
    _focusNode.unfocus();
    final current = ctrl.activeTabForScope(_scope);
    final connection = ctrl.connection;
    var query = '';
    final hosts = {
      ...connection.savedHosts,
      for (final h in connection.connectedHosts) h.hostKey: h,
    };
    final ordered = hosts.values.toList();
    int rank(String key) {
      final list = ctrl.allTabs.where((t) => t.hostKey == key);
      if (list.any((t) => pins.contains(t.id))) return -1;
      final index = nav.recent.indexWhere((id) => list.any((t) => t.id == id));
      return index < 0 ? nav.recent.length : index;
    }

    ordered.sort((a, b) => rank(a.hostKey).compareTo(rank(b.hostKey)));
    final action = await adaptiveSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => FractionallySizedBox(
        heightFactor: .78,
        child: StatefulBuilder(
          builder: (c, refresh) {
            Widget row(
              IconData icon,
              String title,
              VoidCallback fn, {
              String? detail,
            }) => ListTile(
              leading: PlatformIcon(icon),
              title: Text(title),
              subtitle: detail == null
                  ? null
                  : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.pop(c, fn),
            );
            bool match(String s) => s.toLowerCase().contains(query);
            return ListView(
              padding: EdgeInsets.fromLTRB(
                12,
                16,
                12,
                MediaQuery.viewInsetsOf(c).bottom + 16,
              ),
              children: [
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const PlatformIcon(Icons.search),
                    hintText: tr('搜索会话与主机', 'Search sessions & hosts'),
                  ),
                  onChanged: (v) =>
                      refresh(() => query = v.trim().toLowerCase()),
                ),
                if (current != null && query.isEmpty) ...[
                  row(
                    Icons.add,
                    tr('当前主机新建', 'New shell'),
                    () => _new(source: current),
                    detail: current.cwd,
                  ),
                  row(
                    Icons.folder_outlined,
                    tr('在当前目录新建', 'New in current directory'),
                    () => _new(source: current, here: true),
                    detail: current.terminal.directory ?? current.cwd,
                  ),
                ],
                ListTile(title: Text(tr('已有会话', 'Sessions'))),
                for (final t in ctrl.allTabs)
                  if (match('${label(t)} ${t.title} ${t.cwd}'))
                    row(
                      t == current
                          ? Icons.check
                          : t.isConnected
                          ? Icons.terminal
                          : Icons.refresh,
                      '${label(t)} · ${t.title}',
                      () => _activate(t),
                      detail: t.cwd,
                    ),
                ListTile(
                  title: Text(tr('已配置主机 · 新建', 'Saved hosts · New shell')),
                ),
                for (final h in ordered)
                  if (match(h.displayLabel))
                    row(
                      connection.connectedHosts.any(
                            (v) => v.hostKey == h.hostKey,
                          )
                          ? Icons.cloud_done
                          : Icons.cloud_outlined,
                      h.displayLabel,
                      () => _new(host: h.hostKey),
                      detail: h.user,
                    ),
                row(Icons.add_to_queue, tr('添加主机', 'Add host'), () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => HostConnectionPage(
                        connection: connection,
                        chatRunning: false,
                        editorOnly: true,
                        addNew: true,
                        saveOnly: true,
                        onOpenAgent: (_) {},
                      ),
                    ),
                  );
                  if (mounted) await _sessions();
                }),
                row(
                  Icons.settings,
                  tr('修改加号默认行为', 'Change default action'),
                  () => _settings(),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (mounted) action?.call();
  }

  Future<void> _close(List<TerminalTabSession> targets) async {
    if (targets.isEmpty) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          tr('关闭 ${targets.length} 个标签？', 'Close ${targets.length} tabs?'),
        ),
        content: Text(
          tr(
            '断开本地通道，非 tmux 任务可能中断。',
            'Disconnect local channels. Jobs outside tmux may stop.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(MaterialLocalizations.of(c).closeButtonLabel),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    final active = ctrl.activeTabForScope(_scope);
    if (targets.contains(active)) {
      final rest = ctrl.allTabs.where((t) => !targets.contains(t)).toList();
      if (rest.isNotEmpty) {
        _activate(
          rest.firstWhere(
            (t) =>
                nav.recent
                    .where((id) => rest.any((r) => r.id == id))
                    .firstOrNull ==
                t.id,
            orElse: () => rest.first,
          ),
        );
      }
    }
    final controller = ctrl;
    for (final t in targets) {
      await controller.closeTab(t.scopeKey, t.id);
    }
  }

  Future<void> _manage(TerminalTabSession t) async {
    prefs.pulse(HapticKind.threshold);
    final pinned = pins.contains(t.id);
    final actions = <String, VoidCallback>{
      tr('重命名', 'Rename'): () async {
        var name = t.title;
        final value = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            content: TextFormField(
              initialValue: name,
              maxLength: 48,
              autofocus: true,
              onChanged: (v) => name = v,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, name),
                child: Text(tr('保存', 'Save')),
              ),
            ],
          ),
        );
        if (mounted && value != null) ctrl.rename(t, value);
      },
      pinned ? tr('取消固定', 'Unpin') : tr('固定标签', 'Pin'): () async {
        final ids = pins;
        if (pinned) {
          ids.remove(t.id);
        } else {
          ids.add(t.id);
        }
        await prefs.store?.setStringList('terminal.pins', ids);
        changed();
      },
      tr('在此主机新建', 'New shell'): () => _new(source: t),
      tr('在相同目录新建', 'Duplicate directory'): () => _new(source: t, here: true),
      tr('搜索输出', 'Search output'): () {
        _activate(t);
        _search(t);
      },
      if (!t.isConnected) tr('重新连接', 'Reconnect'): () => _activate(t),
      tr('关闭标签', 'Close tab'): () => _close([t]),
      tr('关闭其他未固定标签', 'Close other unpinned tabs'): () => _close(
        ctrl.allTabs.where((v) => v != t && !pins.contains(v.id)).toList(),
      ),
    };
    final fn = await adaptiveSheet<VoidCallback>(
      context: context,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text('${label(t)} · ${t.title}'),
            subtitle: Text(
              '${t.status.name} · ${t.terminal.directory ?? t.cwd}',
            ),
          ),
          for (final a in actions.entries)
            ListTile(
              title: Text(a.key),
              onTap: () => Navigator.pop(c, a.value),
            ),
        ],
      ),
    );
    if (mounted && ctrl.allTabs.contains(t)) fn?.call();
  }

  Widget _bar(TerminalTabSession? active, Widget menu, bool enhanced) {
    final tabs = nav.sorted(ctrl.allTabs, pins);
    Widget button(
      IconData icon,
      String tip,
      VoidCallback tap,
      VoidCallback hold, {
      Key? key,
    }) => IconButton(
      key: key,
      tooltip: tip,
      icon: PlatformIcon(icon, size: UiMetrics.action),
      onPressed: tap,
      onLongPress: () {
        prefs.pulse(HapticKind.threshold);
        hold();
      },
    );
    return LayoutBuilder(
      builder: (c, size) {
        final wide =
            size.maxWidth >= 600 && prefs.layout != '极简' ||
            size.maxWidth >= 420 && prefs.layout == '专业';
        return Row(
          children: [
            button(
              Icons.arrow_back_ios_new,
              MaterialLocalizations.of(context).backButtonTooltip,
              () => Navigator.maybePop(context),
              _sessions,
            ),
            Expanded(
              child: SingleChildScrollView(
                key: const Key('terminalSessionsButton'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in tabs)
                      _SessionChip(
                        key: ValueKey(t.id),
                        tab: t,
                        selected: t == active,
                        pinned: pins.contains(t.id),
                        follow: _pref('follow') != 'off',
                        badge: _pref('badge') != 'off',
                        title: switch (_pref('label')) {
                          'host' => label(t),
                          'full' => '${label(t)} · ${t.title}',
                          _ =>
                            '${label(t)} · ${t.title.replaceFirst(RegExp(r"^Shell "), "")}',
                        },
                        onTap: () => t == active ? _sessions() : _activate(t),
                        hold: () => _manage(t),
                        close:
                            _pref('close') == 'all' ||
                                (_pref('close') == 'active' && t == active)
                            ? () => _close([t])
                            : null,
                      ),
                  ],
                ),
              ),
            ),
            if (wide || (size.maxWidth >= 365 && prefs.layout != "极简"))
              button(
                Icons.open_with,
                tr('方向操作', 'Navigation'),
                () => switchMode(
                  mode == TouchMode.read
                      ? TouchMode.navigation
                      : TouchMode.read,
                ),
                () => switchMode(TouchMode.arrows),
              ),
            if (wide)
              button(
                Icons.keyboard,
                tr('键盘', 'Keyboard'),
                () => _keyboard(enhanced),
                toggle,
              ),
            GestureDetector(
              onLongPress: () {
                prefs.pulse(HapticKind.threshold);
                if (deck) {
                  switchMode(TouchMode.read);
                } else {
                  toggle();
                }
              },
              child: menu,
            ),
            button(
              Icons.add,
              tr('新建 · 长按选择主机', 'New · Hold for hosts'),
              _add,
              _sessions,
              key: const Key('terminalAddTab'),
            ),
            button(
              Icons.settings_outlined,
              tr('终端设置', 'Terminal settings'),
              () => _settings(),
              () => _settings(quick: true),
              key: const Key('terminalSettings'),
            ),
          ],
        );
      },
    );
  }
}

class _SessionChip extends StatefulWidget {
  const _SessionChip({
    super.key,
    required this.tab,
    required this.selected,
    required this.pinned,
    required this.follow,
    required this.badge,
    required this.title,
    required this.onTap,
    required this.hold,
    required this.close,
  });
  final TerminalTabSession tab;
  final bool selected, pinned, follow, badge;
  final String title;
  final VoidCallback onTap, hold;
  final VoidCallback? close;
  @override
  State<_SessionChip> createState() => _ChipState();
}

class _ChipState extends State<_SessionChip> {
  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(_SessionChip old) {
    super.didUpdateWidget(old);
    if (old.selected && !widget.selected) {
      widget.tab.unread.value = false;
    }
    if (old.selected != widget.selected ||
        old.pinned != widget.pinned ||
        old.follow != widget.follow) {
      reveal();
    }
  }

  void reveal() {
    final wasActive = widget.selected;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (wasActive && widget.selected) widget.tab.unread.value = false;
      if (widget.follow && widget.selected) {
        Scrollable.ensureVisible(
          context,
          alignment: .5,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final online = widget.tab.isConnected;
    return Semantics(
      selected: widget.selected,
      label: widget.tab.status.name,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: Material(
          color: widget.selected
              ? colors.primaryContainer
              : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: widget.onTap,
            onLongPress: widget.hold,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: Row(
                children: [
                  PlatformIcon(
                    online
                        ? Icons.terminal
                        : widget.tab.status == TerminalTabStatus.connecting
                        ? Icons.sync
                        : Icons.link_off,
                    size: 16,
                    color: online ? colors.primary : colors.error,
                  ),
                  if (widget.pinned)
                    const PlatformIcon(Icons.push_pin, size: 13),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 142),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: widget.selected
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: widget.selected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                      ),
                    ),
                  ),
                  if (!widget.selected && widget.badge)
                    ValueListenableBuilder(
                      valueListenable: widget.tab.unread,
                      builder: (_, on, child) => on
                          ? const Icon(Icons.circle, size: 8)
                          : const SizedBox.shrink(),
                    ),
                  if (widget.close != null)
                    IconButton(
                      onPressed: widget.close,
                      icon: const PlatformIcon(Icons.close_rounded, size: 18),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
