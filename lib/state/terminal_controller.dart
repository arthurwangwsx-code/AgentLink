import 'session_terminal.dart';
import '../remote/remote_tools.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xterm/xterm.dart';

import '../remote/remote_fs_service.dart';
import '../transport/chat_transport.dart';
import 'connection_controller.dart';

enum TerminalTabStatus { connecting, connected, disconnected, closed }

class TerminalTabSession {
  final String id;
  final String scopeKey;
  final String? hostKey;
  final String cwd;
  final unread = ValueNotifier(false);
  String title;
  final SessionTerminal terminal;
  final TerminalController xtermController;

  PtyChannel? _channel;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  TerminalTabStatus status = TerminalTabStatus.connecting;
  String? errorMessage;
  int generation = 0;
  bool restoring = false;
  int _cols = 80;
  int _rows = 24;

  TerminalTabSession({
    required this.id,
    required this.scopeKey,
    this.hostKey,
    required this.cwd,
    required this.title,
  }) : terminal = SessionTerminal(),
       xtermController = TerminalController();

  bool get isConnected => status == TerminalTabStatus.connected;

  void writeInput(String text) {
    final ch = _channel;
    if (ch == null || status != TerminalTabStatus.connected) return;
    try {
      ch.write(Uint8List.fromList(utf8.encode(text)));
    } catch (_) {}
  }

  void resize(int cols, int rows) {
    _cols = cols.clamp(20, 400);
    _rows = rows.clamp(5, 200);
    _channel?.resize(_cols, _rows);
  }

  Future<void> attach(
    PtyChannel channel, {
    required VoidCallback onStateChanged,
    bool preferTmux = true,
    bool hideStatus = false,
  }) async {
    terminal.directory = null;
    terminal.atShell = null;
    final attempt = generation;
    await detachChannel();
    if (attempt != generation || status == TerminalTabStatus.closed) {
      await channel.close();
      return;
    }
    _channel = channel;
    status = TerminalTabStatus.connected;
    errorMessage = null;

    terminal.onOutput = writeInput;
    terminal.onResize = (w, h, _, _) => resize(w, h);
    channel.resize(_cols, _rows);

    void disconnected([Object? error]) {
      if (!identical(_channel, channel)) return;
      _channel = null;
      if (status == TerminalTabStatus.closed) return;
      status = TerminalTabStatus.disconnected;
      terminal.write('\r\n[Session disconnected]\r\n');
      onStateChanged();
    }

    StreamSubscription<String> listen(Stream<Uint8List> stream) => stream
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(
          (text) {
            if (identical(_channel, channel)) {
              terminal.write(text);
              unread.value = true;
            }
          },
          onError: (Object e) {
            disconnected(e);
            unawaited(channel.close());
          },
        );
    _stdoutSub = listen(channel.stdout);
    _stderrSub = listen(channel.stderr);

    // Bootstrap into the workspace directory (reattaching tmux when available).
    final quotedCwd = posixShellQuote(cwd);
    final tmuxName = _safeTmuxName(id);
    final target = posixShellQuote('=$tmuxName');
    final start = hideStatus
        ? 'tmux new-session -d -s $tmuxName -c $quotedCwd && tmux set-option -t $tmuxName status off && tmux attach-session -t $target'
        : 'tmux new-session -A -s $tmuxName -c $quotedCwd';
    final initCmd = restoring && preferTmux
        ? 'if command -v tmux >/dev/null 2>&1; then tmux attach-session -t $target || echo "Session unavailable. Open + for a new session."; else cd $quotedCwd && echo "Plain shell (no tmux)"; fi\n'
        : preferTmux
        ? 'if command -v tmux >/dev/null 2>&1; then $start; else cd $quotedCwd && clear; fi\n'
        : 'cd $quotedCwd && clear\n';
    writeInput(initCmd);
    restoring = preferTmux;

    unawaited(
      channel.done.then<void>((_) => disconnected(), onError: disconnected),
    );
    onStateChanged();
  }

  Future<void> detachChannel() async {
    final ch = _channel;
    _channel = null;
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
    if (ch != null) {
      await ch.close();
    }
  }

  Future<void> closeForever() async {
    ++generation;
    status = TerminalTabStatus.closed;
    // Closing the local channel must never type into a running program.
    await detachChannel();
    unread.dispose();
    xtermController.dispose();
  }

  static String _safeTmuxName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'acf_${cleaned.length > 24 ? cleaned.substring(0, 24) : cleaned}';
  }
}

