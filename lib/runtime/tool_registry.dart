import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:dartssh2/dartssh2.dart';

import '../domain/host_profile.dart';
import '../state/connection_controller.dart';
import '../state/command_policy_engine.dart';
import '../storage/redactor.dart';
import '../transport/chat_transport.dart';
import '../transport/ssh/ssh_transport.dart';
import '../transport/ssh/ssh_connection_pool.dart';
import 'model_provider.dart';
import 'local_catalog.dart';
import 'hub_network.dart';
import 'hub_store.dart';
import 'permission_broker.dart';
import 'recall.dart';
import 'skill_library.dart';

import 'package:crypto/crypto.dart';
part 'workspace_tools.dart';
part 'library_tools.dart';
part 'hub_tools.dart';

class ToolScope {
  final HostProfile host;
  final String cwd;
  final bool modify;
  final List<ToolScope> additional;
  final AccessLevel level;
  ToolScope(
    this.host,
    this.cwd,
    this.modify, {
    this.additional = const [],
    this.level = AccessLevel.ask,
  });
  String get id => sha256
      .convert(utf8.encode(jsonEncode([host.poolKey, cwd])))
      .toString()
      .substring(0, 16);
  bool matches(HostProfile? other) =>
      host.fingerprint.isNotEmpty &&
      other != null &&
      jsonEncode(host.toJson()) == jsonEncode(other.toJson());
}

typedef Approve = Future<bool> Function(String title, String details);

