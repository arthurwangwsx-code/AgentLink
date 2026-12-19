import 'package:flutter/material.dart';

import '../../../domain/host_profile.dart';
import '../../../remote/remote_environment.dart';
import '../../../runtime/local_catalog.dart';
import '../../../state/connection_controller.dart';
import '../../../transport/http_ws/gateway_transport.dart';
import 'local_controls.dart';

class RemoteEnvironmentPage extends StatefulWidget {
  final ConnectionController connection;
  final LocalCatalog catalog;
  final HostProfile? initialHost;
  final String? initialCli;
  final String? channelId;
  final Future<void> Function()? onHosts;
  const RemoteEnvironmentPage(
    this.connection,
    this.catalog, {
    super.key,
    this.initialHost,
    this.initialCli,
    this.channelId,
    this.onHosts,
  });
  @override
  State<RemoteEnvironmentPage> createState() => _Environment();
}

class _Environment extends State<RemoteEnvironmentPage> {
  HostProfile? host;
  String cli = 'codex';
  final suffix = TextEditingController(text: 'personal');
  EnvironmentInfo? info;
  bool busy = false, bearer = false, useFile = false;
  String? status;
  List<(ModelChannelProfile, String)> models = [];
  (ModelChannelProfile, String)? chosen;
  String t(String zh, String en) => localText(context, zh, en);
  ConnectionController get conn => widget.connection;
  List<HostProfile> get hosts => {
    ...conn.savedHosts,
    ?conn.verifiedHost?.hostKey: conn.verifiedHost!,
  }.values.where((h) => h.fingerprint.isNotEmpty).toList();
  @override
  void initState() {
    super.initState();
    cli = widget.initialCli ?? cli;
    host = widget.initialHost ?? conn.verifiedHost ?? hosts.firstOrNull;
    load();
  }

  @override
  void dispose() {
    suffix.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final all = await widget.catalog.choices();
    if (!mounted) return;
    setState(() {
      models = all;
      chosen = all.where((v) => v.$1.id == widget.channelId).firstOrNull;
      bearer = chosen?.$1.bearer ?? false;
      if (chosen?.$1.protocol == GatewayProtocol.anthropicMessages) {
        cli = 'claude';
      }
    });
  }

  void reset() {
    useFile = false;
    info = null;
    status = null;
  }

  String get name => '$cli-${suffix.text.trim()}';
  String label(String op) => switch (op) {
    'install' => t('安装独立副本', 'Install separate copy'),
    'restoreRuntime' => t('恢复上一版本', 'Restore previous version'),
    'upgrade' => t('升级独立副本', 'Upgrade private copy'),
    'repair' => t('重装当前版本与依赖', 'Reinstall version and dependencies'),
    'apply' => t('持久配置到电脑', 'Save to computer'),
    'session' => t('仅本次连接使用', 'Use for this connection'),
    'default' => t('设为终端默认', 'Set terminal default'),
    'rollback' => t('恢复原终端默认', 'Restore terminal default'),
    'remove' => t('撤销远程配置', 'Revoke remote profile'),
    'register' => t('加入聊天列表', 'Add to chat list'),
    _ => t('检测环境', 'Inspect environment'),
  };