/// Manages multi-tab SSH PTY terminal sessions scoped to conversations/hosts.
class WorkspaceTerminalController extends ChangeNotifier {
  final ConnectionController connection;
  late final tools = RemoteTools(connection);
  void resumeHost(String key) {
    for (final scope in _tabsByScope.keys.toList()) {
      final active = activeTabForScope(scope);
      if (active != null &&
          active.hostKey == key &&
          active.status == TerminalTabStatus.disconnected) {
        unawaited(reconnectTab(active));
      }
    }
  }

  void rename(TerminalTabSession tab, String title) {
    if (title.trim().isEmpty || tab.status == TerminalTabStatus.closed) return;
    tab.title = title.trim();
    _remember(tab.scopeKey, tab.hostKey);
    notifyListeners();
  }

  final Map<String, List<TerminalTabSession>> _tabsByScope = {};
  final Map<String, String> _activeTabByScope = {};
  bool preferTmux = true;
  double fontSize = 13.0;
  SharedPreferences? _prefs;
  String? _key(String scope, String? hostKey) {
    final host = connection.resolveHost(hostKey ?? '__unbound__');
    return host == null
        ? null
        : 'terminal.v1.${jsonEncode([host.hostKey, host.fingerprint, scope])}';
  }

  void _remember(String scope, String? hostKey) {
    final key = _key(scope, hostKey);
    if (key == null || _prefs == null) return;
    final tabs = tabsForScope(scope);
    unawaited(
      _prefs!.setStringList(key, [
        for (final tab in tabs)
          if (tab.hostKey == hostKey)
            jsonEncode([
              tab.id,
              tab.cwd,
              tab.title,
              tab.id == _activeTabByScope[scope],
            ]),
      ]),
    );
  }

  final _random = Random.secure();

  WorkspaceTerminalController({required this.connection});

  Iterable<TerminalTabSession> get allTabs =>
      _tabsByScope.values.expand((tabs) => tabs);

  List<TerminalTabSession> tabsForScope(String scopeKey) =>
      List.unmodifiable(_tabsByScope[scopeKey] ?? const []);

  TerminalTabSession? activeTabForScope(String scopeKey) {
    final tabs = _tabsByScope[scopeKey];
    if (tabs == null || tabs.isEmpty) return null;
    final activeId = _activeTabByScope[scopeKey];
    for (final tab in tabs) {
      if (tab.id == activeId) return tab;
    }
    return tabs.first;
  }

  Brightness? modeFor(String key) =>
      switch (_prefs?.getString('term.mode.$key')) {
        'light' => Brightness.light,
        'auto' => null,
        _ => Brightness.dark,
      };
  void setMode(String key, Brightness? mode) {
    unawaited(_prefs?.setString('term.mode.$key', mode?.name ?? 'auto'));
  }

  void setFontSize(double value) {
    final clamped = value.clamp(10.0, 22.0);
    if (clamped == fontSize) return;
    fontSize = clamped;
    unawaited(_prefs?.setDouble('term.size', clamped));
    notifyListeners();
  }

  void setPreferTmux(bool value) {
    if (preferTmux == value) return;
    preferTmux = value;
    unawaited(_prefs?.setBool('term.tmux', value));
    notifyListeners();
  }

  void selectTab(String scopeKey, String tabId) {
    _activeTabByScope[scopeKey] = tabId;
    final tab = activeTabForScope(scopeKey);
    if (tab == null) return;
    _remember(scopeKey, tab.hostKey);
    if (tab.status == TerminalTabStatus.disconnected) {
      unawaited(reconnectTab(tab));
    }
    notifyListeners();
  }

  void restoreTabs(String scopeKey, String? hostKey) {
    if (_prefs == null) return;
    final key = _key(scopeKey, hostKey);
    if (key != null && !_tabsByScope.containsKey(scopeKey)) {
      final restored = <TerminalTabSession>[];
      for (final row in _prefs!.getStringList(key) ?? <String>[]) {
        try {
          final data = jsonDecode(row) as List;
          if (!RegExp(r'^[a-zA-Z0-9_-]{24}$').hasMatch(data[0] as String)) {
            continue;
          }
          final tab =
              TerminalTabSession(
                  id: data[0],
                  scopeKey: scopeKey,
                  hostKey: hostKey,
                  cwd: data[1],
                  title: data[2],
                )
                ..restoring = true
                ..status = TerminalTabStatus.disconnected;
          restored.add(tab);
          if (data[3] == true) _activeTabByScope[scopeKey] = tab.id;
        } on Object {
          continue;
        }
      }
      if (restored.isNotEmpty) _tabsByScope[scopeKey] = restored;
    }
  }