class ToolRegistry {
  final ConnectionController connection;
  final CommandPolicyEngine policy;
  final ToolScope? scope;
  final bool Function() valid;
  TransportChannel? running;
  SftpClient? files;
  final HubStore? hub;
  final String agent, mode;
  final AccessLevel access;
  final Future<String> Function(String, Json, Approve)? manage;
  Json runtimeStatus = {};
  bool compactRequested = false;
  final network = HubNetwork();
  final children = <ToolRegistry>{};
  final delegates = <http.Client>{};
  ToolRegistry(
    this.connection,
    this.policy,
    this.scope,
    this.valid, {
    this.hub,
    this.access = AccessLevel.ask,
    this.agent = 'general',
    this.mode = 'standard',
    this.manage,
  }) : wasSaved =
           scope != null &&
           connection.savedHosts.containsKey(scope.host.hostKey);
  final bool wasSaved;
  static const definitions = <String, (String, List<String>)>{
    'context_status': (
      'Current request budget, remaining tokens and source',
      [],
    ),
    'context_breakdown': ('Estimated context components', []),
    'context_compact': (
      'Request compaction of earlier exchanges before next model call',
      [],
    ),
    'context_recall': (
      'Search earlier messages with preview approval',
      ['query'],
    ),
    'usage_status': ('Current turn usage and cache statistics', []),
    'skill_search': (
      'Discover enabled skills by name or description',
      ['query'],
    ),
    'skill_describe': ('Show skill description and version', ['name']),
    'skill_load': ('Load instructions of an enabled skill', ['name']),
    'skill_resources': ('Read text resources attached to skill', ['name']),
    'workspace_list': ('List authorized SSH workspace IDs and roots', []),
    'workspace_call': (
      'Run SSH tool in a selected workspace. tool is list_files, find_files, read_text, write_text, create_directory, git_status or run_command. arguments is encoded JSON.',
      ['workspace', 'tool', 'arguments'],
    ),
    'files_transfer': (
      'Copy redacted UTF-8 text between authorized workspace IDs after review',
      ['source', 'path', 'target', 'destination'],
    ),
    'memory_search': ('Find authorized memories', ['query']),
    'memory_get': ('Open memory by id', ['id']),
    'memory_update': ('Propose replacing a memory', ['id', 'text']),
    'memory_delete': ('Propose deleting a memory', ['id']),
    'knowledge_list': ('List accessible materials', []),
    'knowledge_read': ('Read own material by id', ['id']),
    'knowledge_save': ('Save a note after approval', ['title', 'text']),
    'document_update': (
      'Replace a generated document after review',
      ['id', 'text'],
    ),
    'capability_status': ('List enabled tools and requirements', []),
    'tool_search': (
      'Discover tools by name, group or keyword. Empty query lists all.',
      ['query'],
    ),
    'tool_describe': ('Get parameter schema and requirements', ['name']),
    'tool_call': (
      'Invoke a discovered tool with JSON object encoded as a string',
      ['name', 'arguments'],
    ),
    'date_shift': ('Add days to ISO date', ['date', 'days']),
    'convert_units': (
      'Convert length (m, km, mi, ft) or weight (kg, g, lb)',
      ['value', 'from', 'to'],
    ),
    'base64': ('Encode or decode UTF-8 text', ['action', 'text']),
    'web_read': ('Read a public HTTPS web page and return the source', ['url']),
    'web_search': (
      'Search the web using Brave Search and return sources',
      ['query'],
    ),
    'knowledge_search': (
      'Search saved documents, artifacts and approved memories',
      ['query'],
    ),
    'history_search': (
      'Search all on-device chats and archives after preview approval',
      ['query'],
    ),
    'save_memory': ('Propose a personal memory', ['title', 'text']),
    'create_document': ('Save a Markdown or CSV artifact', ['title', 'text']),
    'list_hosts': ('Show saved hosts and connection state', []),
    'list_agents': (
      'Discover local and remote Agents, use ids for delegation',
      [],
    ),
    'list_models': ('Show configured available channels and models', []),
    'delegate': (
      'Send an isolated read-only task to one assistant. Include only approved context',
      ['agent', 'task'],
    ),
    'create_agent': (
      'Propose new local assistant inheriting global model',
      ['name', 'instructions'],
    ),
    'inspect_environment': (
      'Inspect codex or claude on a saved host. Profile e.g. codex-personal',
      ['host', 'profile'],
    ),
    'configure_environment': (
      'Propose install, upgrade, repair, apply, default or rollback. Supply channel id and model for apply, empty otherwise',
      ['host', 'profile', 'action', 'channel', 'model'],
    ),
    'list_tasks': ('List recent task statuses', []),
    'set_plan': (
      'Publish or update current task checklist as Markdown',
      ['steps'],
    ),
    'clock': ('Get device time', []),
    'calculate': (
      'Arithmetic. op is +, -, * or /. Use decimal strings.',
      ['a', 'op', 'b'],
    ),
    'list_files': ('List relative directory, use . for root', ['path']),
    'find_files': (
      'Filter entries in one directory by name',
      ['path', 'query'],
    ),
    'read_text': ('Read a relative UTF-8 text file', ['path']),
    'create_directory': ('Create a relative directory', ['path']),
    'write_text': (
      'Create or replace small UTF-8 file after review',
      ['path', 'text'],
    ),
    'run_command': ('Execute a shell command once after approval', ['command']),
    'git_status': ('Check repository status after approval', []),
    'git_diff': ('Review unstaged patch after approval', []),
    'git_log': ('Recent commits after approval', []),
    'git_branches': ('List branches after approval', []),
    'system_info': ('Check OS and disk after approval', []),
  };
  static const commands = {
    'git_status': 'git --no-optional-locks status --short --branch',
    'git_diff': 'git --no-pager diff --no-ext-diff --no-textconv',
    'git_log': 'git --no-pager log -10 --oneline',
    'git_branches': 'git --no-pager branch --list',
    'system_info': 'uname -a && df -h .',
  };
  static const basic = {'clock', 'calculate'};
  static const readTools = {
    'context_status',
    'context_breakdown',
    'context_compact',
    'context_recall',
    'usage_status',
    'skill_search',
    'skill_describe',
    'skill_load',
    'skill_resources',
    'tool_call',
    'memory_search',
    'memory_get',
    'knowledge_list',
    'knowledge_read',
    'knowledge_search',
    'history_search',
    'workspace_list',
    'workspace_call',
    'list_agents',
    'list_hosts',
    'list_models',
    'web_read',
    'web_search',
  };
  static const reads = {'list_files', 'read_text', 'find_files'};
  Map<String, (String, List<String>)> get catalog => {
    ...definitions,
    for (final v in hub?.list('tool') ?? <Json>[])
      v['id'] as String: (v['name'] as String, <String>['input']),
  };
  // Defer the long tail to discovery. A disabled dispatcher must not hide direct tools.
  static const primary = {
    ...basic,
    'capability_status',
    'tool_call',
    'tool_search',
    'tool_describe',
    'context_status',
    'usage_status',
    'skill_search',
    'skill_load',
    'set_plan',
    'workspace_list',
    'workspace_call',
    'list_files',
    'read_text',
    'write_text',
    'run_command',
  };
  static const parallel = {
    'clock',
    'calculate',
    'date_shift',
    'convert_units',
    'base64',
    'list_tasks',
    'set_plan',
    'capability_status',
    'tool_search',
    'tool_describe',
  };
  static final sshNames = {
    ...reads,
    ...commands.keys,
    'run_command',
    'create_directory',
    'write_text',
  };
  bool enabled(String name) => reason(name) == null;
  String? reason(String name) {
    if (!catalog.containsKey(name)) return 'Unknown';
    if (hub?.unavailable == true && !parallel.contains(name)) {
      return '安全存储已锁定 · Locked';
    }
    if (mode == 'plain') return '纯聊天 · Chat only';
    if (hub?.disabled(agent).contains(name) == true) {
      return 'Agent 已停用 · Disabled';
    }
    if ({'workspace_list', 'workspace_call', 'files_transfer'}.contains(name) &&
        scope == null) {
      return '选择 SSH 工作区 · Select workspace';
    }
    if ((access == AccessLevel.read || scope?.level == AccessLevel.read) &&
        !parallel.contains(name) &&
        !reads.contains(name) &&
        !readTools.contains(name)) {
      return '只读 · Read only';
    }
    if (sshNames.contains(name)) {
      if (scope == null ||
          !scope!.matches(connection.resolveHost(scope!.host.hostKey))) {
        return '选择 SSH 工作区 · Select workspace';
      }
      if (!reads.contains(name) && (!scope!.modify || mode == 'plan')) {
        return '需开启操作申请 · Enable requests';
      }
    }
    if (!parallel.contains(name) &&
        !reads.contains(name) &&
        (connection.permissionPolicy.isStrictDeny ||
            mode == 'plan' &&
                !readTools.contains(name) &&
                !{
                  'web_read',
                  'web_search',
                  'knowledge_search',
                  'history_search',
                  'list_agents',
                  'list_hosts',
                  'inspect_environment',
                }.contains(name))) {
      return '权限限制 · Restricted';
    }
    if (!basic.contains(name) && !sshNames.contains(name) && hub == null) {
      return '需要工具中心 · Hub required';
    }
    if (name == 'web_search' && hub?.get('search') == null) {
      return '设置搜索密钥 · Configure search';
    }
    if (hub?.get(name)?['type'] == 'ssh' && !enabled('run_command')) {
      return reason('run_command');
    }
    return null;
  }

