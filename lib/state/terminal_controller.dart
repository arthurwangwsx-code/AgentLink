import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:xterm/xterm.dart';

import '../domain/host_profile.dart';
import '../remote/remote_fs_service.dart';
import '../transport/chat_transport.dart';
import 'connection_controller.dart';

enum TerminalTabStatus { connecting, connected, disconnected, closed }

class TerminalTabSession {
  final String id;
  final String scopeKey;
  final String cwd;
  String title;
  final Terminal terminal;
  final TerminalController xtermController;

  PtyChannel? _channel;
  StreamSubscription<Uint8List>? _stdoutSub;
  StreamSubscription<Uint8List>? _stderrSub;
  TerminalTabStatus status = TerminalTabStatus.connecting;
  String? errorMessage;
  int _cols = 80;
  int _rows = 24;

  TerminalTabSession({
    required this.id,
    required this.scopeKey,
    required this.cwd,
    required this.title,
  }) : terminal = Terminal(maxLines: 5000),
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
  }) async {
    await detachChannel();
    _channel = channel;
    status = TerminalTabStatus.connected;
    errorMessage = null;

    terminal.onOutput = writeInput;
    terminal.onResize = (w, h, _, _) => resize(w, h);
    channel.resize(_cols, _rows);

    _stdoutSub = channel.stdout.listen((chunk) {
      terminal.write(utf8.decode(chunk, allowMalformed: true));
    });
    _stderrSub = channel.stderr.listen((chunk) {
      terminal.write(utf8.decode(chunk, allowMalformed: true));
    });

    // Bootstrap into the workspace directory (reattaching tmux when available).
    final quotedCwd = posixShellQuote(cwd);
    final tmuxName = _safeTmuxName(id);
    final initCmd = preferTmux
        ? 'if command -v tmux >/dev/null 2>&1; then tmux new-session -A -s $tmuxName -c $quotedCwd; else cd $quotedCwd && clear; fi\n'
        : 'cd $quotedCwd && clear\n';
    writeInput(initCmd);

    unawaited(
      channel.done.then((_) {
        if (identical(_channel, channel)) {
          _channel = null;
          if (status != TerminalTabStatus.closed) {
            status = TerminalTabStatus.disconnected;
            terminal.write('\r\n\x1b[90m[Session disconnected]\x1b[0m\r\n');
            onStateChanged();
          }
        }
      }, onError: (_) {}),
    );
    onStateChanged();
  }

  Future<void> detachChannel() async {
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      await ch.close();
    }
  }

  Future<void> closeForever() async {
    status = TerminalTabStatus.closed;
    writeInput('exit\n');
    await detachChannel();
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
  final Map<String, List<TerminalTabSession>> _tabsByScope = {};
  final Map<String, String> _activeTabByScope = {};
  bool preferTmux = true;
  double fontSize = 13.0;
  int _seq = 0;

  WorkspaceTerminalController({required this.connection});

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

  void setFontSize(double value) {
    final clamped = value.clamp(10.0, 22.0);
    if (clamped == fontSize) return;
    fontSize = clamped;
    notifyListeners();
  }

  void setPreferTmux(bool value) {
    if (preferTmux == value) return;
    preferTmux = value;
    notifyListeners();
  }

  void selectTab(String scopeKey, String tabId) {
    _activeTabByScope[scopeKey] = tabId;
    notifyListeners();
  }

  Future<TerminalTabSession?> ensureTab({
    required String scopeKey,
    required String cwd,
  }) async {
    final existing = _tabsByScope[scopeKey];
    if (existing != null && existing.isNotEmpty) {
      final active = activeTabForScope(scopeKey)!;
      if (active.status == TerminalTabStatus.disconnected) {
        await reconnectTab(active);
      }
      return active;
    }
    return createTab(scopeKey: scopeKey, cwd: cwd);
  }

  Future<TerminalTabSession?> createTab({
    required String scopeKey,
    required String cwd,
  }) async {
    final tabs = _tabsByScope.putIfAbsent(scopeKey, () => []);
    final index = ++_seq;
    final tab = TerminalTabSession(
      id: 't$index',
      scopeKey: scopeKey,
      cwd: cwd.trim().isEmpty ? '/' : cwd.trim(),
      title: 'Shell ${tabs.length + 1}',
    );
    tabs.add(tab);
    _activeTabByScope[scopeKey] = tab.id;
    notifyListeners();
    await reconnectTab(tab);
    return tab;
  }

  Future<void> reconnectTab(TerminalTabSession tab) async {
    final host = connection.verifiedHost;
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
        AuthCredential.password(connection.currentPassword),
        cols: 80,
        rows: 24,
      );
      await tab.attach(
        pty,
        onStateChanged: notifyListeners,
        preferTmux: preferTmux,
      );
    } catch (e) {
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
    notifyListeners();
  }

  Future<void> closeAll() async {
    final all = _tabsByScope.values.expand((e) => e).toList();
    _tabsByScope.clear();
    _activeTabByScope.clear();
    for (final tab in all) {
      await tab.closeForever();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(closeAll());
    super.dispose();
  }
}
