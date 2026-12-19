import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'agent_profile.dart';
import 'host_profile.dart';

class AgentQuotaTarget {
  AgentQuotaTarget(this.host, this.agent)
    : key = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                host.hostKey,
                host.poolKey,
                host.extraPath,
                agent.protocol.wireName,
                agent.executable,
                agent.configId,
                agent.cwd,
                agent.args,
                agent.persistentSessions,
                agent.persistentScope,
                for (final entry in ({
                  ...host.envVars,
                  ...agent.envVars,
                }.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
                  [entry.key, entry.value],
              ]),
            ),
          )
          .toString();

  final HostProfile host;
  final AgentProfile agent;
  final String key;
}