  List<Json> get schemas => [
    for (final e in catalog.entries)
      if (enabled(e.key)) schema(e.key),
  ];
  Json schema(String name) {
    final spec = catalog[name]!;
    return {
      'name': name,
      'description': spec.$1,
      'parameters': {
        'type': 'object',
        'properties': {
          for (final k in spec.$2) k: {'type': 'string'},
        },
        'required': spec.$2,
        'additionalProperties': false,
      },
    };
  }

  void check() {
    if (stopped || !valid()) throw const ModelFailure('Cancelled');
    if (scope != null &&
        ((wasSaved &&
                !scope!.matches(connection.savedHosts[scope!.host.hostKey])) ||
            !scope!.matches(connection.resolveHost(scope!.host.hostKey)) ||
            connection.permissionPolicy.isStrictDeny)) {
      throw const ModelFailure('SSH authorization changed');
    }
  }

  bool stopped = false;
  Future<void> stop() async {
    stopped = true;
    network.close();
    for (final client in delegates) {
      client.close();
    }
    for (final child in children.toList()) {
      await child.stop();
    }
    await running?.close();
    await files?.close();
  }

  static String relative(String path) {
    if (path == '.') return path;
    for (final part in path.split('/')) {
      if (part.isEmpty ||
          part.startsWith('.') ||
          RegExp(
            r'[\x00-\x1f\\]|credential|secret|password|private|id_rsa|id_ed25519|\.pem$|\.key$|\.p12$',
            caseSensitive: false,
          ).hasMatch(part)) {
        throw const FormatException();
      }
    }
    return path;
  }

