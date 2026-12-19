import 'host_runtime.dart';

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';

/// Only profiles qualified for full ordered load replay can opt into this
/// provider. Other ACP agents retain their own launch and resume semantics.
class HostedAcpRuntime {
  static bool supports(AgentProfile agent) =>
      agent.protocol == BackendProtocol.acp &&
      RegExp(r'(^|/)agy[1-9]?$').hasMatch(agent.executable) &&
      agent.args.length == 1 &&
      agent.args.first == 'acp';

  static String scope(HostProfile host, AgentProfile agent) {
    final env = {...host.envVars, ...agent.envVars};
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'hosted-acp-v1',
              host.poolKey,
              agent.configId,
              agent.executable,
              agent.args,
              agent.cwd,
              host.extraPath,
              for (final name in env.keys.toList()..sort()) [name, env[name]],
            ]),
          ),
        )
        .toString();
  }

  static Future<bool> available(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  ) async {
    if (!supports(agent)) return false;
    try {
      await HostRuntime.ensure(transport, host, credential);
      return true;
    } catch (_) {
      return false;
    }
  }

  static String command(
    HostProfile host,
    AgentProfile agent,
    String launch, {
    String? base,
    String? device,
    bool strict = false,
  }) {
    if (!supports(agent)) throw const LinkIssue('persistentConfig');
    if (agent.persistentScope.isNotEmpty &&
        agent.persistentScope != scope(host, agent)) {
      throw const LinkIssue('persistentScope');
    }
    if (base == null || device == null) {
      throw const LinkIssue('persistentUnavailable');
    }
    return '$base serve ${HostRuntime.account(host, agent)} ${shellQuote(device)} ${strict ? 'deny' : 'ask'} /bin/sh -c ${shellQuote(launch)}';
  }
}
