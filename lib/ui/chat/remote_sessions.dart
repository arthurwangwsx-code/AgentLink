import 'package:flutter/material.dart';

import '../../backends/host_runtime.dart';
import '../../backends/codex_runtime.dart';
import '../../backends/native_history.dart';
import '../../domain/agent_profile.dart';
import '../../domain/host_profile.dart';
import '../../state/chat_controller.dart';
import '../settings/pages/local_controls.dart';

class RemoteSessions extends StatefulWidget {
  final ChatController chat;
  final AgentProfile agent;
  final HostProfile host;
  final TextEditingController input;
  const RemoteSessions(
    this.chat,
    this.host,
    this.agent,
    this.input, {
    super.key,
  });
  @override
  State<RemoteSessions> createState() => _RemoteSessionsState();
}

class _RemoteSessionsState extends State<RemoteSessions> {
  final items = <String, RemoteEntry>{};
  String filter = '';
  String? cursor;
  bool busy = false, failed = false;
  String t(String zh, String en) => localText(context, zh, en);
  bool get valid =>
      widget.chat.connection.resolveHost(widget.host.hostKey)?.poolKey ==
      widget.host.poolKey;
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load([bool more = false]) async {
    if (!mounted || busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    final conn = widget.chat.connection;
    final host = widget.host;
    try {
      if (!valid ||
          !await conn.ensureHostConnected(host.hostKey, focus: false) ||
          !valid) {
        throw StateError('host');
      }
      final credential = conn.credentialForMatchingPool(host);
      if (credential == null) throw StateError('auth');
      final agent = conn.configuredAgent(host, widget.agent);
      final page = await NativeHistory.providers[agent.protocol]!.list(
        conn.transports.resolve(host.transport),
        host,
        credential,
        agent,
        more ? cursor : null,
      );
      if (!mounted || !valid) return;
      if (!more) items.clear();
      for (final e in page.entries) {
        items.putIfAbsent(e.id, () => e);
      }
      cursor = page.cursor;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> saveOffline(RemoteEntry e) async {
    final label = t('保存到本机归档，不接管任务？', 'Save a local copy without taking over?');
    if (!await confirmLocal(
          context,
          '$label\n${widget.host.displayLabel} · ${widget.agent.title}\n${e.title}\n${e.cwd}',
        ) ||
        !mounted ||
        !valid ||
        busy) {
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await widget.chat.loadTranscript(
        widget.host,
        widget.agent,
        e,
        valid: () => mounted && valid,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('已保存，可离线搜索', 'Saved for offline search'))),
        );
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(RemoteEntry? entry) async {
    if (!valid || busy) return;
    final chat = widget.chat;
    final host = widget.host;
    final agent = widget.agent;
    final id = chat.activeId;
    if (entry != null) {
      final existing = chat.conversations.values
          .where(
            (c) =>
                c.hostKey == host.hostKey &&
                (c.historyOrigin == null
                    ? c.route == chat.routeKey(host, agent.copyWith(cwd: c.cwd))
                    : c.historyOrigin == chat.historyScope(host, agent)) &&
                c.remoteSessionId == entry.id &&
                c.protocol == agent.protocol &&
                c.executable == agent.executable &&
                (c.agentConfigId ?? '') == agent.configId,
          )
          .firstOrNull;
      if (existing != null) {
        if (existing.isArchived) chat.unarchiveConversation(existing.id);
        Navigator.pop(context);
        widget.input.text = chat.selectConversation(
          existing.id,
          currentDraft: widget.input.text,
          autoConnectIfOffline: true,
        );
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('导入远程会话', 'Import remote session')),
          content: Text(
            '${agent.title} · ${host.displayLabel}\n${entry.cwd}\n${entry.title}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('导入', 'Import')),
            ),
          ],
        ),
      );
      if (!mounted || ok != true || !valid || chat.activeId != id) return;
    }
    final profile = agent.copyWith(
      cwd: entry?.cwd,
      persistentScope: '',
      persistentSessions: false,
      foregroundOnly: entry == null,
    );
    final draft = widget.input.text;
    widget.input.text = chat.newConversation(
      host,
      profile,
      currentDraft: draft,
      defaultCwd: chat.conversations[id]?.defaultCwd ?? agent.cwd,
    );
    final conv = chat.activeConversation!;
    if (entry != null) {
      conv.title = entry.title;
      conv.remoteSessionId = entry.id;
      if (entry.managed) conv.persistentSessions = true;
      if (entry.dedicated) {
        conv.persistentScope = const NativeCodexRuntimeProvider()
            .dedicatedScope(
              host,
              chat.connection.configuredAgent(
                host,
                profile.copyWith(persistentSessions: true),
              ),
            );
      }
    } else {
      conv.foregroundOnly = true;
      conv.persistentSessions = false;
    }
    chat.persistNow();
    setState(() => busy = true);
    final result = await chat.connectActiveAgent();
    if (!mounted) return;
    if (result) {
      Navigator.pop(context);
    } else {
      setState(() {
        failed = true;
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final list =
        items.values
            .where(
              (e) => '${e.title} ${e.cwd} ${e.id}'.toLowerCase().contains(
                filter.toLowerCase(),
              ),
            )
            .toList()
          ..sort(
            (a, b) => a.managed == b.managed
                ? 0
                : a.managed
                ? -1
                : 1,
          );
    return Scaffold(
      appBar: AppBar(
        title: Text(t('远程会话', 'Remote sessions')),
        actions: [
          IconButton(
            onPressed: busy ? null : () => load(),
            icon: const Icon(Icons.refresh),
            tooltip: t('检查并修复', 'Check and repair'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            ValueListenableBuilder(
              valueListenable: HostRuntime.status,
              builder: (context, status, _) {
                final phase = status[widget.host.poolKey];
                return ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text(
                    '${widget.host.displayLabel} · ${widget.agent.title}',
                  ),
                  subtitle: Text(switch (phase) {
                    'checking' => t('正在检查托管组件', 'Checking runtime'),
                    'installing' => t(
                      '正在部署并验证托管组件',
                      'Deploying and verifying runtime',
                    ),
                    'ready' => t(
                      '托管组件已就绪 · 协议 2',
                      'Runtime ready · Protocol 2',
                    ),
                    'unavailable' => t(
                      '托管不可用。检查主机 Python 3、CLI 登录与目录权限，修复后点刷新。',
                      'Check Python 3, CLI login and directory permissions, then refresh.',
                    ),
                    _ => t('等待连接', 'Waiting for connection'),
                  }),
                );
              },
            ),
            if (busy) const LinearProgressIndicator(),
            if (failed ||
                HostRuntime.status.value[widget.host.poolKey] == 'unavailable')
              TextButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(t('检查主机环境', 'Check host environment')),
                    content: SingleChildScrollView(
                      child: SelectableText(
                        t(
                          '在手机的主机终端运行 python3 --version 和所选 CLI 的 --version，确认 SSH 用户能找到命令。\n\n缺少 Python 3 时请用主机的软件管理器安装。缺少 CLI 时请按官方说明安装并在同一用户下登录，检查 Agent 路径与工作目录。\n\n确认 ~/.agentlink-acp 归当前用户独占，返回这里点刷新。仅托管组件由应用自动安装。',
                          'In the host terminal run python3 --version and the selected CLI with --version. Install missing Python 3 with the host package manager. Install the CLI from its official source, sign in as the SSH user and verify its path and working directory. Check that ~/.agentlink-acp is private to that user, then refresh. Only the runtime is installed automatically.',
                        ),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(t('关闭', 'Close')),
                      ),
                    ],
                  ),
                ),
                icon: const Icon(Icons.help_outline),
                label: Text(t('查看安装和登录指引', 'Installation and sign-in help')),
              ),
            if (failed)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  t(
                    '未能同步。检查 SSH、CLI 安装和账号登录，原记录已保留。',
                    'Sync failed. Check SSH, CLI installation and sign-in. Local history retained.',
                  ),
                ),
              ),
            TextButton.icon(
              onPressed: busy ? null : () => open(null),
              icon: const Icon(Icons.add),
              label: Text(
                t('新建前台会话（离线可能中断）', 'New foreground chat (may stop offline)'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: t('搜索标题、目录或 ID', 'Search title, directory or ID'),
                ),
                onChanged: (v) => setState(() => filter = v),
              ),
            ),
            if (!busy && !failed && items.isEmpty)
              Text(t('当前账号没有可导入的记录', 'No sessions to import for this account')),
            Expanded(
              child: ListView.builder(
                itemCount: list.length + 1,
                itemBuilder: (context, i) {
                  if (i == list.length) {
                    return cursor == null
                        ? const SizedBox()
                        : TextButton(
                            onPressed: busy ? null : () => load(true),
                            child: Text(t('加载更多', 'Load more')),
                          );
                  }
                  final e = list[i];
                  return ListTile(
                    leading: Icon(
                      e.managed ? Icons.cloud_done_outlined : Icons.terminal,
                    ),
                    title: Text(
                      e.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${e.managed ? "AgentLink" : "CLI"} · ${e.cwd}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing:
                        !e.dedicated &&
                            NativeHistory.providers[widget.agent.protocol]
                                is TranscriptReader
                        ? IconButton(
                            icon: const Icon(
                              Icons.download_for_offline_outlined,
                            ),
                            tooltip: t('保存到本机归档', 'Save offline'),
                            onPressed: busy ? null : () => saveOffline(e),
                          )
                        : null,
                    onTap: busy ? null : () => open(e),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