  static String quote(String value) => "'${value.replaceAll("'", "'\"'\"'")}'";
  Future<String> execute(
    String name,
    Json args,
    Approve ask, {
    bool forceReview = false,
  }) async {
    check();
    final fields = catalog[name]?.$2;
    if (fields == null ||
        args.length != fields.length ||
        fields.any((k) => args[k] is! String) ||
        !schemas.any((t) => t['name'] == name)) {
      throw const FormatException();
    }
    if (name == 'clock') return DateTime.now().toIso8601String();
    if (name == 'calculate') {
      final a = double.parse(args['a']), b = double.parse(args['b']);
      return (switch (args['op']) {
        '+' => a + b,
        '-' => a - b,
        '*' => a * b,
        '/' when b != 0 => a / b,
        _ => throw const FormatException(),
      }).toString();
    }
    if (!sshNames.contains(name)) return extra(name, args, ask);
    final target = scope!, host = target.host;
    final title = '${host.user}@${host.host}:${host.port} · ${target.cwd}';
    Future<bool> review(
      String operation,
      String details, {
      bool file = false,
    }) async {
      final decision = PermissionBroker(policy).scan(
        operation,
        level: target.level,
        strict: connection.permissionPolicy.isStrictDeny,
        human:
            forceReview ||
            target.additional.isNotEmpty ||
            file &&
                RegExp(
                  r'(^|/)(config|settings|credentials|env|authorized_keys|.*\.(sh|ini|toml|ya?ml|json|conf))(\.|$)',
                  caseSensitive: false,
                ).hasMatch(operation),
        fileWrite: file,
      );
      final allowed =
          decision.action == CommandRuleAction.allow ||
          decision.action == CommandRuleAction.ask && await ask(title, details);
      check();
      final granted = allowed && enabled(name);
      await policy.recordAudit(
        command: '$name · ${target.id}',
        decision: granted ? CommandRuleAction.allow : CommandRuleAction.deny,
        source: decision.source,
      );
      check();
      return granted && enabled(name);
    }

    final ssh = connection.transports.resolve(host.transport) as SshTransport;
    final cmd = commands[name] ?? args['command'] as String?;
    if (cmd != null) {
      final full = 'cd ${quote(target.cwd)} && (\n$cmd\n)';
      bool denied() =>
          policy
              .evaluate(
                cmd,
                strictDeny: connection.permissionPolicy.isStrictDeny,
                chatAutoApprove: false,
              )
              .action ==
          CommandRuleAction.deny;
      if (cmd.trim().isEmpty ||
          cmd.contains('\x00') ||
          !await review(cmd, full)) {
        return 'Denied';
      }
      check();
      final (managed, _) = await ssh.pool.acquire(
        host,
        await connection.credentialForHost(host),
      );
      check();
      if (denied() || !enabled(name)) return 'Denied';
      // Never call pool.openCommand here. A lost acknowledgement must not replay a write.
      final ch = running = await managed.execute(
        full,
        const Duration(seconds: 15),
      );
      try {
        check();
        await ch.closeStdin();
        Future<String> capture(Stream<List<int>> stream) async {
          final data = <int>[];
          await for (final bytes in stream) {
            if (data.length < 8192) data.addAll(bytes.take(8192 - data.length));
          }
          return utf8.decode(data, allowMalformed: true);
        }

        final results = await Future.wait([
          capture(ch.stdout),
          capture(ch.stderr),
          ch.done.then((_) => ''),
        ]).timeout(const Duration(seconds: 60));
        check();
        if (ch.exitCode == null) {
          throw const ModelFailure('SSH result unknown · 执行结果未知');
        }
        return SecretRedactor.redact(
          'exit ${ch.exitCode}\n${results[0]}\n${results[1]}',
        );
      } finally {
        await ch.close();
        running = null;
      }
    }
    final path = relative(args['path']);
    final (managed, _) = await ssh.pool.acquire(
      host,
      await connection.credentialForHost(host),
    );
    check();
    final s = files = await (managed as SshServiceProvider).services.sftp();
    try {
      check();
      final root = await s.absolute(target.cwd);
      if (root != target.cwd.replaceFirst(RegExp(r'/+$'), '') &&
          target.cwd != '/') {
        throw const ModelFailure('Use the canonical workspace path · 请选择真实目录');
      }

      final dest = path == '.' ? root : '$root/$path';
      Future<void> verify() async {
        check();
        if (await s.absolute(target.cwd) != root) throw const FormatException();
        var current = root;
        if (path != '.') {
          for (final part in path.split('/').take(path.split('/').length - 1)) {
            current = '$current/$part';
            if (!(await s.stat(current, followLink: false)).isDirectory) {
              throw const FormatException();
            }
          }
        }
        check();
      }

      await verify();
      if (name == 'create_directory') {
        if (path == '.' ||
            !await review('mkdir $dest', 'mkdir $dest', file: true)) {
          return 'Denied';
        }
        await verify();
        if (!enabled(name)) return 'Denied';
        await s.mkdir(dest);
        return 'Created';
      }
      SftpFileAttrs? attr;
      try {
        attr = await s.stat(dest, followLink: false);
      } on SftpStatusError catch (e) {
        if (e.code != SftpStatusCode.noSuchFile || name != 'write_text') {
          rethrow;
        }
      }
      if (name == 'list_files' || name == 'find_files') {
        if (attr?.isDirectory != true) throw const FormatException();
        final out = <String>[];
        await for (final batch in s.readdir(dest)) {
          for (final item in batch) {
            if (!item.filename.startsWith('.') &&
                item.filename.contains(args['query'] ?? '')) {
              out.add(item.filename);
            }
          }
          if (out.length >= 100) break;
        }
        check();
        return SecretRedactor.redact(jsonEncode(out.take(100).toList()));
      }
      if (attr != null && (!attr.isFile || (attr.size ?? 65537) > 16384)) {
        throw const FormatException();
      }
      Future<String> read() async {
        final f = await s.open(dest);
        try {
          return utf8.decode(await f.readBytes(length: attr!.size));
        } finally {
          await f.close();
        }
      }

      final before = attr == null ? null : await read();
      check();
      if (name == 'read_text') return SecretRedactor.redact(before!);
      final text = args['text'] as String;
      final data = utf8.encode(text);
      if (data.length > 16384 ||
          !await review(
            'write $dest',
            '$dest\n− ${before ?? "(new)"}\n+ $text',
            file: true,
          )) {
        return 'Denied';
      }
      await verify();
      if (!enabled(name)) return 'Denied';
      if (before != null &&
          (!(await s.stat(dest, followLink: false)).isFile ||
              (await s.stat(dest)).size != attr!.size ||
              await read() != before)) {
        throw const ModelFailure('File changed');
      }
      check();
      final f = await s.open(
        dest,
        mode: before == null
            ? SftpFileOpenMode.write |
                  SftpFileOpenMode.create |
                  SftpFileOpenMode.exclusive
            : SftpFileOpenMode.write,
      );
      try {
        check();
        await f.writeBytes(data);
        await f.setStat(SftpFileAttrs(size: data.length));
      } finally {
        await f.close();
      }
      attr = await s.stat(dest, followLink: false);
      if (attr.size != data.length || await read() != text) {
        throw const ModelFailure('Write not verified');
      }
      return 'Verified ${data.length} bytes';
    } finally {
      await s.close();
      files = null;
    }
  }
}