  Future<TerminalTabSession?> ensureTab({
    required String scopeKey,
    required String cwd,
    String? hostKey,
  }) async {
    hostKey ??= connection.verifiedHost?.hostKey;
    if (_prefs == null) {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      fontSize = (prefs.getDouble('term.size') ?? 13.0).clamp(10.0, 22.0);
      preferTmux = prefs.getBool('term.tmux') ?? true;
    }
    restoreTabs(scopeKey, hostKey);
    final existing = _tabsByScope[scopeKey];
    if (existing != null && existing.isNotEmpty) {
      final active = activeTabForScope(scopeKey)!;
      if (active.status == TerminalTabStatus.disconnected &&
          _prefs?.getString('terminal.nav.resume') != 'off') {
        await reconnectTab(active);
      }
      return active;
    }
    return createTab(scopeKey: scopeKey, cwd: cwd, hostKey: hostKey);
  }

  Future<TerminalTabSession?> createTab({
    required String scopeKey,
    required String cwd,
    String? hostKey,
  }) async {
    final tabs = _tabsByScope.putIfAbsent(scopeKey, () => []);
    final id = base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
    var number = 1;
    while (tabs.any((t) => t.title == 'Shell $number')) {
      number++;
    }
    final tab = TerminalTabSession(
      id: id,
      scopeKey: scopeKey,
      hostKey: hostKey ?? connection.verifiedHost?.hostKey,
      cwd: cwd.trim().isEmpty ? '/' : cwd.trim(),
      title: 'Shell $number',
    );
    tabs.add(tab);
    _activeTabByScope[scopeKey] = tab.id;
    _remember(scopeKey, tab.hostKey);
    notifyListeners();
    await reconnectTab(tab);
    return tab;
  }

  Future<void> reconnectTab(TerminalTabSession tab) async {
    if (tab.status == TerminalTabStatus.closed) return;
    final generation = ++tab.generation;
    final host = connection.resolveHost(tab.hostKey ?? '__unbound__');
    if (host == null) {
      tab.status = TerminalTabStatus.disconnected;
      tab.errorMessage = 'No verified SSH host';
      notifyListeners();
      return;
    }
    final transport = connection.transports.resolve(host.transport);
    if (transport is! PtyCapableTransport) {
      tab.status = TerminalTabStatus.disconnected;
      tab.errorMessage = 'Transport does not support PTY';
      notifyListeners();
      return;
    }
    tab.status = TerminalTabStatus.connecting;
    tab.errorMessage = null;
    notifyListeners();
    try {
      final pty = await (transport as PtyCapableTransport).openShellPty(
        host,
        await connection.credentialForHost(host),
        cols: 80,
        rows: 24,
      );
      if (tab.status == TerminalTabStatus.closed ||
          generation != tab.generation ||
          connection.resolveHost(host.hostKey) == null) {
        await pty.close();
        return;
      }
      await tab.attach(
        pty,
        onStateChanged: notifyListeners,
        preferTmux: preferTmux,
        hideStatus: _prefs?.getBool('term.hideStatus') ?? true,
      );
    } catch (e) {
      if (generation != tab.generation) return;
      tab.status = TerminalTabStatus.disconnected;
      tab.errorMessage = e.toString();
      tab.terminal.write('\r\n\x1b[31m[Terminal error: $e]\x1b[0m\r\n');
      notifyListeners();
    }
  }

  Future<void> closeTab(String scopeKey, String tabId) async {
    final tabs = _tabsByScope[scopeKey];
    if (tabs == null) return;
    final idx = tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    final removed = tabs.removeAt(idx);
    await removed.closeForever();
    if (_activeTabByScope[scopeKey] == tabId) {
      if (tabs.isNotEmpty) {
        _activeTabByScope[scopeKey] = tabs.last.id;
      } else {
        _activeTabByScope.remove(scopeKey);
      }
    }
    _remember(scopeKey, removed.hostKey);
    notifyListeners();
  }

  Future<void> closeAll() async {
    final all = _tabsByScope.values.expand((e) => e).toList();
    _tabsByScope.clear();
    _activeTabByScope.clear();
    notifyListeners();
    await Future.wait(all.map((tab) => tab.closeForever()));
  }

  @override
  void dispose() {
    tools.dispose();
    unawaited(closeAll());
    super.dispose();
  }
}
