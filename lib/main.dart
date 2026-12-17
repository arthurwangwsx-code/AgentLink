import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'link.dart';

void main() => runApp(const AgentChatApp());

class AgentChatApp extends StatelessWidget {
  const AgentChatApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Agent Chat Flutter',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff385bd6),
      brightness: Brightness.light,
      useMaterial3: true,
    ),
    darkTheme: ThemeData(
      colorSchemeSeed: const Color(0xff8aa4ff),
      brightness: Brightness.dark,
      useMaterial3: true,
    ),
    home: const ChatHome(),
  );
}

class _Message {
  final bool user;
  String body;
  _Message(this.user, this.body);
}

class _Conversation {
  final String title;
  final List<_Message> entries = [];
  String draft = '';
  _Conversation(this.title);
}

class ChatHome extends StatefulWidget {
  const ChatHome({super.key});
  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> with WidgetsBindingObserver {
  final _host = TextEditingController(),
      _port = TextEditingController(text: '22');
  final _user = TextEditingController(), _password = TextEditingController();
  final _pinText = TextEditingController(), _input = TextEditingController();
  final _exe = TextEditingController(), _cwd = TextEditingController();
  final _scroll = ScrollController();
  final _saved = <String, HostTarget>{};
  final _conversations = <String, _Conversation>{};
  final _candidates = <AgentTarget>[];
  HostTarget? _checked;
  AgentTarget? _agent;
  AcpChat? _link;
  String? _observed, _error;
  String _phase = 'offline', _active = '';
  int _tab = 0, _revision = 0;
  bool _busy = false, _running = false, _manual = false;
  Timer? _flush;
  String _pending = '';
  String _t(String zh, String en) =>
      View.of(context).platformDispatcher.locale.languageCode == 'zh' ? zh : en;
  List<_Message> get _entries => _conversations[_active]?.entries ?? const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('verifiedHosts') ?? const [];
      for (final item in list) {
        final host = HostTarget.fromJson(
          jsonDecode(item) as Map<String, dynamic>,
        );
        _saved[_key(host)] = host;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  String _key(HostTarget h) => '${h.host}:${h.port}/${h.user}';
  HostTarget get _target => HostTarget(
    _host.text.trim(),
    int.tryParse(_port.text) ?? 0,
    _user.text.trim(),
    _pinText.text.trim(),
  );
  bool get _valid {
    final target = _target;
    return RegExp(r'^[a-zA-Z0-9_.:-]{1,253}$').hasMatch(target.host) &&
        RegExp(r'^[a-zA-Z0-9_.@-]{1,128}$').hasMatch(target.user) &&
        target.port > 0 &&
        target.port <= 65535;
  }

  void _invalidate() {
    ++_revision;
    _link?.close();
    _link = null;
    _checked = null;
    _agent = null;
    _observed = null;
    _error = null;
    _phase = 'offline';
    _busy = false;
    _candidates.clear();
  }

  void _changed({bool clearPin = false}) {
    if (clearPin) {
      _pinText.clear();
      _password.clear();
    }
    setState(_invalidate);
  }

  String _explain(String stage) => switch (stage) {
    'offline' => _t('尚未连接', 'Not connected'),
    'fingerprint' => _t('核对主机指纹中…', 'Checking host fingerprint…'),
    'network' => _t(
      '无法连接 SSH。检查 Tailscale、主机地址及端口。',
      'SSH unreachable. Check Tailscale, the host and port.',
    ),
    'handshake' => _t('SSH 握手失败，尚未完成验证。', 'SSH handshake did not complete.'),
    'unverified' => _t(
      '核对下方指纹后，填入你从可信渠道取得的指纹。',
      'Compare below and enter the fingerprint from a trusted source.',
    ),
    'mismatch' => _t(
      '主机指纹不匹配。登录凭据未发送。',
      'Host fingerprint mismatch. Credentials were not sent.',
    ),
    'authentication' => _t(
      'SSH 登录未通过。请在手机上检查用户名和密码。',
      'SSH sign-in failed. Check your username and password on this device.',
    ),
    'ssh' => _t('SSH 已验证', 'SSH verified'),
    'discovering' => _t('正在查找已安装的 Agent…', 'Finding installed agents…'),
    'discovery' => _t(
      '探测没有完成。可重试或手动指定路径。',
      'Discovery failed. Retry or configure the path manually.',
    ),
    'agentConnecting' => _t(
      '正在启动 Agent 并等待 ACP 握手…',
      'Starting the agent and waiting for ACP…',
    ),
    'agent' => _t(
      'Agent 没有就绪。检查它在主机上的登录、路径和 ACP 配置。',
      'Agent was not ready. Check its host sign-in, path and ACP configuration.',
    ),
    'online' => _t('Agent 在线', 'Agent online'),
    'stopped' => _t('远端确认已停止', 'Agent confirmed stop'),
    'unconfirmed' => _t(
      '结果未确认；不会重发。',
      'Result unconfirmed; nothing was resent.',
    ),
    _ => _t('连接未完成，请查看设置。', 'Connection incomplete. Check Settings.'),
  };
  void _catch(Object error, {String fallback = 'agent'}) {
    if (error is LinkIssue) {
      _error = error.stage;
      _observed = error.observed;
    } else {
      _error = fallback;
    }
  }

  Future<void> _probe(bool discover) async {
    if (!_valid || _busy) return;
    final target = _target, password = _password.text;
    if (discover && (target.fingerprint.isEmpty || password.isEmpty)) return;
    final rev = ++_revision;
    setState(() {
      _phase = discover ? 'discovering' : 'fingerprint';
      _busy = true;
      _error = null;
      _observed = null;
      _checked = null;
      _candidates.clear();
    });
    try {
      if (!discover) {
        await SshLink.check(target.pinned(''), null);
        return;
      }
      await SshLink.check(target, password);
      if (!mounted || rev != _revision) return;
      setState(() {
        _checked = target;
        _phase = 'ssh';
        _saved[_key(target)] = target;
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'verifiedHosts',
        _saved.values.map((x) => jsonEncode(x.toJson())).toList(),
      );
      final agents = await SshLink.discover(target, password);
      if (mounted && rev == _revision) {
        setState(() => _candidates.addAll(agents));
      }
    } catch (error) {
      if (mounted && rev == _revision) {
        setState(() {
          _phase = _checked == null ? 'offline' : 'ssh';
          _catch(error, fallback: 'discovery');
        });
      }
    } finally {
      if (mounted && rev == _revision) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  void _open(AgentTarget agent) {
    if (_running || _busy || _checked == null) return;
    try {
      agent.command;
    } catch (e) {
      setState(() {
        _catch(e);
      });
      return;
    }
    setState(() {
      if (_active.isNotEmpty) _conversations[_active]!.draft = _input.text;
      _link?.close();
      _link = null;
      _agent = agent;
      _tab = 0;
      _phase = 'ssh';
      _error = null;
      _active = '${_key(_checked!)}|${agent.executable}|${agent.cwd}';
      _input.text = _conversations
          .putIfAbsent(_active, () => _Conversation(agent.title))
          .draft;
    });
  }

  Future<void> _connect() async {
    final host = _checked, agent = _agent;
    if (host == null || agent == null) {
      setState(() => _tab = 1);
      return;
    }
    if (_busy || _running) return;
    final rev = ++_revision;
    setState(() {
      _busy = true;
      _phase = 'agentConnecting';
      _error = null;
    });
    try {
      final value = await SshLink.openAgent(host, _password.text, agent);
      if (!mounted || rev != _revision) {
        value.close();
        return;
      }
      setState(() {
        _link = value;
        _phase = 'online';
      });
    } catch (error) {
      if (mounted && rev == _revision) {
        setState(() {
          _phase = 'ssh';
          _catch(error);
        });
      }
    } finally {
      if (mounted && rev == _revision) setState(() => _busy = false);
    }
  }

  void _paint(_Message message) {
    if (!mounted || _pending.isEmpty) return;
    setState(() {
      message.body += _pending;
      _pending = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.position.extentAfter < 140) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final current = _link, written = _input.text.trim();
    final conversation = _conversations[_active];
    if (current == null ||
        current.closed ||
        written.isEmpty ||
        conversation == null ||
        _running) {
      return;
    }
    final answer = _Message(false, '');
    setState(() {
      _running = true;
      _error = null;
      _input.clear();
      conversation.entries.addAll([_Message(true, written), answer]);
    });
    try {
      await current.send(written, (text) {
        _pending += text;
        _flush ??= Timer(const Duration(milliseconds: 70), () {
          _flush = null;
          _paint(answer);
        });
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = 'ssh';
          _error = 'unconfirmed';
          _link = null;
        });
      }
    } finally {
      _flush?.cancel();
      _flush = null;
      _paint(answer);
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _stop() async {
    final replied = await _link?.cancel() ?? false;
    if (mounted) {
      setState(() {
        _error = replied ? 'stopped' : 'unconfirmed';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ++_revision;
      _link?.close();
      _link = null;
      if (mounted) {
        setState(() {
          _busy = false;
          _phase = _checked == null ? 'offline' : 'ssh';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flush?.cancel();
    _link?.close();
    _scroll.dispose();
    for (final c in [
      _host,
      _port,
      _user,
      _password,
      _pinText,
      _input,
      _exe,
      _cwd,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _history() {
    if (_running) return;
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (_, _, _) => Scaffold(
          appBar: AppBar(title: Text(_t('主机与会话', 'Hosts & chats'))),
          body: SafeArea(
            child: ListView(
              children: [
                for (final target in _saved.values)
                  ListTile(
                    leading: const Icon(Icons.computer_outlined),
                    title: Text(target.host),
                    subtitle: Text(target.user),
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _invalidate();
                        _tab = 1;
                        _host.text = target.host;
                        _port.text = '${target.port}';
                        _user.text = target.user;
                        _pinText.text = target.fingerprint;
                        _password.clear();
                      });
                    },
                  ),
                for (final item in _conversations.entries)
                  ListTile(
                    leading: const Icon(Icons.chat_bubble_outline),
                    title: Text(item.value.title),
                    subtitle: Text(_t('查看本机对话', 'View local conversation')),
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        if (_active.isNotEmpty) {
                          _conversations[_active]!.draft = _input.text;
                        }
                        _link?.close();
                        _link = null;
                        _active = item.key;
                        _agent = null;
                        _tab = 0;
                        _phase = 'offline';
                        _input.text = item.value.draft;
                      });
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(_t('配置 SSH 主机', 'Set up SSH host')),
                  onTap: () {
                    Navigator.of(context).pop();
                    setState(() => _tab = 1);
                  },
                ),
              ],
            ),
          ),
        ),
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ios = Platform.isIOS;
    final tabs = [
      BottomNavigationBarItem(
        icon: const Icon(Icons.forum_outlined),
        label: _t('聊天', 'Chats'),
      ),
      BottomNavigationBarItem(
        icon: const Icon(Icons.settings_outlined),
        label: _t('设置', 'Settings'),
      ),
    ];
    void change(int index) {
      FocusScope.of(context).unfocus();
      setState(() => _tab = index);
    }

    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: _tab == 0
            ? IconButton(
                key: const Key('historyOpen'),
                tooltip: _t('主机与会话', 'Hosts & chats'),
                onPressed: _history,
                icon: const Icon(Icons.view_sidebar_outlined),
              )
            : null,
        title: Text(_tab == 0 ? 'Agent Chat' : _t('设置', 'Settings')),
      ),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: [_chat(colors), _settings()],
        ),
      ),
      bottomNavigationBar: ios
          ? CupertinoTabBar(currentIndex: _tab, items: tabs, onTap: change)
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: change,
              destinations: [
                for (final item in tabs)
                  NavigationDestination(icon: item.icon, label: item.label!),
              ],
            ),
    );
  }

  Widget _chat(ColorScheme colors) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(
                    _link != null && !_link!.closed
                        ? Icons.check_circle_outline
                        : Icons.link,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _agent?.title ??
                              _conversations[_active]?.title ??
                              _t('连接你的 Agent', 'Connect your agent'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(_explain(_error ?? _phase)),
                      ],
                    ),
                  ),
                  if (_busy)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else if (_link == null || _link!.closed)
                    TextButton(
                      key: const Key('connect'),
                      onPressed: _connect,
                      child: Text(
                        _agent == null
                            ? _t('设置', 'Set up')
                            : _t('连接', 'Connect'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _entries.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome_outlined,
                          size: 42,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _t(
                            '想和 Agent 聊什么？',
                            'What would you like to work on?',
                          ),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _t(
                            '通过 SSH 直连你指定的电脑。',
                            'Connect directly to your chosen computer over SSH.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: _entries.length,
                  itemBuilder: (context, index) {
                    final message = _entries[index];
                    return Align(
                      alignment: message.user
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 650),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: message.user
                              ? colors.primaryContainer
                              : colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(19),
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 14,
                        ),
                        child: SelectableText(
                          message.body.isEmpty && _running
                              ? _t('等待回复…', 'Waiting…')
                              : message.body,
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('chatInput'),
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  enabled: _link != null && !_link!.closed,
                  decoration: InputDecoration(
                    hintText: _t('给 Agent 发消息', 'Message your agent'),
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(24)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                key: const Key('chatSend'),
                tooltip: _running ? _t('停止', 'Stop') : _t('发送', 'Send'),
                onPressed: _running
                    ? _stop
                    : _link == null || _link!.closed
                    ? null
                    : _send,
                icon: Icon(_running ? Icons.stop : Icons.arrow_upward),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settings() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
    children: [
      Text(
        _t('连接主机', 'Connect a host'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 10),
      _field(
        _host,
        _t('Tailscale 地址', 'Tailscale address'),
        onChange: (_) => _changed(clearPin: true),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            flex: 3,
            child: _field(
              _user,
              _t('SSH 用户名', 'SSH username'),
              onChange: (_) => _changed(clearPin: true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _field(
              _port,
              _t('端口', 'Port'),
              number: true,
              onChange: (_) => _changed(clearPin: true),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        key: const Key('sshVerify'),
        onPressed: !_valid || _busy ? null : () => _probe(false),
        icon: const Icon(Icons.shield_outlined),
        label: Text(_t('验证主机指纹', 'Verify host fingerprint')),
      ),
      if (_observed != null) ...[
        const SizedBox(height: 6),
        SelectableText(
          _observed!,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
        Text(
          _t(
            '请与电脑本机或管理员提供的指纹比对。',
            'Compare against the fingerprint from your computer or administrator.',
          ),
        ),
      ],
      const SizedBox(height: 6),
      _field(
        _pinText,
        _t('已核对的 SHA256 指纹', 'Verified SHA256 fingerprint'),
        onChange: (_) => _changed(),
      ),
      const SizedBox(height: 8),
      _field(
        _password,
        _t('SSH 密码（仅当前运行）', 'SSH password (this run only)'),
        secret: true,
        onChange: (_) => _changed(),
      ),
      const SizedBox(height: 10),
      FilledButton.icon(
        key: const Key('sshTest'),
        onPressed:
            !_valid ||
                _busy ||
                _pinText.text.trim().isEmpty ||
                _password.text.isEmpty
            ? null
            : () => _probe(true),
        icon: const Icon(Icons.manage_search),
        label: Text(_t('测试 SSH 并查找 Agent', 'Test SSH and find agents')),
      ),
      if (_busy) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 10),
        child: Text(_explain(_error ?? _phase)),
      ),
      if (_checked != null) ...[
        for (final agent in _candidates)
          Card(
            child: ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: Text(agent.title),
              subtitle: Text(agent.executable),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(agent),
            ),
          ),
        TextButton(
          onPressed: () => setState(() => _manual = !_manual),
          child: Text(_t('手动配置 ACP', 'Configure ACP manually')),
        ),
        if (_manual) ...[
          _field(_exe, _t('可执行文件绝对路径', 'Absolute executable path')),
          const SizedBox(height: 8),
          _field(_cwd, _t('工作目录绝对路径', 'Absolute working directory')),
          TextButton(
            onPressed: () => _open(
              AgentTarget(
                _t('自定义 ACP', 'Custom ACP'),
                _exe.text.trim(),
                _cwd.text.trim(),
              ),
            ),
            child: Text(_t('打开聊天', 'Open chat')),
          ),
        ],
      ],
      const Divider(),
      Text(
        _t(
          '密码不会保存或发送给聊天模型；对话暂保存在本次运行中。',
          'Passwords are not saved or sent to the model. Chats are kept for this run.',
        ),
      ),
    ],
  );
  Widget _field(
    TextEditingController c,
    String text, {
    bool secret = false,
    bool number = false,
    void Function(String)? onChange,
  }) => TextField(
    controller: c,
    onChanged: onChange,
    enabled: !_running,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: !secret,
    keyboardType: number ? TextInputType.number : TextInputType.text,
    decoration: InputDecoration(
      labelText: text,
      border: const OutlineInputBorder(),
    ),
  );
}
