import 'session_channel.dart';

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/custom_agent_profile.dart';
import '../domain/host_profile.dart';
import '../state/connection_controller.dart';
import '../transport/ssh/ssh_transport.dart';
import '../transport/http_ws/gateway_transport.dart';

typedef EnvironmentInfo = Map<String, dynamic>;

class RemoteEnvironment {
  final ConnectionController connection;
  final HostProfile host;
  final String cli, name;
  RemoteEnvironment(this.connection, this.host, this.cli, this.name);
  String get id =>
      'agentlink-${sha256.convert(utf8.encode(jsonEncode([host.hostKey, host.poolKey, name])))}';
  bool get valid =>
      host.fingerprint.isNotEmpty &&
      connection.resolveHost(host.hostKey)?.poolKey == host.poolKey &&
      ['codex', 'claude'].contains(cli) &&
      RegExp('^$cli-[a-z0-9][a-z0-9_-]{0,39}\$').hasMatch(name);
  static bool compatible(String cli, ModelChannelProfile c) =>
      c.normalizedBaseUrl.startsWith('https://') &&
      (cli == 'codex'
          ? c.protocol == GatewayProtocol.responses
          : cli == 'claude' &&
                c.protocol == GatewayProtocol.anthropicMessages &&
                c.normalizedBaseUrl.endsWith('/v1'));

  Future<EnvironmentInfo> request(
    String action, [
    EnvironmentInfo fields = const {},
  ]) async {
    if (!valid) throw StateError('target');
    final jobs = action.startsWith('job:');
    if (jobs) action = action.substring(4);
    final source = await rootBundle.loadString(
      jobs ? 'assets/remote/jobs.py' : 'assets/remote/environment.py',
    );
    final worker = jobs
        ? 'job_source=${jsonEncode(source)};exec(job_source)'
        : source;
    final transport =
        connection.transports.resolve(host.transport) as SshTransport;
    final (managed, _) = await transport.pool.acquire(
      host,
      await connection.credentialForHost(host),
    );
    if (!valid) throw StateError('target');
    // One non-replayed channel. No secrets in command, process arguments or diagnostics.
    final ch = await managed.execute(
      'export PATH=$defaultRemoteBinPathExpr; exec python3 -I -c ${shellQuote(worker)}',
      const Duration(seconds: 15),
    );
    try {
      if (!valid) throw StateError('target');
      final output = Future.wait([
        ch.stdout.expand<int>((b) => b).take(65536).toList(),
        ch.stderr.drain<void>().then((_) => <int>[]),
        ch.done.then((_) => <int>[]),
      ]);
      ch.write(
        utf8.encode(
          '${jsonEncode({...fields, "action": action, "cli": cli, "name": name})}\n',
        ),
      );
      await ch.closeStdin();
      final result = await output.timeout(const Duration(seconds: 215));
      if (!valid || ch.exitCode != 0) throw StateError('unknown');
      final data = jsonDecode(utf8.decode(result.first)) as EnvironmentInfo;
      if (data.containsKey('error')) throw StateError(data['error']);
      return data;
    } finally {
      await ch.close();
    }
  }

  void temporary(EnvironmentInfo info, EnvironmentInfo data) {
    final exe = info['exe'] as String;
    if (!valid ||
        !isValidAbsolutePosixPath(exe) ||
        exe.contains(RegExp(r'''[\s'"]''')) ||
        host.envVars.isNotEmpty) {
      throw StateError('target');
    }
    final token = 'session-${DateTime.now().microsecondsSinceEpoch}';
    final cfg = CustomAgentConfig(
      id: token,
      hostKey: host.hostKey,
      title: '$name · Session',
      protocol: cli == 'codex'
          ? BackendProtocol.codexJsonl
          : BackendProtocol.claudeStreamJson,
      commandLine: exe,
      cwd: host.defaultCwd.isEmpty ? info['home'] : host.defaultCwd,
    );
    connection.addTemporary(
      host,
      SessionChannel(
        connection.transports.resolve(host.transport) as SshTransport,
        cfg,
        host.poolKey,
        {...data, 'id': token, 'cli': cli},
      ),
    );
  }

  Future<void> register(EnvironmentInfo info) async {
    if (!valid || info['installed'] != true || info['drift'] == true) {
      throw StateError('target');
    }
    final path = info['path'] as String;
    if (!isValidAbsolutePosixPath(path) ||
        !path.endsWith('/.local/bin/$name') ||
        path.contains(RegExp("['\"]"))) {
      throw StateError('path');
    }
    await connection.saveCustomAgent(
      CustomAgentConfig(
        id: id,
        hostKey: host.hostKey,
        title: name,
        protocol: cli == 'codex'
            ? BackendProtocol.codexJsonl
            : BackendProtocol.claudeStreamJson,
        commandLine: joinCommandLine([path]),
        cwd: host.defaultCwd.isEmpty ? info['home'] : host.defaultCwd,
      ),
    );
  }
}
