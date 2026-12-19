import 'dart:convert';
import 'dart:async';

import 'package:crypto/crypto.dart';

import '../transport/ssh/proxy_websocket_channel.dart';
import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';

/// The proxy owns only its connection. The host's native daemon owns execution.
/// Preparing/installing that daemon is an explicit host administration action.
class NativeCodexRuntimeProvider {
  const NativeCodexRuntimeProvider();

  String dedicatedScope(HostProfile host, AgentProfile agent) =>
      'private-${sha256.convert(utf8.encode(jsonEncode([host.poolKey, host.extraPath, _nativeScope(host, agent)])))}';

  String scopeIdentity(HostProfile host, AgentProfile agent) =>
      agent.persistentScope.startsWith('private-')
      ? dedicatedScope(host, agent)
      : _nativeScope(host, agent);

  String _nativeScope(HostProfile host, AgentProfile agent) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            host.hostKey,
            agent.executable,
            agent.configId,
            agent.envVars['CODEX_HOME'] ??
                host.envVars['CODEX_HOME'] ??
                '<native-home>',
          ]),
        ),
      )
      .toString();

  String proxyCommand(HostProfile host, AgentProfile agent) {
    if (agent.persistentScope.isNotEmpty &&
        agent.persistentScope != scopeIdentity(host, agent)) {
      throw const LinkIssue('persistentScope');
    }
    // A shared daemon cannot honor arbitrary per-process model/provider flags.
    // Distinct accounts must select distinct native CODEX_HOME directories.
    if (normalizeProtocolArgs(agent.protocol, agent.args).isNotEmpty ||
        {
          ...host.envVars,
          ...agent.envVars,
        }.keys.any((k) => k != 'CODEX_HOME')) {
      throw const LinkIssue('persistentConfig');
    }
    if (agent.persistentScope.startsWith('private-')) {
      final launch =
          buildAgentExecCommand(
            cwd: agent.cwd,
            executable: agent.executable,
            args: const ['app-server'],
            extraPath: host.extraPath,
            envVars: {...host.envVars, ...agent.envVars},
          ) +
          r' "$@"';
      final id = agent.persistentScope.substring(8, 32);
      return 'exec python3 -I -c ${shellQuote(_dedicated)} $id ${shellQuote(launch)}';
    }
    return buildAgentExecCommand(
      cwd: agent.cwd,
      executable: agent.executable,
      args: const ['app-server', 'proxy'],
      extraPath: host.extraPath,
      envVars: {...host.envVars, ...agent.envVars},
    );
  }

  // User-selected service, shared only by the same pinned host and CLI
  // profile. No listener on TCP, login item, installer or shared-daemon restart.
  static const _dedicated = r'''
import fcntl, os, socket, subprocess, sys, time
os.umask(0o077)
root = os.path.expanduser("~/.agentlink-codex")
os.makedirs(root, mode=0o700, exist_ok=True)
st = os.lstat(root)
if os.path.islink(root) or st.st_uid != os.getuid() or st.st_mode & 0o077:
    sys.exit(1)
path = os.path.join(root, sys.argv[1] + ".sock")
if len(os.fsencode(path)) >= 104:
    sys.exit(1)
def ready():
    with socket.socket(socket.AF_UNIX) as check:
        check.settimeout(2)
        try:
            check.connect(path)
            return True
        except (FileNotFoundError, ConnectionRefusedError):
            return False
with open(path + ".lock", "a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if not ready():
        server = subprocess.Popen(["/bin/sh", "-c", sys.argv[2], "launch",
            "--listen", "unix://" + path], start_new_session=True,
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(100):
            if server.poll() is not None:
                sys.exit(1)
            if ready():
                break
            time.sleep(0.1)
        else:
            server.terminate()
            sys.exit(1)
os.execl("/bin/sh", "sh", "-c", sys.argv[2], "proxy", "proxy", "--sock", path)
''';

  Future<bool> isRunning(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  ) async {
    // Only probe the selected native CLI, never enumerate or execute arbitrary wrappers.
    if (!RegExp(r'(^|/)codex[1-9]?$').hasMatch(agent.executable) ||
        normalizeProtocolArgs(agent.protocol, agent.args).isNotEmpty ||
        {
          ...host.envVars,
          ...agent.envVars,
        }.keys.any((k) => k != 'CODEX_HOME')) {
      return false;
    }
    final command = buildAgentExecCommand(
      cwd: agent.cwd,
      executable: agent.executable,
      args: const ['app-server', 'daemon', 'version'],
      extraPath: host.extraPath,
      envVars: {...host.envVars, ...agent.envVars},
    );
    final channel = await transport.openCommand(host, credential, command);
    final errors = channel.stderr.listen((_) {}, onError: (Object _) {});
    try {
      final bytes = await channel.stdout
          .expand<int>((b) => b)
          .take(8193)
          .toList()
          .timeout(const Duration(seconds: 5));
      if (bytes.length > 8192) throw const LinkIssue('persistentUnavailable');
      if (bytes.isEmpty) return false;
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map || data['status'] is! String) {
        throw const LinkIssue('persistentUnavailable');
      }
      return data['status'] == 'running';
    } on FormatException {
      throw const LinkIssue('persistentUnavailable');
    } on TimeoutException {
      throw const LinkIssue('persistentUnavailable');
    } finally {
      await errors.cancel();
      await channel.close();
    }
  }

  Future<void> prepare(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  ) async {
    // Validate the same scope and configuration as connect; never bootstrap,
    // update, stop, or install login items on behalf of a connect attempt.
    proxyCommand(host, agent);
    final command = buildAgentExecCommand(
      cwd: agent.cwd,
      executable: agent.executable,
      args: const ['app-server', 'daemon', 'start'],
      extraPath: host.extraPath,
      envVars: {...host.envVars, ...agent.envVars},
    );
    final channel = await transport.openCommand(host, credential, command);
    final out = channel.stdout.listen((_) {});
    final err = channel.stderr.listen((_) {});
    try {
      await channel.done.timeout(const Duration(seconds: 30));
      if (channel.exitCode != 0) throw const LinkIssue('persistentUnavailable');
    } finally {
      await out.cancel();
      await err.cancel();
      await channel.close();
    }
  }

  Future<TransportChannel> connect(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  ) async {
    final proxy = await transport.openCommand(
      host,
      credential,
      proxyCommand(host, agent),
    );
    try {
      return await ProxyWebSocketChannel.connect(proxy);
    } catch (_) {
      throw const LinkIssue('persistentUnavailable');
    }
  }
}
