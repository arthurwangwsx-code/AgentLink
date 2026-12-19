import 'package:flutter/material.dart';

import '../../runtime/permission_broker.dart';
import '../../runtime/tool_registry.dart';
import '../../state/chat_controller.dart';
import '../settings/pages/command_rules_page.dart';
import '../settings/pages/local_controls.dart';
import '../settings/pages/tool_hub.dart';
import '../../domain/host_profile.dart';

String accessLabel(BuildContext context, AccessLevel level) => localText(
  context,
  ['只读访问', '请求批准', '智能批准', '完全访问'][level.index],
  ['Read only', 'Ask', 'Smart approval', 'Full access'][level.index],
);

Future<void> sessionAccess(
  BuildContext context,
  ChatController chat, {
  VoidCallback? nativeAccess,
}) async {
  final origin = chat.activeId;
  String t(String z, String e) => localText(context, z, e);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => FractionallySizedBox(
      heightFactor: .82,
      child: ListenableBuilder(
        listenable: Listenable.merge([chat, chat.connection.permissionPolicy]),
        builder: (c, _) {
          final state = chat.controlsSnapshot;
          if (chat.activeId != origin) return const SizedBox.shrink();
          final locked =
              chat.running ||
              chat.connection.permissionPolicy.isStrictDeny ||
              chat.activeConversation == null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
            children: [
              Text(
                t('如何批准操作？', 'Operation approvals'),
                style: Theme.of(c).textTheme.titleLarge,
              ),
              Text(
                '${state.agent.label} · ${chat.toolScope?.host.displayLabel ?? state.agent.host}',
              ),
              if (!chat.local)
                Text(
                  t(
                    '手机仅能拦截后端提交的审批请求。实际权限由主机控制。',
                    'Only reported requests can be intercepted. Host policy still applies.',
                  ),
                ),
              if (chat.phoneBridge case final link?)
                ListTile(
                  leading: const Icon(Icons.link_off),
                  title: Text(t('撤销手机资料访问', 'Revoke phone access')),
                  subtitle: Text(
                    t(
                      '本次会话 · 每次分享前预览',
                      'This session · Preview every disclosure',
                    ),
                  ),
                  onTap: link.close,
                ),
              if (locked)
                Text(
                  t(
                    '运行中或全局严格只读时不可提升权限',
                    'Cannot elevate while running or restricted',
                  ),
                ),
              for (final level in AccessLevel.values)
                ListTile(
                  key: Key('access-${level.name}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    [
                      Icons.visibility_outlined,
                      Icons.pan_tool_outlined,
                      Icons.auto_awesome,
                      Icons.shield_outlined,
                    ][level.index],
                    color: level == AccessLevel.full ? Colors.deepOrange : null,
                  ),
                  title: Text(accessLabel(c, level)),
                  trailing: state.level == level
                      ? const Icon(Icons.check)
                      : null,
                  subtitle: Text(
                    t(
                      [
                        '限制写入与命令',
                        '变更和命令逐次确认',
                        '仅已授权的低风险读取可自动批准',
                        '仅当前会话的主工作区。需先授权可写 SSH 主机',
                      ][level.index],
                      [
                        'Restrict changes and commands',
                        'Review changes and commands',
                        'Auto-approve authorized safe reads',
                        'This session and primary writable SSH workspace only',
                      ][level.index],
                    ),
                  ),
                  enabled:
                      !locked &&
                      (level != AccessLevel.full || state.canElevate),
                  onTap: () async {
                    final scope = chat.toolScope;
                    if (level == AccessLevel.full &&
                        !await confirmLocal(
                          c,
                          '${scope!.host.user}@${scope.host.host}\n${scope.host.fingerprint}\n${scope.cwd}\n${t("允许自动覆盖工作区文件和执行已识别的低风险命令。多工作区仍询问。未知命令、配置与跨主机分享仍需确认。", "Allow file replacement and recognized low-risk commands. Multiple workspaces, unknown commands, configuration and transfers still require approval.")}',
                        )) {
                      return;
                    }
                    if (!c.mounted ||
                        chat.activeId != origin ||
                        !identical(scope, chat.toolScope)) {
                      return;
                    }
                    chat.changeAccess(level);
                  },
                ),
              const Divider(),
              if (nativeAccess != null)
                ListTile(
                  leading: const Icon(Icons.terminal),
                  title: Text(t('主机原生权限', 'Native host access')),
                  onTap: () {
                    Navigator.pop(c);
                    nativeAccess();
                  },
                ),
              if (chat.local) ...[
                for (final s in state.workspaces)
                  ListTile(
                    leading: Icon(
                      s == chat.toolScope ? Icons.star : Icons.computer,
                    ),
                    title: Text(s.host.displayLabel),
                    subtitle: Text('${s.cwd} · ${s.modify ? "RW" : "R"}'),
                    onTap: locked
                        ? null
                        : () => applyScopes(chat, [
                            s,
                            ...state.workspaces.where((v) => v != s),
                          ]),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => applyScopes(
                        chat,
                        chat.running
                            ? []
                            : state.workspaces.where((v) => v != s).toList(),
                      ),
                    ),
                  ),
                ListTile(
                  enabled: !locked,
                  leading: const Icon(Icons.add),
                  title: Text(t('添加授权工作区', 'Add workspace')),
                  onTap: () => addWorkspace(c, chat),
                ),
              ],
              ListTile(
                leading: const Icon(Icons.build_outlined),
                title: Text(t('工具权限和资料', 'Tools and data')),
                onTap: () => Navigator.push(
                  c,
                  MaterialPageRoute(builder: (_) => ToolHub(chat)),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.policy_outlined),
                title: Text(t('命令规则和审计', 'Command rules and audit')),
                onTap: () => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) =>
                        CommandRulesPage(engine: chat.commandPolicy),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

void applyScopes(ChatController chat, List<ToolScope> scopes) {
  final first = scopes.firstOrNull;
  final mode = chat.activeConversation?.modeId ?? 'standard';
  chat.configureLocal(
    mode: mode == 'plain' ? 'standard' : mode,
    scope: first == null
        ? null
        : ToolScope(
            first.host,
            first.cwd,
            first.modify,
            additional: [
              for (final s in scopes.skip(1))
                ToolScope(s.host, s.cwd, s.modify),
            ],
          ),
  );
}

Future<void> addWorkspace(BuildContext context, ChatController chat) async {
  final hosts = chat.hubHosts
      .where((h) => h.transport == TransportKind.ssh)
      .toList();
  final origin = chat.activeId;
  String t(String z, String e) => localText(context, z, e);
  if (hosts.isEmpty) {
    await confirmLocal(
      context,
      t('请先在主机管理中验证 SSH 主机', 'Verify an SSH host first'),
    );
    return;
  }
  var host = hosts.first, path = host.defaultCwd, modify = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        scrollable: true,
        title: Text(t('授权 SSH', 'Authorize SSH')),
        content: SizedBox(
          width: 340,
          child: Column(
            children: [
              DropdownButton<HostProfile>(
                isExpanded: true,
                value: host,
                items: [
                  for (final h in hosts)
                    DropdownMenuItem(value: h, child: Text(h.displayLabel)),
                ],
                onChanged: (h) => set(() {
                  host = h!;
                  path = h.defaultCwd;
                }),
              ),
              Text('${host.user}@${host.host}\n${host.fingerprint}'),
              TextFormField(
                key: ValueKey(host.hostKey),
                initialValue: path,
                decoration: InputDecoration(
                  labelText: t('绝对目录', 'Absolute path'),
                ),
                onChanged: (v) => set(() => path = v.trim()),
              ),
              SwitchListTile(
                value: modify,
                title: Text(t('允许申请修改', 'Allow change requests')),
                onChanged: (v) => set(() => modify = v),
              ),
              Text(
                t(
                  '读取的内容将发送给当前模型。Shell 命令可访问目录以外的资源。',
                  'Reads go to the current model. Shell commands may reach outside this directory.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed:
                !path.startsWith('/') ||
                    path == '/' ||
                    path.contains('..') ||
                    path.contains('//') ||
                    RegExp(r'[\x00-\x1f]').hasMatch(path)
                ? null
                : () => Navigator.pop(c, true),
            child: Text(t('确认授权', 'Authorize')),
          ),
        ],
      ),
    ),
  );
  if (ok != true ||
      !context.mounted ||
      origin != chat.activeId ||
      chat.running) {
    return;
  }
  final scope = ToolScope(host, path.replaceFirst(RegExp(r'/+$'), ''), modify);
  if (scope.matches(chat.connection.savedHosts[host.hostKey])) {
    applyScopes(chat, [
      ...chat.controlsSnapshot.workspaces.where((s) => s.id != scope.id),
      scope,
    ]);
  }
}