  Future<void> perform(String op) async {
    if (busy || host == null) return;
    final h = host!, target = RemoteEnvironment(conn, host!, cli, name);
    if (!target.valid) {
      setState(
        () => status = t(
          '名称请用小写字母、数字和短横线',
          'Use lowercase letters, digits and hyphens',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      status = null;
    });
    try {
      if (op == 'probe') {
        info = await target.request('probe');
        return;
      }
      final before = info!;
      final data = <String, dynamic>{'revision': before['revision']};
      final vault = before['vault'] as String;
      final file = useFile || vault.isEmpty;
      final apply = op == 'apply' || op == 'session';
      final m = chosen;
      String details;
      if (apply) {
        if (m == null || !RemoteEnvironment.compatible(cli, m.$1)) {
          throw StateError('model');
        }
        final c = m.$1;
        final secret = await widget.catalog.key(c.id);
        if (secret.isEmpty ||
            secret.contains(RegExp(r'[\r\n\x00]')) ||
            secret.length > 8192) {
          if (mounted) status = t('需要有效密钥', 'A valid key is required');
          return;
        }
        c.endpoint('models', secret);
        data.addAll({
          'storage': file ? 'file' : vault,
          'source': c.id,
          'channelRevision': c.revision,
          'url': c.normalizedBaseUrl,
          'protocol': c.protocol.wireName,
          'model': m.$2,
          'secret': secret,
          'bearer': bearer,
        });
        details =
            '${before["exe"]} · ${before["version"]}\n${c.name} · ${m.$2}\n${c.normalizedBaseUrl}\n${c.protocol.wireName} · ${cli == "claude" && bearer ? "Bearer" : "API Key"}\n\n';
        if (!mounted) return;
        details += op == 'apply'
            ? !file
                  ? t(
                      '将密钥发送到此账户的 $vault，覆盖同名托管配置。此账户可读取。',
                      'Send key to $vault on this account, replacing the managed profile. This account can read it.',
                    )
                  : t(
                      '将密钥发送给此账户并保存至 ~/.agentlink/$name/secret。该账户和管理员可读取。覆盖同名托管配置，保留原 CLI 账号。',
                      'Send key and save to ~/.agentlink/$name/secret. This user and admins can read it. Replaces this managed profile only.',
                    )
            : t(
                '通过 SSH 将密钥交给独立进程。配置和 CLI 历史会保留，密钥不写入配置。手动断开后取消后续授权。',
                'Send key to isolated processes over SSH. Config and CLI history remain without a saved key. Manual disconnect ends further grants.',
              );
      } else if (op == 'restoreRuntime') {
        details =
            '${before["version"]} → ${before["previous"]} · ~/.agentlink/runtime-$cli';
      } else if (['install', 'upgrade', 'repair'].contains(op)) {
        details =
            'npm · ${cli == "codex" ? "@openai/codex" : "@anthropic-ai/claude-code"}@${op == "repair" ? before["version"] : "latest"}\nhttps://registry.npmjs.org/\n~/.agentlink/runtime-$cli\n${t('下载并运行安装脚本，切换托管副本。原有系统安装保留。', 'Downloads and runs package scripts, switches the managed copy and keeps system installs.')}';
      } else if (op == 'default' || op == 'rollback') {
        details =
            '${before["rc"]}\n${t('$cli → $name，修改仅影响加载此文件的新交互终端。恢复会核验备份和文件摘要。', '$cli → $name in new interactive shells loading this file. Restore checks file and backup hashes.')}';
      } else {
        details =
            '${before["path"]}\n${op == 'remove' ? t('移除启动入口和托管密钥。历史、已运行进程和服务商密钥不会被撤销。', 'Removes launcher and managed key. History, running processes and issuer key remain.') : ''}';
      }
      if (!mounted ||
          !await confirmLocal(
            context,
            '${label(op)} · $name\n${h.user}@${h.host}:${h.port}\n${h.fingerprint}\n\n$details',
          ) ||
          !mounted) {
        return;
      }
      if (op == 'apply' && file) {
        if (!await confirmLocal(
              context,
              t(
                '允许在该电脑持久写入未加密的密钥文件（权限 0600）？',
                'Allow a persistent plaintext key file (0600) on this computer?',
              ),
            ) ||
            !mounted) {
          return;
        }
        data['fileConsent'] = true;
      }
      if (apply) {
        final current = await widget.catalog.choices();
        if (!current.any(
              (v) =>
                  v.$1.id == m!.$1.id &&
                  v.$2 == m.$2 &&
                  v.$1.normalizedBaseUrl == m.$1.normalizedBaseUrl &&
                  v.$1.protocol == m.$1.protocol &&
                  v.$1.revision == m.$1.revision,
            ) ||
            await widget.catalog.key(m!.$1.id) != data['secret']) {
          throw StateError('changed');
        }
      }
      if (!mounted) return;
      if (op == 'session') {
        if ((await target.request('probe'))['revision'] != before['revision']) {
          throw StateError('changed');
        }
        target.temporary(before, data);
      } else {
        if (op != 'register') await target.request(op, data);
        info = await target.request('probe');
        if (op == 'apply' || op == 'register') await target.register(info!);
        if (op == 'remove') await conn.deleteCustomAgent(target.id);
      }
      if (mounted) {
        status = apply
            ? t(
                '已加入聊天顶部的远程列表。新建对话验证模型。',
                'Added to remote targets. Start a chat to test the model.',
              )
            : t('已完成并重新检测', 'Completed and inspected again');
      }
    } catch (e) {
      info = null;
      if (mounted) {
        status = e is StateError && e.message == 'conflict'
            ? t('检测到冲突，已停止。请核对文件和权限。', 'Conflict. Check files and permissions.')
            : t(
                '未能确认结果。请检查 SSH、Python 3.8+、依赖和权限，重新检测后再操作。',
                'Result unconfirmed. Check SSH, Python 3.8+, dependencies and permissions. Inspect again before retrying.',
              );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget action(String op) => OutlinedButton(
    onPressed: busy ? null : () => perform(op),
    child: Text(label(op)),
  );
  @override
  Widget build(BuildContext context) {
    final d = info;
    final options = models
        .where((v) => RemoteEnvironment.compatible(cli, v.$1))
        .toList();
    final ready = d != null && d['version'] != '';
    return Scaffold(
      appBar: AppBar(title: Text(t('远程 Agent 环境', 'Remote Agent environment'))),
      body: SafeArea(
        child: PopScope(
          canPop: !busy,
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (hosts.isEmpty)
                  ListTile(
                    title: Text(
                      t(
                        '请先连接并验证 SSH 主机',
                        'Connect and verify an SSH host first',
                      ),
                    ),
                    onTap: widget.onHosts == null
                        ? null
                        : () async {
                            await widget.onHosts!();
                            if (mounted) {
                              setState(() {
                                host = conn.verifiedHost ?? hosts.firstOrNull;
                                reset();
                              });
                            }
                          },
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    initialValue: host?.hostKey,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: t('目标主机', 'Target host'),
                    ),
                    items: [
                      for (final h in hosts)
                        DropdownMenuItem(
                          value: h.hostKey,
                          child: Text('${h.user}@${h.host}:${h.port}'),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      host = hosts.firstWhere((h) => h.hostKey == v);
                      reset();
                    }),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'codex', label: Text('Codex')),
                      ButtonSegment(
                        value: 'claude',
                        label: Text('Claude Code'),
                      ),
                    ],
                    selected: {cli},
                    onSelectionChanged: (v) => setState(() {
                      cli = v.first;
                      chosen = null;
                      reset();
                    }),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: suffix,
                    decoration: InputDecoration(
                      prefixText: '$cli-',
                      labelText: t('独立启动名称', 'Launcher name'),
                    ),
                    onChanged: (_) => setState(reset),
                  ),
                  action('probe'),
                  if (busy) const LinearProgressIndicator(),
                  if (status != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(status!),
                    ),
                  if (d != null) ...[
                    SelectableText(
                      '${d["os"]} · ${d["arch"]} · ${d["free"]} GB\nNode ${d["node"]} · npm ${d["npm"]}\n$cli ${d["version"]} · ${d["exe"]}',
                    ),
                    if (d['npm'] == true)
                      Wrap(
                        spacing: 8,
                        children: [
                          action(d['managed'] ? 'upgrade' : 'install'),
                          if (ready) action('repair'),
                          if (d['previous'] != '') action('restoreRuntime'),
                        ],
                      )
                    else
                      Text(
                        t(
                          '安装和修复需要 Node.js 与 npm。',
                          'Install and repair require Node.js and npm.',
                        ),
                      ),
                    for (final p in d['profiles'])
                      if (p != name)
                        ListTile(
                          title: Text(p),
                          onTap: () {
                            setState(() {
                              suffix.text = p.substring(cli.length + 1);
                              reset();
                            });
                            perform('probe');
                          },
                        ),
                    if (d['default'] != '')
                      Text(
                        t(
                          '终端默认 · ${d["default"]}',
                          'Terminal default · ${d["default"]}',
                        ),
                      ),
                    if (d['default'] == name) action('rollback'),
                    if (d['drift'] || d['occupied'])
                      Text(
                        t(
                          '远程文件已变化或名称已占用，暂停写入。',
                          'Remote drift or name conflict. Writes blocked.',
                        ),
                      )
                    else ...[
                      if (d['installed']) ...[
                        const Divider(),
                        SelectableText(
                          '${d["path"]}\n${d["model"]} · ${d["url"]}',
                        ),
                        if (!models.any(
                          (m) =>
                              m.$1.id == d['source'] &&
                              m.$1.revision == d['channelRevision'] &&
                              m.$2 == d['model'] &&
                              m.$1.normalizedBaseUrl == d['url'],
                        ))
                          Text(
                            t(
                              '本地渠道已更改或停用，电脑保留原配置',
                              'Local channel changed or disabled. The remote copy remains.',
                            ),
                          ),
                        Text(
                          t(
                            '密钥存储 · ${d['storage']}',
                            'Key storage · ${d['storage']}',
                          ),
                        ),
                        action('register'),
                        if (d['default'] == '') action('default'),
                        if (d['default'] != name) action('remove'),
                      ],
                      if (ready) ...[
                        const Divider(),
                        Text(
                          cli == 'codex'
                              ? 'HTTPS · OpenAI Responses'
                              : 'HTTPS · Anthropic Messages (/v1)',
                        ),
                        if (options.isEmpty)
                          Text(
                            t(
                              '请先添加匹配协议的模型渠道。',
                              'Add a compatible model channel first.',
                            ),
                          )
                        else ...[
                          const SizedBox(height: 14),
                          DropdownButtonFormField<
                            (ModelChannelProfile, String)
                          >(
                            key: ValueKey(cli),
                            initialValue: options.contains(chosen)
                                ? chosen
                                : null,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: t('选择渠道和模型', 'Channel and model'),
                            ),
                            items: [
                              for (final v in options)
                                DropdownMenuItem(
                                  value: v,
                                  child: Text('${v.$1.name} · ${v.$2}'),
                                ),
                            ],
                            onChanged: (v) => setState(() {
                              chosen = v;
                              bearer = v?.$1.bearer ?? false;
                            }),
                          ),
                          if (cli == 'claude')
                            SwitchListTile(
                              value: bearer,
                              title: const Text('Bearer Token'),
                              onChanged: (v) => setState(() => bearer = v),
                            ),
                          if (options.contains(chosen)) ...[
                            action('session'),
                            if (d['vault'] != '' && d['default'] != name)
                              SwitchListTile(
                                title: Text(t('改用私有文件', 'Use private file')),
                                subtitle: Text(
                                  t(
                                    '默认保存在 ${d["vault"]}',
                                    'Default storage · ${d["vault"]}',
                                  ),
                                ),
                                value: useFile,
                                onChanged: (v) => setState(() => useFile = v),
                              ),
                            if (d['default'] != name) action('apply'),
                          ],
                        ],
                      ],
                    ],
                  ],
                  if (conn
                      .customAgentsForHost(host!.hostKey)
                      .any((a) => a.id.startsWith('session-')))
                    TextButton(
                      onPressed: () =>
                          setState(() => conn.clearTemporary(host!)),
                      child: Text(
                        t('停止此主机后续临时授权', 'Stop future grants for this host'),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
